import 'package:flutter/material.dart';

import '../../../core/widgets/qa_brand.dart';

import '../../../features/project_workspace/models/storyboard.dart';
import '../../../features/project_workspace/models/workspace.dart';
import '../view_models/storyboard_authoring.dart';
import 'storyboard_dialog.dart';
import 'storyboard_graph.dart';
import 'storyboard_sources.dart';
import 'project_journeys.dart';
import 'storyboard_design.dart';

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
  bool showTree = true, details = false, design = false, saving = false;
  StoryboardAuthoring get vm => widget.authoring;
  Future<void> author([StoryState? state]) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StoryboardDialog(vm, stateKey: state?.key),
    );
    if (mounted) setState(() {});
  }

  Future<void> journeys() async {
    final result = await showDialog<({String? document, String? state})>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ProjectJourneys(vm),
    );
    if (!mounted || result == null) return;
    if (result.document != null) {
      Navigator.pop(context, result.document);
      return;
    }
    final state = vm.board?.states
        .where((s) => s.key == result.state)
        .firstOrNull;
    if (state != null) pick(state);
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

  void pick(StoryState s) {
    setState(() {
      selection = s.key;
      details = true;
    });
  }

  void openState(StoryState s, List<QaDocument> docs) {
    pick(s);
    final linked = docs.where((q) => q.hasStoryboardState(s.key)).toList();
    if (linked.length == 1) Navigator.pop(context, linked.single.id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context),
        dark = Theme.of(context).brightness == Brightness.dark;
    return Theme(
      data: theme,
      child: Builder(
        builder: (context) => PopScope(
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
                    dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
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
                if (board == null) {
                  return StoryboardSources(vm);
                }
                final groups = <String, List<StoryState>>{};
                for (final s in board.states) {
                  (groups[s.screen] ??= []).add(s);
                }
                final selected =
                    board.states.where((s) => s.key == selection).firstOrNull ??
                    board.states.first;
                final docs = project.documents
                    .where((d) => d.hasStoryboardState(selected.key))
                    .toList();
                return LayoutBuilder(
                  builder: (context, b) {
                    final narrow = b.maxWidth < 800;
                    final inspector = _inspector(
                      context,
                      board,
                      selected,
                      groups.keys.toList(),
                      docs,
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            children: [
                              if (!narrow)
                                IconButton(
                                  tooltip: '화면 목록 접기 또는 펼치기',
                                  icon: const Icon(Icons.view_sidebar_outlined),
                                  onPressed: () =>
                                      setState(() => showTree = !showTree),
                                ),
                              Text('스토리보드', style: theme.textTheme.titleLarge),
                              Text(
                                '검토 ${board.states.where((s) => s.choice != null).length} / ${board.states.length}',
                              ),
                              if (board.plan != null)
                                TextButton.icon(
                                  onPressed: saving ? null : journeys,
                                  icon: const Icon(Icons.route_outlined),
                                  label: Text(
                                    'QA 흐름 ${board.plan!.journeys.length}개',
                                  ),
                                ),
                              if (narrow)
                                TextButton.icon(
                                  onPressed: () =>
                                      setState(() => details = !details),
                                  icon: Icon(
                                    details
                                        ? Icons.account_tree_outlined
                                        : Icons.tune,
                                  ),
                                  label: Text(details ? '그래프 보기' : '상태 상세'),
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
                                if (!narrow && showTree && b.maxWidth >= 1060)
                                  SizedBox(
                                    width: 180,
                                    child: ListView(
                                      padding: const EdgeInsets.all(10),
                                      children: [
                                        for (final entry in groups.entries) ...[
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 8,
                                            ),
                                            child: Text(
                                              entry.key,
                                              style: theme.textTheme.titleSmall,
                                            ),
                                          ),
                                          for (final state in entry.value)
                                            ListTile(
                                              dense: true,
                                              selected:
                                                  state.key == selected.key,
                                              title: Text(state.state),
                                              onTap: () => pick(state),
                                            ),
                                        ],
                                      ],
                                    ),
                                  ),
                                if (!narrow || !details)
                                  Expanded(
                                    child: StoryboardGraph(
                                      groups: groups,
                                      selected: selected,
                                      onSelect: pick,
                                      onOpen: (s) =>
                                          openState(s, project.documents),
                                    ),
                                  ),
                                if (!narrow || details) ...[
                                  const VerticalDivider(width: 1),
                                  if (narrow)
                                    Expanded(child: inspector)
                                  else
                                    SizedBox(
                                      width: b.maxWidth < 1000 ? 290 : 330,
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
        ),
      ),
    );
  }

  Widget _inspector(
    BuildContext context,
    Storyboard board,
    StoryState state,
    List<String> screens,
    List<QaDocument> docs,
  ) {
    final theme = Theme.of(context), next = screens.indexOf(state.screen) + 1;
    return Material(
      color: theme.colorScheme.surface,
      child: ListView(
        key: PageStorageKey('details-${state.key}'),
        padding: const EdgeInsets.all(16),
        children: [
          Text(state.screen, style: theme.textTheme.labelLarge),
          Text(state.state, style: theme.textTheme.titleLarge),
          if (state.mapping case final mapping?)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                '${mapping.uncertain ? '확인 필요' : '기능 매핑'} · ${mapping.feature}',
              ),
              children: [
                SelectableText(mapping.reference),
                SelectableText(mapping.quote),
              ],
            ),
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('상태 검토')),
              ButtonSegment(value: true, label: Text('디자인 기준')),
            ],
            selected: {design},
            onSelectionChanged: (v) => setState(() => design = v.single),
          ),
          const SizedBox(height: 16),
          if (!design) ...[
            Text(state.transition),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey((state.key, state.nextScreen)),
              initialValue: state.nextScreen ?? '',
              isExpanded: true,
              decoration: const InputDecoration(labelText: '이어지는 화면'),
              items: [
                const DropdownMenuItem(value: '', child: Text('연결 없음')),
                for (final screen in screens)
                  DropdownMenuItem(
                    value: screen,
                    child: Text(screen, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) {
                if (v != null) {
                  change(
                    () =>
                        vm.connect(state, v.isEmpty ? null : v, () => mounted),
                  );
                }
              },
            ),
            if (state.nextScreen != null)
              TextButton(
                onPressed: () => pick(
                  board.states.firstWhere((s) => s.screen == state.nextScreen),
                ),
                child: Text('${state.nextScreen} 화면 보기'),
              ),
            const Divider(height: 24),
            Text('기대 결과와 근거', style: theme.textTheme.titleSmall),
            for (final (i, option) in state.options.indexed)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(option.expected),
                      const SizedBox(height: 4),
                      SelectableText(option.quote),
                      Text(
                        board.sourceFor(option).reference,
                        style: theme.textTheme.bodySmall,
                      ),
                      TextButton.icon(
                        onPressed: () => change(
                          () => vm.review(
                            state,
                            state.choice == i ? null : i,
                            () => mounted,
                          ),
                        ),
                        icon: Icon(
                          state.choice == i
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          size: 16,
                        ),
                        label: Text(
                          state.choice == i ? '채택됨 · 보류하기' : '이 근거 채택',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          if (docs.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('연결된 QA', style: theme.textTheme.titleSmall),
            for (final doc in docs)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(doc.name),
                    subtitle: Text(
                      doc.lastRun == null
                          ? '미실행'
                          : '마지막 실행 · ${doc.lastRun!.outcome}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pop(context, doc.id),
                  ),
                  if (design)
                    StoryboardDesign(
                      key: ValueKey(doc.id),
                      authoring: vm,
                      document: doc,
                    ),
                ],
              ),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(design ? '디자인 기준을 확인할 QA가 없습니다.' : '연결된 QA가 없습니다.'),
            ),
          FilledButton.icon(
            onPressed: () => author(state),
            icon: const Icon(Icons.add),
            label: const Text('QA 초안 생성'),
          ),
          if (next < screens.length)
            TextButton(
              onPressed: () => pick(
                board.states.firstWhere((s) => s.screen == screens[next]),
              ),
              child: const Text('다음 화면 검토'),
            ),
        ],
      ),
    );
  }
}
