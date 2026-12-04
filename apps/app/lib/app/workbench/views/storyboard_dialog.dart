import 'storyboard_agent_panel.dart';

import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import '../view_models/storyboard_authoring.dart';
import 'storyboard_details.dart';
import 'storyboard_execution_target.dart';

class StoryboardDialog extends StatefulWidget {
  const StoryboardDialog(
    this.authoring, {
    this.stateKey,
    this.initialKind,
    this.initialRequest = '',
    this.nextLabel,
    super.key,
  });
  final String? stateKey, initialKind, nextLabel;
  final String initialRequest;
  final StoryboardAuthoring authoring;
  @override
  State<StoryboardDialog> createState() => _StoryboardDialogState();
}

class _StoryboardDialogState extends State<StoryboardDialog> {
  late final TextEditingController target;
  late final TextEditingController request;
  late String platform;
  late String kind;
  String message = '';
  bool busy = false, saved = false;
  int index = 0;
  StoryScope scope = StoryScope.state;
  final targetDrafts = <String, String>{};
  StoryboardAuthoring get vm => widget.authoring;

  @override
  void initState() {
    super.initState();
    kind = widget.initialKind == 'design' ? 'design' : 'functional';
    request = TextEditingController(text: widget.initialRequest);
    platform = vm.session?.executionPlatform ?? 'web';
    target = TextEditingController(text: vm.session?.executionTarget);
  }

  @override
  void dispose() {
    target.dispose();
    request.dispose();
    super.dispose();
  }

  Future<void> perform(
    Storyboard displayedBoard,
    Future<String> Function() action,
  ) async {
    if (busy) return;
    if (vm.board != displayedBoard) {
      setState(() => message = '스토리보드가 변경되었습니다. 최신 근거를 확인해 주세요.');
      return;
    }
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final result = await action();
      if (mounted) setState(() => message = result);
    } catch (e) {
      if (mounted) setState(() => message = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> review(Storyboard board, StoryState state) async {
    final decision = await showStoryboardEvidence(context, board, state);
    if (!mounted || decision == null) return;
    await saveReview(board, state, decision.choice);
  }

  Future<void> saveReview(Storyboard board, StoryState state, int? choice) =>
      perform(board, () async {
        await vm.review(state, choice, () => mounted);
        return '검토 결정을 저장했습니다.';
      });

  void addAnother(String nextKind) {
    setState(() {
      kind = nextKind;
      saved = false;
      message = '';
      request.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final board = vm.board;
    final singleRow = widget.stateKey != null;
    final current = singleRow
        ? board?.states.where((s) => s.key == widget.stateKey).firstOrNull
        : board?.states.elementAtOrNull(index);
    final rows = current == null
        ? const <StoryState>[]
        : board!.scoped(scope, current);
    final theme = Theme.of(context);
    String? exclusion(StoryState state) =>
        vm.exclusion(state, platform, kind, target.text, request: request.text);
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        title: Text(
          saved
              ? 'QA를 저장했습니다'
              : singleRow
              ? '이 행의 QA XML 생성'
              : '범위별 QA XML 생성',
        ),
        content: SizedBox(
          width: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (saved && current != null) ...[
                Text(
                  '${current.screen} · ${current.state}',
                  style: theme.textTheme.titleMedium,
                ),
                if (message.isNotEmpty) SelectableText(message),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => addAnother('functional'),
                      icon: const Icon(Icons.add),
                      label: const Text('기능 QA 추가'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => addAnother('design'),
                      icon: const Icon(Icons.add),
                      label: const Text('디자인 QA 추가'),
                    ),
                  ],
                ),
              ] else if (current == null)
                const Text('생성할 스토리보드 행을 찾을 수 없습니다.')
              else ...[
                if (singleRow || board?.states.length == 1)
                  Text(
                    '${current.screen} · ${current.state}',
                    style: theme.textTheme.titleMedium,
                  )
                else ...[
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${current.screen} · ${current.state}',
                        style: theme.textTheme.titleMedium,
                      ),
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () async {
                                final choice = await pickStoryboardItem(
                                  context,
                                  title: '기준 행 선택',
                                  labels: [
                                    for (final row in board!.states)
                                      '${row.screen} · ${row.state}',
                                  ],
                                  selected: index,
                                );
                                if (mounted &&
                                    choice != null &&
                                    board == vm.board) {
                                  setState(() => index = choice);
                                }
                              },
                        icon: const Icon(Icons.list_alt_outlined, size: 18),
                        label: const Text('기준 행 선택'),
                      ),
                    ],
                  ),
                  FieldCaption(
                    '생성 범위',
                    child: SegmentedButton<StoryScope>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: StoryScope.state,
                          label: Text('현재 상태'),
                        ),
                        ButtonSegment(
                          value: StoryScope.screen,
                          label: Text('현재 화면'),
                        ),
                        ButtonSegment(
                          value: StoryScope.project,
                          label: Text('전체 프로젝트'),
                        ),
                      ],
                      selected: {scope},
                      onSelectionChanged: busy
                          ? null
                          : (values) => setState(() => scope = values.single),
                    ),
                  ),
                ],
                SelectableText(current.transition),
                if (singleRow && current.choice == null) ...[
                  Text('기대 결과와 근거', style: theme.textTheme.titleSmall),
                  StoryboardEvidenceOptions(
                    board: board!,
                    state: current,
                    onReview: busy
                        ? null
                        : (choice) => saveReview(board, current, choice),
                  ),
                ] else ...[
                  if (current.choice != null)
                    Text('채택됨 · ${current.options[current.choice!].expected}')
                  else
                    Text('검토 대기 · 후보 ${current.options.length}개'),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: busy ? null : () => review(board!, current),
                      icon: const Icon(Icons.fact_check_outlined),
                      label: const Text('근거 검토'),
                    ),
                  ),
                ],
                const Divider(height: 1),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final entry in const {
                        'functional': '기능 QA',
                        'design': '디자인 QA',
                      }.entries)
                        ChoiceChip(
                          label: Text(entry.value),
                          selected: kind == entry.key,
                          onSelected: busy
                              ? null
                              : (_) => setState(() => kind = entry.key),
                        ),
                    ],
                  ),
                ),
                if (singleRow)
                  FieldCaption(
                    '검증할 내용 (선택)',
                    child: TextField(
                      key: const ValueKey('story-qa-request'),
                      controller: request,
                      enabled: !busy,
                      minLines: 2,
                      maxLines: 4,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: kind == 'design'
                            ? '예: 작은 화면에서 버튼과 안내 문구가 겹치는지 확인'
                            : '예: 입력을 취소하고 다시 시도하는 경우 확인',
                      ),
                    ),
                  ),
                StoryboardExecutionTarget(
                  platform: platform,
                  controller: target,
                  enabled: !busy,
                  onPlatform: (value) => setState(() {
                    targetDrafts[platform] = target.text;
                    platform = value;
                    target.text = targetDrafts[value] ?? '';
                  }),
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: target,
                  builder: (context, value, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final row in rows)
                        if (!singleRow || exclusion(row) != null)
                          Text(
                            [
                              if (!singleRow) '${row.screen} / ${row.state}',
                              switch (exclusion(row)) {
                                '이미 생성됨' when singleRow => '이미 생성한 QA입니다. 다른 검증 내용을 입력하거나 QA 종류를 바꿔 주세요.',
                                final reason? => reason,
                                null => '생성 대상',
                              },
                            ].join(' · '),
                            style: theme.textTheme.bodySmall,
                          ),
                    ],
                  ),
                ),
              ],
              if (busy) const LinearProgressIndicator(),
              if (!saved && message.isNotEmpty) SelectableText(message),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('닫기'),
          ),
          if (saved) ...[
            if (widget.nextLabel case final next?)
              FilledButton.icon(
                onPressed: () => Navigator.pop(context, true),
                icon: const Icon(Icons.arrow_forward),
                label: Text(next),
              ),
          ] else
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: target,
              builder: (context, value, _) => FilledButton.icon(
                icon: const Icon(Icons.code),
                label: const Text('터미널에서 QA XML 작성'),
                onPressed:
                    busy ||
                        current == null ||
                        !rows.any((s) => exclusion(s) == null)
                    ? null
                    : () => perform(board!, () async {
                        final originalIds = vm.documents
                            .map((q) => q.id)
                            .toSet();
                        await showStoryboardAgent(
                          context,
                          vm,
                          state: current,
                          kind: kind,
                          platform: platform,
                          target: value.text.trim(),
                          request:
                              '범위 ${scope.name}, 종류 $kind, 플랫폼 $platform, 실행 대상 ${value.text.trim()}. ${request.text.trim()}\n검증 범위에 맞는 QA XML 후보를 drafts/에 작성하세요.',
                        );
                        final count = vm.documents
                            .where((q) => !originalIds.contains(q.id))
                            .length;
                        if (mounted && singleRow && count > 0) saved = true;
                        return count == 0
                            ? '터미널을 닫았습니다.'
                            : 'QA $count개를 가져왔습니다.';
                      }),
              ),
            ),
        ],
      ),
    );
  }
}
