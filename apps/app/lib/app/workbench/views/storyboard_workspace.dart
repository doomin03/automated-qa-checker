import 'package:flutter/material.dart';

import '../../../core/widgets/qa_brand.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import '../../../features/project_workspace/models/workspace.dart';
import '../view_models/storyboard_authoring.dart';
import 'project_journeys.dart';
import 'storyboard_diagram.dart';
import 'storyboard_dialog.dart';
import 'storyboard_flow.dart';
import 'storyboard_inspector.dart';
import 'storyboard_records.dart';
import 'storyboard_sources.dart';
import 'storyboard_session_setup.dart';
import 'storyboard_execution_target.dart';
import '../../../features/project_workspace/services/project_story_sources.dart';

typedef StoryboardDestination = ({String documentId, String? stateKey});

class StoryboardWorkspace extends StatefulWidget {
  const StoryboardWorkspace({
    required this.authoring,
    this.newSession = false,
    this.initialStateKey,
    this.onToggleTheme,
    super.key,
  });
  final StoryboardAuthoring authoring;
  final bool newSession;
  final String? initialStateKey;
  final VoidCallback? onToggleTheme;

  @override
  State<StoryboardWorkspace> createState() => StoryboardWorkspaceState();
}

class StoryboardWorkspaceState extends State<StoryboardWorkspace> {
  late String? selection = widget.initialStateKey;
  String? journeyName;
  bool saving = false, setupBusy = false;
  bool batchRunning = false, stoppingBatch = false;
  String batchProgress = '', batchNotice = '';
  final sourceKey = GlobalKey<StoryboardSourcesState>();
  StoryboardAuthoring get vm => widget.authoring;

  Future<void> author(StoryState state) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StoryboardDialog(vm, stateKey: state.key),
    );
    if (mounted) setState(() {});
  }

  Future<void> journeys([int? initialJourney]) async {
    final result = await showDialog<({String? document, String? state})>(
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
      Navigator.pop(context, (documentId: id, stateKey: key));
    } else if (result.state != null) {
      final within = vm.board?.plan?.journeys
          .where((j) => j.name == journeyName)
          .firstOrNull;
      setState(() {
        selection = result.state;
        if (within != null && !within.steps.contains(selection)) {
          journeyName = null;
        }
      });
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

  void pick(StoryState state) => setState(() => selection = state.key);
  void overview() => setState(() => selection = null);

  void openState(StoryState state, List<QaDocument> docs) {
    final matches = docs.where((q) => q.hasStoryboardState(state.key));
    if (matches.length == 1) {
      Navigator.pop(context, (
        documentId: matches.single.id,
        stateKey: state.key,
      ));
    } else {
      pick(state);
    }
  }

  String get executionPlatform =>
      vm.session?.inputs['executionPlatform'] as String? ?? 'web';
  String get executionTarget =>
      vm.session?.inputs['executionTarget'] as String? ?? '';

  Future<void> runBatch(
    String platform,
    String target, {
    ProjectStorySources? sources,
    String goal = '',
  }) async {
    if (batchRunning || vm.session == null) return;
    setState(() {
      batchRunning = true;
      stoppingBatch = false;
      batchProgress = sources == null ? '여정별 테스트를 준비하는 중…' : '스토리보드를 작성하는 중…';
      batchNotice = '';
    });
    bool active() => mounted && !stoppingBatch;
    void progress(String text) {
      if (active()) setState(() => batchProgress = text);
    }

    try {
      if (sources != null) {
        await vm.draftProject(sources, goal, active, progress);
      }
      if (!active()) return;
      final outcome = await vm.generateReadyJourneys(
        platform,
        target,
        active,
        progress,
      );
      if (mounted) {
        setState(
          () => batchNotice =
              '${outcome.canceled ? '중단됨 · ' : ''}테스트 ${outcome.generated}개 생성 · 기존 ${outcome.existing}개 · 대기 ${outcome.pending.length}개',
        );
      }
    } catch (e) {
      if (mounted) {
        final message = stoppingBatch
            ? '생성을 중단했습니다. 저장된 작업부터 이어갈 수 있습니다.'
            : e.toString();
        setState(() => batchNotice = message);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) {
        setState(() {
          if (stoppingBatch && batchNotice.isEmpty) batchNotice = '생성을 중단했습니다.';
          batchRunning = false;
          stoppingBatch = false;
          setupBusy = false;
        });
      }
    }
  }

  Future<void> stopBatch() async {
    if (stoppingBatch) return;
    setState(() => stoppingBatch = true);
    try {
      await vm.cancelDraft();
    } catch (e) {
      if (mounted) setState(() => batchProgress = e.toString());
    }
  }

  Future<void> resumeBatch({bool editTarget = false}) async {
    var platform = executionPlatform, target = executionTarget;
    if (editTarget || target.isEmpty) {
      final result = await showDialog<(String, String)>(
        context: context,
        builder: (_) => JourneyTargetDialog(platform, target),
      );
      if (result == null || !mounted) return;
      platform = result.$1;
      target = result.$2;
    }
    await runBatch(platform, target);
  }

  Widget batchStatus(ProjectFlowPlan plan, bool compact) {
    final platform = executionPlatform, target = executionTarget;
    final complete = plan.journeys
        .where((j) => vm.journeyBatchComplete(j, platform, target))
        .length;
    final pending = vm.pendingJourneyReasons(platform, target);
    final reasons = {
      for (final item in vm.session!.lastBatchReasons.entries)
        if (!pending.containsKey(item.key) &&
            !plan.journeys.any(
              (j) =>
                  j.name == item.key &&
                  vm.journeyBatchComplete(j, platform, target),
            ))
          item.key: '지난 생성 · ${item.value}',
      ...pending,
    };
    final actionLabel = target.isEmpty ? '실행 대상 지정' : '테스트 이어서 생성';
    return ExpansionTile(
      key: const ValueKey('session-batch-status'),
      dense: true,
      leading: Icon(
        complete == plan.journeys.length
            ? Icons.task_alt
            : Icons.playlist_add_check,
      ),
      title: Text(
        '여정 테스트 $complete/${plan.journeys.length}개',
        style: Theme.of(context).textTheme.labelLarge,
      ),
      subtitle: batchNotice.isEmpty && reasons.isEmpty
          ? null
          : Text(
              batchNotice.isNotEmpty ? batchNotice : reasons.values.first,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      trailing: complete == plan.journeys.length
          ? null
          : (compact
                ? IconButton(
                    tooltip: actionLabel,
                    onPressed: saving ? null : resumeBatch,
                    icon: const Icon(Icons.playlist_add_check),
                  )
                : OutlinedButton.icon(
                    onPressed: saving ? null : resumeBatch,
                    icon: const Icon(Icons.playlist_add_check, size: 17),
                    label: Text(actionLabel),
                  )),
      controlAffinity: ListTileControlAffinity.trailing,
      childrenPadding: EdgeInsets.fromLTRB(
        compact ? 12 : 24,
        0,
        compact ? 12 : 24,
        8,
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (reasons.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 104),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final e in reasons.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('${e.key} · ${e.value}'),
                  ),
              ],
            ),
          ),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          children: [
            if (target.isNotEmpty)
              TextButton(
                onPressed: saving ? null : () => resumeBatch(editTarget: true),
                child: const Text('실행 대상 변경'),
              ),
          ],
        ),
      ],
    );
  }

  bool get inputBusy =>
      setupBusy &&
      (vm.board == null || (widget.newSession && vm.session == null));

  Future<bool> prepareToLeave() async {
    if (saving || inputBusy || batchRunning) {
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop:
          !saving &&
          !inputBusy &&
          !batchRunning &&
          vm.session == null &&
          !widget.newSession,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) backToList();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'QA 목록',
            onPressed: saving || inputBusy || batchRunning ? null : backToList,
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
            if (batchRunning) {
              return Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('QA 생성 중', style: theme.textTheme.titleLarge),
                        const SizedBox(height: 12),
                        const LinearProgressIndicator(),
                        const SizedBox(height: 12),
                        Text(
                          stoppingBatch ? '진행 중인 요청을 중단하는 중…' : batchProgress,
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: stoppingBatch ? null : stopBatch,
                            icon: const Icon(Icons.stop_circle_outlined),
                            label: const Text('생성 중단'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }
            if (widget.newSession && vm.session == null) {
              return StoryboardSessionSetup(
                vm,
                onCreated: () {
                  if (mounted) setState(() => setupBusy = false);
                },
                onBusy: (v) => setState(() => setupBusy = v),
              );
            }
            if (board == null) {
              return StoryboardSources(
                vm,
                key: sourceKey,
                sessionMode: vm.session != null,
                onGenerateProject: vm.session == null
                    ? null
                    : (sources, goal) => runBatch(
                        executionPlatform,
                        executionTarget,
                        sources: sources,
                        goal: goal,
                      ),
                onBusy: (v) => setState(() => setupBusy = v),
              );
            }
            final selected = board.states
                .where((s) => s.key == selection)
                .firstOrNull;
            final plan = board.plan;
            final journey = plan?.journeys
                .where((j) => j.name == journeyName)
                .firstOrNull;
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
            return LayoutBuilder(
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
                );
                final inspector = selected == null
                    ? null
                    : StoryboardInspector(
                        key: ValueKey(selected.key),
                        authoring: vm,
                        board: board,
                        state: selected,
                        flow: StoryboardFlow.fromBoard(board, journey: journey),
                        documents: vm.documents
                            .where((q) => q.hasStoryboardState(selected.key))
                            .toList(),
                        onSelect: pick,
                        onClose: overview,
                        onReview: (choice) => change(
                          () => vm.review(selected, choice, () => mounted),
                        ),
                        onConnect: (screen) => change(
                          () => vm.connect(selected, screen, () => mounted),
                        ),
                        onGenerate: () => author(selected),
                        onJourney: journeys,
                        onOpenQa: (id) => Navigator.pop(context, (
                          documentId: id,
                          stateKey: selected.key,
                        )),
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
                                if (plan == null)
                                  Text(
                                    '스토리보드',
                                    style: theme.textTheme.titleLarge,
                                  )
                                else
                                  PopupMenuButton<int>(
                                    tooltip: 'TC 여정 선택',
                                    enabled: !saving,
                                    initialValue: journey == null
                                        ? -1
                                        : plan.journeys.indexOf(journey),
                                    onSelected: (index) => setState(() {
                                      journeyName = index < 0
                                          ? null
                                          : plan.journeys[index].name;
                                      selection = null;
                                    }),
                                    itemBuilder: (_) => [
                                      const PopupMenuItem(
                                        value: -1,
                                        child: Text('전체 스토리보드'),
                                      ),
                                      for (final (i, j)
                                          in plan.journeys.indexed)
                                        PopupMenuItem(
                                          value: i,
                                          child: Text(
                                            [
                                              ?j.sourceCase?.id,
                                              j.name,
                                            ].join(' · '),
                                          ),
                                        ),
                                    ],
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            journey?.name ?? '전체 스토리보드',
                                            style: theme.textTheme.titleLarge,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const Icon(Icons.arrow_drop_down),
                                      ],
                                    ),
                                  ),
                                Text(
                                  '단계 ${journey?.steps.length ?? board.states.length}개 · 검토 대기 $pending개',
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
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    if (vm.session != null && plan != null)
                      batchStatus(plan, compact),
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
          },
        ),
      ),
    );
  }
}
