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

  Future<void> perform(Future<String> Function() action) async {
    if (busy) return;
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
    await perform(() async {
      await vm.review(state, decision.choice, () => mounted);
      return '검토 결정을 저장했습니다.';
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
              if (saved && current != null)
                Text(
                  '${current.screen} · ${current.state}',
                  style: theme.textTheme.titleMedium,
                )
              else if (current == null)
                const Text('생성할 스토리보드 행을 찾을 수 없습니다.')
              else ...[
                if (singleRow)
                  Text(
                    '${current.screen} · ${current.state}',
                    style: theme.textTheme.titleMedium,
                  )
                else ...[
                  DropdownButtonFormField<int>(
                    initialValue: index,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: '기준 행'),
                    items: [
                      for (final (i, s) in board!.states.indexed)
                        DropdownMenuItem(
                          value: i,
                          child: Text(
                            '${s.screen} · ${s.state}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (v) {
                            if (v != null) setState(() => index = v);
                          },
                  ),
                  DropdownButtonFormField<StoryScope>(
                    initialValue: scope,
                    decoration: const InputDecoration(labelText: '생성 범위'),
                    items: const [
                      DropdownMenuItem(
                        value: StoryScope.state,
                        child: Text('현재 상태'),
                      ),
                      DropdownMenuItem(
                        value: StoryScope.screen,
                        child: Text('현재 화면'),
                      ),
                      DropdownMenuItem(
                        value: StoryScope.project,
                        child: Text('전체 프로젝트'),
                      ),
                    ],
                    onChanged: busy
                        ? null
                        : (v) {
                            if (v != null) setState(() => scope = v);
                          },
                  ),
                ],
                SelectableText(current.transition),
                StoryboardDetailTile(
                  icon: Icons.fact_check_outlined,
                  title: '기대 결과와 근거',
                  subtitle: current.choice == null
                      ? '검토 대기 · 후보 ${current.options.length}개'
                      : '채택됨 · ${current.options[current.choice!].expected}',
                  onTap: busy ? null : () => review(board!, current),
                ),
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
                    platform = value;
                    target.clear();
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
              if (message.isNotEmpty) SelectableText(message),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('닫기'),
          ),
          if (saved) ...[
            OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('같은 행에 더 추가'),
              onPressed: () => setState(() {
                saved = false;
                message = '';
                request.clear();
              }),
            ),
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
                label: const Text('QA XML 생성'),
                onPressed:
                    busy ||
                        current == null ||
                        !rows.any((s) => exclusion(s) == null)
                    ? null
                    : () => perform(() async {
                        final count = await vm.generate(
                          scope,
                          current,
                          platform,
                          kind,
                          value.text.trim(),
                          () => mounted,
                          request: request.text,
                        );
                        if (mounted && singleRow && count > 0) saved = true;
                        return '검증을 통과한 QA $count개를 프로젝트에 저장했습니다.';
                      }),
              ),
            ),
        ],
      ),
    );
  }
}
