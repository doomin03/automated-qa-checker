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

typedef StoryboardDestination = ({String documentId, String? stateKey});

class StoryboardWorkspace extends StatefulWidget {
  const StoryboardWorkspace({
    required this.authoring,
    this.initialStateKey,
    this.onToggleTheme,
    super.key,
  });
  final StoryboardAuthoring authoring;
  final String? initialStateKey;
  final VoidCallback? onToggleTheme;

  @override
  State<StoryboardWorkspace> createState() => _StoryboardWorkspaceState();
}

class _StoryboardWorkspaceState extends State<StoryboardWorkspace> {
  late String? selection = widget.initialStateKey;
  String? journeyName;
  bool saving = false;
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
      final doc = vm.desktop.workspace.project?.documents
          .where((d) => d.id == id)
          .firstOrNull;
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: !saving,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'QA 목록',
            onPressed: saving ? null : () => Navigator.pop(context),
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
            if (board == null) return StoryboardSources(vm);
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
                  onOpen: (state) => openState(state, project.documents),
                );
                final inspector = selected == null
                    ? null
                    : StoryboardInspector(
                        key: ValueKey(selected.key),
                        authoring: vm,
                        board: board,
                        state: selected,
                        flow: StoryboardFlow.fromBoard(board, journey: journey),
                        documents: project.documents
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
                              tooltip: '프로젝트 기록',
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
                              label: const Text('프로젝트 기록'),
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
