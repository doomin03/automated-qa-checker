import 'package:flutter/material.dart';

import '../../../features/project_workspace/models/storyboard.dart';
import '../../../features/project_workspace/models/workspace.dart';
import '../view_models/storyboard_authoring.dart';
import 'storyboard_design.dart';
import 'storyboard_flow.dart';
import 'storyboard_records.dart';

/// Details of the block the user opened. The graph remains the main navigation.
class StoryboardInspector extends StatelessWidget {
  const StoryboardInspector({
    required this.authoring,
    required this.board,
    required this.flow,
    required this.state,
    required this.documents,
    required this.onClose,
    required this.onSelect,
    required this.onReview,
    required this.onConnect,
    required this.onGenerate,
    required this.onJourney,
    required this.onOpenQa,
    super.key,
  });
  final StoryboardAuthoring authoring;
  final Storyboard board;
  final StoryboardFlow flow;
  final StoryState state;
  final List<QaDocument> documents;
  final VoidCallback onClose, onGenerate;
  final ValueChanged<StoryState> onSelect;
  final ValueChanged<int?> onReview;
  final ValueChanged<String?> onConnect;
  final ValueChanged<int> onJourney;
  final ValueChanged<String> onOpenQa;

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
          Text(state.state, style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          SelectableText(state.transition),
          const SizedBox(height: 12),
          _nextStep(context),
          const Divider(height: 24),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            leading: const Icon(Icons.fact_check_outlined),
            title: const Text('기대 결과와 근거'),
            subtitle: Text(
              switch (state.choice) {
                final index? => '채택됨 · ${state.options[index].expected}',
                null
                    when state.options.length == 1 &&
                        mapping?.uncertain != true =>
                  state.options.single.expected,
                _ => '검토 대기 · 후보 ${state.options.length}개',
              },
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            children: [
              if (mapping != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${mapping.uncertain ? '확인 필요' : '기능 매핑'} · ${mapping.feature}',
                  ),
                  subtitle: SelectableText(
                    '${mapping.quote}\n${mapping.reference}',
                  ),
                ),
              for (final (i, option) in state.options.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(option.expected, style: theme.textTheme.titleSmall),
                      const SizedBox(height: 4),
                      SelectableText(option.quote),
                      SelectableText(
                        board.sourceFor(option).reference,
                        style: theme.textTheme.bodySmall,
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () =>
                              onReview(state.choice == i ? null : i),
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
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (linkedJourneys.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              leading: const Icon(Icons.route_outlined),
              title: Text('연결된 QA 흐름 ${linkedJourneys.length}개'),
              children: [
                for (final (i, journey) in linkedJourneys)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(journey.name),
                    subtitle: Text(journey.sourceCase?.id ?? 'AI 제안'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => onJourney(i),
                  ),
              ],
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.edit_note_outlined),
            title: const Text('기획·검토 기록'),
            subtitle: recordCount == 0 ? null : Text('기록 $recordCount개'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                showStoryboardRecords(context, authoring, state: state),
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            leading: const Icon(Icons.design_services_outlined),
            title: const Text('디자인 기준'),
            children: [
              if (documents.isEmpty)
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('디자인 기준을 확인할 QA가 없습니다.'),
                ),
              for (final doc in documents) ...[
                if (documents.length > 1)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(doc.name, style: theme.textTheme.titleSmall),
                  ),
                StoryboardDesign(
                  key: ValueKey(doc.id),
                  authoring: authoring,
                  document: doc,
                ),
              ],
            ],
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            leading: const Icon(Icons.link),
            title: const Text('화면 연결 편집'),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<String>(
                  key: ValueKey((state.key, state.nextScreen)),
                  initialValue: state.nextScreen ?? '',
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '이어지는 화면'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('연결 없음')),
                    for (final screen
                        in board.states.map((s) => s.screen).toSet())
                      DropdownMenuItem(
                        value: screen,
                        child: Text(screen, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) onConnect(v.isEmpty ? null : v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (documents.isNotEmpty) ...[
            Text('연결된 QA', style: theme.textTheme.titleSmall),
            for (final doc in documents)
              ListTile(
                key: ValueKey('story-open-qa-${doc.id}'),
                contentPadding: EdgeInsets.zero,
                title: Text(doc.name),
                subtitle: Text(
                  doc.lastRun == null
                      ? '미실행'
                      : '마지막 실행 · ${doc.lastRun!.outcome}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => onOpenQa(doc.id),
              ),
          ],
          OutlinedButton.icon(
            onPressed: onGenerate,
            icon: const Icon(Icons.add),
            label: const Text('QA 초안 생성'),
          ),
        ],
      ),
    );
  }

  Widget _nextStep(BuildContext context) {
    final exact = flow.nextStates(state.key),
        screens = flow.nextScreens(state.key);
    if (exact.isEmpty && screens.isEmpty) {
      return Text('다음 단계 연결 없음', style: Theme.of(context).textTheme.bodySmall);
    }
    if (exact.length == 1 && screens.isEmpty) {
      final next = exact.single;
      return FilledButton.tonalIcon(
        key: const ValueKey('story-next'),
        icon: const Icon(Icons.arrow_forward),
        label: Text('다음 · ${next.screen} / ${next.state}'),
        onPressed: () => onSelect(next),
      );
    }
    final exactKeys = exact.map((s) => s.key).toSet();
    return MenuAnchor(
      menuChildren: [
        for (final next in exact)
          MenuItemButton(
            onPressed: () => onSelect(next),
            child: Text('${next.screen} / ${next.state}'),
          ),
        for (final screen in screens)
          SubmenuButton(
            menuChildren: [
              for (final next in board.states.where(
                (s) => s.screen == screen && !exactKeys.contains(s.key),
              ))
                MenuItemButton(
                  onPressed: () => onSelect(next),
                  child: Text(next.state),
                ),
            ],
            child: Text('$screen · 상태 선택'),
          ),
      ],
      builder: (context, controller, _) => FilledButton.tonalIcon(
        key: const ValueKey('story-next'),
        icon: const Icon(Icons.alt_route_outlined),
        label: const Text('다음 단계 선택'),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}
