import 'package:flutter/material.dart';

import '../../../features/project_workspace/models/storyboard.dart';
import '../../../features/project_workspace/models/workspace.dart';
import '../view_models/storyboard_authoring.dart';
import 'storyboard_design.dart';
import 'storyboard_details.dart';
import 'storyboard_records.dart';
import 'workbench_style.dart';

/// Details of the block the user opened. The graph remains the main navigation.
class StoryboardInspector extends StatelessWidget {
  const StoryboardInspector({
    required this.authoring,
    required this.board,
    required this.state,
    required this.documents,
    required this.onClose,
    required this.onReview,
    required this.onConnect,
    required this.onJourney,
    required this.onOpenQa,
    required this.navigation,
    required this.onAddQa,
    super.key,
  });
  final StoryboardAuthoring authoring;
  final Storyboard board;
  final StoryState state;
  final List<QaDocument> documents;
  final VoidCallback onClose;
  final ValueChanged<int?> onReview;
  final ValueChanged<String?> onConnect;
  final ValueChanged<int> onJourney;
  final ValueChanged<String> onOpenQa;
  final Widget navigation;
  final ValueChanged<String> onAddQa;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final journeys = board.plan?.journeys ?? const <QaJourney>[];
    final linkedJourneys = journeys.indexed
        .where((pair) => pair.$2.steps.contains(state.key))
        .toList();
    final recordCount = board.records
        .where((r) => r.stateKey == state.key)
        .length;
    final mapping = state.mapping;
    final byEvidence = {
      for (final status in QaEvidenceStatus.values) status: <QaDocument>[],
    };
    for (final doc in documents) {
      byEvidence[doc.evidenceStatus(board)]!.add(doc);
    }
    return Material(
      color: theme.colorScheme.surface,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  state.screen,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              IconButton(
                tooltip: '전체 흐름 보기',
                onPressed: onClose,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text(
            state.state,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (state.transition.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            SelectableText(state.transition),
          ],
          const SizedBox(height: 12),
          navigation,
          const SizedBox(height: 12),
          StoryboardDetailTile(
            icon: Icons.fact_check_outlined,
            highlighted: true,
            title: '기대 결과와 근거',
            subtitle: switch (state.choice) {
              final index? => '채택됨 · ${state.options[index].expected}',
              null
                  when state.options.length == 1 &&
                      mapping?.uncertain != true =>
                state.options.single.expected,
              _ => '검토 대기 · 후보 ${state.options.length}개',
            },
            onTap: () async {
              final decision = await showStoryboardEvidence(
                context,
                board,
                state,
              );
              if (context.mounted && decision != null) {
                if (authoring.board != board) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('스토리보드가 변경되었습니다. 최신 근거를 확인해 주세요.'),
                    ),
                  );
                  return;
                }
                onReview(decision.choice);
              }
            },
          ),
          const Divider(height: 24),
          Text('연결된 QA', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => onAddQa('functional'),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('기능 QA 추가'),
              ),
              OutlinedButton.icon(
                onPressed: () => onAddQa('design'),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('디자인 QA 추가'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (documents.isEmpty)
            Text(
              '이 단계에서 확인할 동작이나 디자인을 QA로 추가하세요.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else ...[
            for (final status in QaEvidenceStatus.values)
              for (final doc in byEvidence[status]!)
                ListTile(
                  key: ValueKey('story-open-qa-${doc.id}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(doc.name),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (status != QaEvidenceStatus.current)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: theme.colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Text(
                              status == QaEvidenceStatus.previous
                                  ? '이전 근거로 생성됨'
                                  : '생성 근거 확인 불가',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ),
                      Text(
                        doc.lastRun == null
                            ? '미실행'
                            : '${status == QaEvidenceStatus.current ? '마지막 실행' : '과거 실행'} · ${WorkbenchStyle.runLabel(doc.lastRun!.outcome)}',
                      ),
                    ],
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => onOpenQa(doc.id),
                ),
          ],
          const Divider(height: 24),
          if (linkedJourneys.isNotEmpty)
            StoryboardDetailTile(
              icon: Icons.route_outlined,
              title: '연결된 QA 흐름',
              subtitle: linkedJourneys.length == 1
                  ? linkedJourneys.single.$2.name
                  : '${linkedJourneys.length}개 · ${linkedJourneys.first.$2.name}',
              onTap: () async {
                if (linkedJourneys.length == 1) {
                  onJourney(linkedJourneys.single.$1);
                  return;
                }
                final selected = await showStoryboardDetails<int>(
                  context,
                  title: '연결된 QA 흐름',
                  subtitle: state.state,
                  builder: (context) => Column(
                    children: [
                      for (final (index, journey) in linkedJourneys)
                        StoryboardDetailTile(
                          title: journey.name,
                          icon: Icons.route_outlined,
                          subtitle: journey.sourceCase?.id ?? 'AI 제안',
                          onTap: () => Navigator.pop(context, index),
                        ),
                    ],
                  ),
                );
                if (context.mounted && selected != null) onJourney(selected);
              },
            ),
          StoryboardDetailTile(
            icon: Icons.edit_note_outlined,
            title: '기획·검토 기록',
            subtitle: recordCount == 0
                ? '작성된 기록 없음'
                : '기록 $recordCount개 · ${board.records.lastWhere((r) => r.stateKey == state.key).text}',
            onTap: () =>
                showStoryboardRecords(context, authoring, state: state),
          ),
          StoryboardDetailTile(
            icon: Icons.design_services_outlined,
            title: '디자인 기준',
            onTap: () async {
              final add = await showStoryboardDetails<bool>(
                context,
                title: '디자인 기준',
                subtitle: '${state.screen} · ${state.state}',
                builder: (dialogContext) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    if (documents.isEmpty) ...[
                      const Text('디자인 기준을 확인할 QA가 없습니다.'),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.tonalIcon(
                          onPressed: () => Navigator.pop(dialogContext, true),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('디자인 QA 추가'),
                        ),
                      ),
                    ],
                    for (final doc in documents) ...[
                      if (documents.length > 1)
                        Text(doc.name, style: theme.textTheme.titleSmall),
                      StoryboardDesign(
                        key: ValueKey(doc.id),
                        authoring: authoring,
                        document: doc,
                      ),
                    ],
                  ],
                ),
              );
              if (context.mounted && add == true) onAddQa('design');
            },
          ),
          StoryboardDetailTile(
            icon: Icons.link,
            title: '화면 연결 편집',
            subtitle: state.nextScreen ?? '연결 없음',
            onTap: () async {
              final destination = await showStoryboardDetails<String>(
                context,
                title: '이어지는 화면',
                subtitle: '${state.screen} · ${state.state}',
                builder: (context) => Column(
                  children: [
                    for (final screen in [
                      '',
                      ...board.states.map((s) => s.screen).toSet(),
                    ])
                      ListTile(
                        title: Text(screen.isEmpty ? '연결 없음' : screen),
                        selected: (state.nextScreen ?? '') == screen,
                        trailing: (state.nextScreen ?? '') == screen
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => Navigator.pop(context, screen),
                      ),
                  ],
                ),
              );
              if (context.mounted && destination != null) {
                onConnect(destination.isEmpty ? null : destination);
              }
            },
          ),
        ],
      ),
    );
  }
}
