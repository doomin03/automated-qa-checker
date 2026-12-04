import 'project_folder_dialog.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/widgets/qa_brand.dart';
import '../../../features/ai_authoring/models/ai_request.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import '../../../features/project_workspace/models/workspace.dart';
import '../view_models/storyboard_authoring.dart';
import 'project_journeys.dart';
import 'storyboard_diagram.dart';
import 'storyboard_dialog.dart';
import 'storyboard_flow.dart';
import 'storyboard_inspector.dart';
import 'storyboard_review_path.dart';
import 'storyboard_details.dart';
import 'storyboard_agent_panel.dart';
import 'storyboard_records.dart';
import 'storyboard_sources.dart';
import 'storyboard_session_setup.dart';
import 'storyboard_execution_target.dart';
import '../../../features/project_workspace/services/project_story_sources.dart';

typedef StoryboardDestination = ({
  String documentId,
  String stateKey,
  String? journeyName,
  int? step,
});

class _ElapsedTime extends StatefulWidget {
  const _ElapsedTime(this.clock, {required this.running});

  final Stopwatch clock;
  final bool running;

  @override
  State<_ElapsedTime> createState() => _ElapsedTimeState();
}

class _ElapsedTimeState extends State<_ElapsedTime> {
  Timer? timer;

  void updateTimer() {
    timer?.cancel();
    if (widget.running) {
      timer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    updateTimer();
  }

  @override
  void didUpdateWidget(_ElapsedTime oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.running != widget.running) updateTimer();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = widget.clock.elapsed;
    return Text(
      '경과 시간 · ${elapsed.inMinutes}분 ${elapsed.inSeconds.remainder(60)}초',
    );
  }
}

class StoryboardWorkspace extends StatefulWidget {
  const StoryboardWorkspace({
    required this.authoring,
    this.newSession = false,
    this.initialStateKey,
    this.initialJourney,
    this.initialStep,
    this.onToggleTheme,
    super.key,
  });
  final StoryboardAuthoring authoring;
  final bool newSession;
  final String? initialStateKey;
  final String? initialJourney;
  final int? initialStep;
  final VoidCallback? onToggleTheme;

  @override
  State<StoryboardWorkspace> createState() => StoryboardWorkspaceState();
}

class StoryboardWorkspaceState extends State<StoryboardWorkspace> {
  late String? selection = widget.initialStateKey;
  late String? journeyName = widget.initialJourney;
  late int? journeyStep = widget.initialStep;
  final previous = <ReviewPosition>[];
  bool saving = false, setupBusy = false, agentBusy = false;
  bool batchRunning = false, stoppingBatch = false;
  String batchProgress = '', batchNotice = '';
  final authoringClock = Stopwatch();
  String? draftProblem;
  Future<void> Function()? retryDraft;
  Future<void>? cancelCleanup;
  String? cancelFailure;
  bool draftingStoryboard = false;
  final sourceKey = GlobalKey<StoryboardSourcesState>();
  StoryboardAuthoring get vm => widget.authoring;

  Future<void> author({
    StoryState? state,
    String? kind,
    StoryboardContinuation? next,
  }) async {
    final moveNext = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StoryboardDialog(
        vm,
        stateKey: state?.key,
        initialKind: kind,
        nextLabel: next?.label,
      ),
    );
    if (!mounted) return;
    if (moveNext == true && next != null) await advance(next);
    if (mounted) setState(() {});
  }

  Future<void> journeys([int? initialJourney]) async {
    final result = await showDialog<JourneySelection>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ProjectJourneys(vm, initialJourney: initialJourney ?? 0),
    );
    if (!mounted || result == null) return;
    if (result.document case final id?) {
      final doc = vm.documents.where((d) => d.id == id).firstOrNull;
      final current = selection;
      final key = current != null && doc?.hasStoryboardState(current) == true
          ? current
          : result.state;
      final path = vm.board?.plan?.journeys
          .where((j) => j.name == result.journey)
          .firstOrNull;
      final index = path?.steps.indexOf(key) ?? -1;
      openDocument(
        id,
        key,
        journey: index >= 0 ? result.journey : null,
        step: key == result.state ? result.step : (index >= 0 ? index : null),
      );
    } else {
      goTo((key: result.state, journey: result.journey, step: result.step));
    }
  }

  Future<void> change(Future<void> Function() write) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await write();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('저장할 수 없습니다. $e')));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void goTo(ReviewPosition position, {bool remember = true}) {
    if (position.key == selection &&
        position.journey == journeyName &&
        position.step == journeyStep) {
      return;
    }
    setState(() {
      if (remember && selection != null) {
        previous.add((
          key: selection!,
          journey: journeyName,
          step: journeyStep,
        ));
      }
      selection = position.key;
      journeyName = position.journey;
      journeyStep = position.step;
    });
  }

  void pick(StoryState state) {
    final journey = vm.board?.plan?.journeys
        .where((j) => j.name == journeyName)
        .firstOrNull;
    final index = journey?.steps.indexOf(state.key) ?? -1;
    goTo((
      key: state.key,
      journey: index < 0 ? null : journeyName,
      step: index < 0 ? null : index,
    ));
  }

  void overview() => setState(() {
    selection = null;
    journeyStep = null;
    previous.clear();
  });

  Future<void> selectJourney(ProjectFlowPlan plan, QaJourney? current) async {
    final selected = current == null ? 0 : plan.journeys.indexOf(current) + 1;
    final choice = await pickStoryboardItem(
      context,
      title: '여정 선택',
      labels: [
        '전체 스토리보드',
        for (final item in plan.journeys)
          [?item.sourceCase?.id, item.name].join(' · '),
      ],
      selected: selected,
    );
    if (!mounted || choice == null || plan != vm.board?.plan) return;
    if (choice == 0) {
      setState(() {
        journeyName = null;
        journeyStep = null;
        selection = null;
        previous.clear();
      });
    } else if (choice != selected || selection == null) {
      final path = plan.journeys[choice - 1];
      goTo((key: path.steps.first, journey: path.name, step: 0));
    }
  }

  Future<void> advance(StoryboardContinuation next) async {
    if (next.positions.isEmpty) {
      overview();
      return;
    }
    if (next.positions.length == 1) {
      goTo(next.positions.single);
      return;
    }
    final states = {for (final s in vm.board!.states) s.key: s};
    final destination = await showStoryboardDetails<ReviewPosition>(
      context,
      title: next.label,
      builder: (context) => Column(
        children: [
          for (final position in next.positions)
            if (states[position.key] case final state?)
              ListTile(
                title: Text('${state.screen} / ${state.state}'),
                subtitle: Text(state.transition),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(context, position),
              ),
        ],
      ),
    );
    if (mounted && destination != null) goTo(destination);
  }

  void openDocument(String id, String key, {String? journey, int? step}) {
    Navigator.pop<StoryboardDestination>(context, (
      documentId: id,
      stateKey: key,
      journeyName: journey,
      step: step,
    ));
  }

  void openState(StoryState state, List<QaDocument> docs) {
    final matches = docs.where((q) => q.hasStoryboardState(state.key));
    final board = vm.board;
    if (matches.length == 1 &&
        board != null &&
        matches.single.evidenceStatus(board) == QaEvidenceStatus.current) {
      final journey = board.plan?.journeys
          .where((j) => j.name == journeyName)
          .firstOrNull;
      openDocument(
        matches.single.id,
        state.key,
        journey: journey?.name,
        step: state.key == selection
            ? journeyStep
            : journey?.steps.indexOf(state.key),
      );
    } else {
      pick(state);
    }
  }

  String get executionPlatform => vm.session?.executionPlatform ?? 'web';
  String get executionTarget => vm.session?.executionTarget ?? '';

  Future<void> writeStoryboard(
    ProjectStorySources sources,
    String goal,
  ) => showStoryboardAgent(
    context,
    vm,
    request:
        '$goal\n선택한 근거에 기반해 화면별 states와 여정 projectPlan을 담은 스토리보드 JSON을 drafts/에 작성하세요.',
    sources: terminalSources(sources),
  );
  Future<void> writePairedStoryboard(List<StorySource> sources) =>
      showStoryboardAgent(
        context,
        vm,
        request: '선택한 기획·화면 자료의 근거로 states를 담은 스토리보드 JSON을 drafts/에 작성하세요.',
        sources: sources,
      );

  Future<void> runAuthoring(
    String initialProgress,
    Future<String> Function(bool Function(), ValueChanged<String>) operation, {
    bool draft = false,
  }) async {
    if (batchRunning || vm.session == null) return;
    Future<void> retry() =>
        runAuthoring(initialProgress, operation, draft: true);
    setState(() {
      batchRunning = true;
      draftingStoryboard = draft;
      stoppingBatch = false;
      batchProgress = initialProgress;
      batchNotice = '';
      draftProblem = null;
      retryDraft = null;
      cancelFailure = null;
      authoringClock
        ..reset()
        ..start();
    });
    bool active() => mounted && !stoppingBatch;
    void progress(String text) {
      if (active()) setState(() => batchProgress = text);
    }

    try {
      final notice = await operation(active, progress);
      if (mounted && (!stoppingBatch || !draft)) {
        setState(() => batchNotice = notice);
      }
    } catch (e) {
      if (stoppingBatch && e is AiFailure && e.cleanupUnknown) {
        cancelFailure = e.message;
      }
      if (mounted && !stoppingBatch) {
        final message = StoryboardAuthoring.errorMessage(e);
        if (draft) {
          draftProblem = message;
          if (e is! AiFailure || !e.cleanupUnknown) {
            retryDraft = retry;
          }
        } else {
          batchNotice = message;
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        }
      }
    } finally {
      await cancelCleanup;
      cancelCleanup = null;
      authoringClock.stop();
      if (mounted) {
        setState(() {
          if (stoppingBatch) {
            batchNotice =
                cancelFailure ??
                (batchNotice.isEmpty ? '생성을 중단했습니다.' : batchNotice);
          }
          if (draft && stoppingBatch && vm.board == null) {
            draftProblem = batchNotice;
            if (cancelFailure == null) {
              retryDraft = retry;
            }
          }
          batchRunning = false;
          stoppingBatch = false;
          setupBusy = false;
        });
      }
    }
  }

  void stopBatch() {
    if (stoppingBatch) return;
    setState(() => stoppingBatch = true);
    cancelCleanup = finishCancellation();
  }

  Future<void> finishCancellation() async {
    try {
      await vm.cancelDraft();
    } catch (e) {
      if (mounted) {
        setState(() => cancelFailure = StoryboardAuthoring.errorMessage(e));
      }
    }
  }

  Future<void> generateJourneys() async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => JourneyTargetDialog(executionPlatform, executionTarget),
    );
    if (result == null || !mounted) return;
    await showStoryboardAgent(
      context,
      vm,
      request:
          '준비된 여정마다 ${result.$1} QA 초안을 drafts/에 한 파일씩 작성하세요. 실행 대상: ${result.$2}',
    );
  }

  Future<void> showJourneyStatus(ProjectFlowPlan plan) async {
    final platform = executionPlatform, target = executionTarget;
    final completed = {
      for (final journey in plan.journeys)
        if (vm.journeyBatchComplete(journey, platform, target)) journey.name,
    };
    final pending = vm.pendingJourneyReasons(platform, target);
    final proceed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('여정별 QA 현황'),
        scrollable: true,
        content: SizedBox(
          width: 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('저장된 여정 XML ${completed.length}/${plan.journeys.length}개'),
              if (batchNotice.isNotEmpty) SelectableText(batchNotice),
              const Divider(),
              for (final journey in plan.journeys)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    completed.contains(journey.name)
                        ? Icons.task_alt
                        : Icons.route_outlined,
                  ),
                  title: Text(journey.name),
                  subtitle: Text(
                    completed.contains(journey.name)
                        ? 'XML 저장됨'
                        : pending[journey.name] ??
                              vm.session?.lastBatchReasons[journey.name] ??
                              'XML 생성 가능',
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('닫기'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('준비된 여정 일괄 생성…'),
          ),
        ],
      ),
    );
    if (proceed == true && mounted) await generateJourneys();
  }

  bool get inputBusy =>
      setupBusy &&
      (vm.board == null || (widget.newSession && vm.session == null));

  Future<bool> prepareToLeave() async {
    if (saving || inputBusy || batchRunning || agentBusy) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('진행 중인 작업을 완료하거나 중단한 뒤 닫아 주세요.')),
      );
      return false;
    }
    try {
      await sourceKey.currentState?.flush();
      return mounted;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('자료를 저장할 수 없습니다. $e')));
      }
      return false;
    }
  }

  Future<void> backToList() async {
    if (await prepareToLeave() && mounted) Navigator.pop(context);
  }

  Widget authoringStatus(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 540),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(12),
            color: colors.surface,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(
                    draftingStoryboard
                        ? (batchRunning ? '스토리보드 작성 중' : '스토리보드 작성 중단')
                        : '여정별 QA XML 생성 중',
                    style: theme.textTheme.titleLarge,
                  ),
                  _ElapsedTime(authoringClock, running: batchRunning),
                ],
              ),
              Text(
                draftingStoryboard
                    ? '스토리보드에서 화면별 동작과 기대 결과를 검토한 뒤 실행용 QA XML을 생성할 수 있습니다.'
                    : '여정별 QA는 터미널에서 작성하고, 후보 XML을 검토해 프로젝트에 저장한 뒤 실행하세요.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (batchRunning)
                const LinearProgressIndicator()
              else
                const Divider(),
              Semantics(
                liveRegion: true,
                child: Text(
                  stoppingBatch
                      ? '진행 중인 요청을 중단하는 중…'
                      : batchRunning
                      ? batchProgress
                      : '마지막 단계 · $batchProgress',
                ),
              ),
              if (draftProblem case final message?)
                SelectableText(message, style: theme.textTheme.bodyMedium),
              if (batchRunning)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: stoppingBatch ? null : stopBatch,
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('생성 중단'),
                  ),
                )
              else
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () => setState(() {
                        draftProblem = null;
                        retryDraft = null;
                      }),
                      child: const Text('자료 수정'),
                    ),
                    if (retryDraft != null)
                      FilledButton.icon(
                        onPressed: retryDraft,
                        icon: const Icon(Icons.refresh),
                        label: const Text('같은 자료로 다시 시도'),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop:
          !saving &&
          !inputBusy &&
          !batchRunning &&
          !agentBusy &&
          vm.session == null &&
          !widget.newSession,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) backToList();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'QA 목록',
            onPressed: saving || inputBusy || batchRunning || agentBusy
                ? null
                : backToList,
            icon: const Icon(Icons.arrow_back),
          ),
          title: Row(
            children: [
              const QaLogo(size: 22),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  vm.desktop.workspace.project?.name ?? '스토리보드',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: '테마 전환',
              icon: Icon(
                theme.brightness == Brightness.dark
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
              ),
              onPressed: widget.onToggleTheme,
            ),
          ],
        ),
        body: ListenableBuilder(
          listenable: vm.desktop.workspace,
          builder: (context, _) {
            final board = vm.board, project = vm.desktop.workspace.project;
            if (project == null || project.id != vm.projectId) {
              return const Center(child: Text('프로젝트를 다시 열어 주세요.'));
            }
            Widget withAgent(Widget child, {StoryState? row}) =>
                vm.session == null
                ? child
                : StoryboardAgentWorkspace(
                    key: ValueKey(vm.sessionId),
                    author: vm,
                    row: row,
                    blocked: saving || inputBusy || batchRunning,
                    child: child,
                  );
            if (batchRunning && board != null) return authoringStatus(context);
            if (widget.newSession && vm.session == null) {
              return StoryboardSessionSetup(
                vm,
                prepareProject: () async =>
                    vm.desktop.workspace.repository.projectPath(vm.projectId) !=
                        null ||
                    await connectProjectFolder(
                      context,
                      vm.desktop.workspace,
                      destination: vm.projectId,
                    ),
                onCreated: () {
                  if (!mounted) return;
                  setState(() => setupBusy = false);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) showStoryboardAgent(context, vm);
                  });
                },
                onBusy: (v) => setState(() => setupBusy = v),
              );
            }
            if (board == null) {
              final showStatus = batchRunning || draftProblem != null;
              final sources = Stack(
                fit: StackFit.expand,
                children: [
                  Visibility(
                    visible: !showStatus,
                    maintainState: true,
                    child: StoryboardSources(
                      vm,
                      key: sourceKey,
                      sessionMode: vm.session != null,
                      onGenerateProject: writeStoryboard,
                      onGenerateOriginal: vm.session == null
                          ? null
                          : (sources, goal) => runAuthoring(
                              '원본 TC에서 스토리보드를 만드는 중…',
                              (active, progress) async {
                                await vm.draftFromOriginal(
                                  sources,
                                  goal,
                                  active,
                                  progress,
                                );
                                return '';
                              },
                              draft: true,
                            ),
                      onGeneratePair: writePairedStoryboard,
                      onBusy: (v) => setState(() => setupBusy = v),
                    ),
                  ),
                  if (showStatus) authoringStatus(context),
                ],
              );
              return withAgent(sources);
            }
            final selected = board.states
                .where((s) => s.key == selection)
                .firstOrNull;
            final plan = board.plan;
            final journey = plan?.journeys
                .where((j) => j.name == journeyName)
                .firstOrNull;
            final flow = StoryboardFlow.fromBoard(board, journey: journey);
            final next = selected == null
                ? null
                : StoryboardContinuation.from(
                    board,
                    selected,
                    flow,
                    journey: journey,
                    step: journeyStep,
                  );
            final scopedSteps = journey?.steps.toSet();
            final states = board.states.where(
              (s) => scopedSteps == null || scopedSteps.contains(s.key),
            );
            final pending = states
                .where(
                  (s) =>
                      s.choice == null &&
                      (s.mapping?.uncertain == true || s.options.length != 1),
                )
                .length;
            final boardView = LayoutBuilder(
              builder: (context, constraints) {
                final compact =
                    constraints.maxWidth <
                    880 * MediaQuery.textScalerOf(context).scale(1);
                final diagram = StoryboardDiagram(
                  key: ValueKey(journey?.name),
                  board: board,
                  journey: journey,
                  selected: selected,
                  onSelect: pick,
                  onOpen: (state) => openState(state, vm.documents),
                  onStart: board.states.isEmpty
                      ? null
                      : () {
                          final firstJourney =
                              journey ?? plan?.journeys.firstOrNull;
                          if (firstJourney == null) {
                            pick(board.states.first);
                          } else {
                            goTo((
                              key: firstJourney.steps.first,
                              journey: firstJourney.name,
                              step: 0,
                            ));
                          }
                        },
                );
                final inspector = selected == null
                    ? null
                    : StoryboardInspector(
                        key: ValueKey(selected.key),
                        authoring: vm,
                        board: board,
                        state: selected,
                        documents: vm.documents
                            .where((q) => q.hasStoryboardState(selected.key))
                            .toList(),
                        onClose: overview,
                        onReview: (choice) => change(
                          () => vm.review(selected, choice, () => mounted),
                        ),
                        onConnect: (screen) => change(
                          () => vm.connect(selected, screen, () => mounted),
                        ),
                        navigation: Row(
                          children: [
                            if (previous.isNotEmpty)
                              IconButton(
                                tooltip: '이전 단계',
                                icon: const Icon(Icons.arrow_back),
                                onPressed: () => goTo(
                                  previous.removeLast(),
                                  remember: false,
                                ),
                              ),
                            Flexible(
                              child: OutlinedButton.icon(
                                key: const ValueKey('story-next'),
                                icon: Icon(
                                  next!.positions.isEmpty
                                      ? Icons.account_tree_outlined
                                      : Icons.arrow_forward,
                                ),
                                label: Text(next.label),
                                onPressed: () => advance(next),
                              ),
                            ),
                          ],
                        ),
                        onAddQa: (kind) =>
                            author(state: selected, kind: kind, next: next),
                        onJourney: journeys,
                        onOpenQa: (id) => openDocument(
                          id,
                          selected.key,
                          journey: journeyName,
                          step: journeyStep,
                        ),
                      );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 12 : 24,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 12,
                                  children: [
                                    Text(
                                      plan == null
                                          ? '스토리보드'
                                          : journey?.name ?? '전체 스토리보드',
                                      style: theme.textTheme.titleLarge,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (plan != null)
                                      OutlinedButton.icon(
                                        onPressed: saving
                                            ? null
                                            : () =>
                                                  selectJourney(plan, journey),
                                        icon: const Icon(
                                          Icons.route_outlined,
                                          size: 18,
                                        ),
                                        label: const Text('여정 선택'),
                                      ),
                                  ],
                                ),
                                Text(
                                  journey != null && journeyStep != null
                                      ? '${journeyStep! + 1} / ${journey.steps.length}단계 · 검토 대기 $pending개'
                                      : '단계 ${journey?.steps.length ?? board.states.length}개 · 검토 대기 $pending개',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (compact) ...[
                            IconButton(
                              tooltip: vm.sessionId == null
                                  ? '프로젝트 기록'
                                  : '세션 기록',
                              onPressed: saving
                                  ? null
                                  : () => showStoryboardRecords(context, vm),
                              icon: const Icon(Icons.notes_outlined),
                            ),
                            if (plan != null)
                              IconButton(
                                tooltip: 'QA 흐름',
                                onPressed: saving
                                    ? null
                                    : () => journeys(
                                        journey == null
                                            ? 0
                                            : plan.journeys.indexOf(journey),
                                      ),
                                icon: const Icon(Icons.route_outlined),
                              ),
                          ] else ...[
                            TextButton.icon(
                              onPressed: saving
                                  ? null
                                  : () => showStoryboardRecords(context, vm),
                              icon: const Icon(Icons.notes_outlined),
                              label: Text(
                                vm.sessionId == null ? '프로젝트 기록' : '세션 기록',
                              ),
                            ),
                            if (plan != null)
                              OutlinedButton.icon(
                                onPressed: saving
                                    ? null
                                    : () => journeys(
                                        journey == null
                                            ? 0
                                            : plan.journeys.indexOf(journey),
                                      ),
                                icon: const Icon(Icons.route_outlined),
                                label: Text(
                                  journey == null
                                      ? 'QA 흐름 ${plan.journeys.length}개'
                                      : '여정 QA',
                                ),
                              ),
                          ],
                          if (vm.session == null && compact)
                            IconButton(
                              tooltip: 'QA 에이전트',
                              icon: const Icon(Icons.chat_bubble_outline),
                              onPressed: saving
                                  ? null
                                  : () => showStoryboardAgent(
                                      context,
                                      vm,
                                      state: selected,
                                    ),
                            )
                          else if (vm.session == null)
                            TextButton.icon(
                              icon: const Icon(
                                Icons.chat_bubble_outline,
                                size: 18,
                              ),
                              label: const Text('QA 에이전트'),
                              onPressed: saving
                                  ? null
                                  : () => showStoryboardAgent(
                                      context,
                                      vm,
                                      state: selected,
                                    ),
                            ),
                          PopupMenuButton<String>(
                            tooltip: '스토리보드 추가 작업',
                            enabled: !saving,
                            onSelected: (action) {
                              if (action == 'journeys' && plan != null) {
                                showJourneyStatus(plan);
                              } else if (action == 'scope') {
                                author();
                              }
                            },
                            itemBuilder: (_) => [
                              if (vm.session != null && plan != null)
                                const PopupMenuItem(
                                  value: 'journeys',
                                  child: Text('여정별 QA 현황'),
                                ),
                              const PopupMenuItem(
                                value: 'scope',
                                child: Text('범위별 QA 생성…'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: IgnorePointer(
                        ignoring: saving,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Offstage(
                                    offstage: compact && inspector != null,
                                    child: diagram,
                                  ),
                                  if (compact && inspector != null) inspector,
                                ],
                              ),
                            ),
                            if (inspector != null && !compact) ...[
                              const VerticalDivider(width: 1),
                              SizedBox(
                                width:
                                    346 *
                                    MediaQuery.textScalerOf(context).scale(1),
                                child: inspector,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (saving) const LinearProgressIndicator(),
                  ],
                );
              },
            );
            return withAgent(boardView, row: selected);
          },
        ),
      ),
    );
  }
}
