import 'package:flutter/material.dart';

import '../../../features/project_workspace/models/storyboard.dart';
import '../view_models/storyboard_authoring.dart';

class StoryboardDialog extends StatefulWidget {
  const StoryboardDialog(this.authoring, {this.stateKey, super.key});
  final String? stateKey;
  final StoryboardAuthoring authoring;
  @override
  State<StoryboardDialog> createState() => _StoryboardDialogState();
}

class _StoryboardDialogState extends State<StoryboardDialog> {
  final target = TextEditingController();
  String platform = 'web', kind = 'functional', message = '';
  bool busy = false;
  int index = 0;
  StoryScope scope = StoryScope.state;
  StoryboardAuthoring get vm => widget.authoring;
  @override
  void initState() {
    super.initState();
    final initial =
        vm.board?.states.indexWhere((s) => s.key == widget.stateKey) ?? -1;
    if (initial >= 0) index = initial;
  }

  @override
  void dispose() {
    target.dispose();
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

  Widget dropdown<T>(T value, Map<T, String> values, void Function(T) change) =>
      DropdownButton<T>(
        value: value,
        items: values.entries
            .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
            .toList(),
        onChanged: (v) {
          if (v != null) setState(() => change(v));
        },
      );
  @override
  Widget build(BuildContext context) {
    final board = vm.board;
    final current = board?.states[index];
    final rows = board != null && current != null
        ? board.scoped(scope, current)
        : <StoryState>[];
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: const Text('프로젝트 스토리보드'),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                IgnorePointer(
                  ignoring: busy,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      if (current != null) ...[
                        for (final s in board!.sources.where(
                          (s) =>
                              board.plan == null ||
                              current.mapping?.reference == s.reference ||
                              current.options.any(
                                (o) => o.reference == s.reference,
                              ),
                        ))
                          SelectableText(
                            '${s.role} · ${s.reference} · ${s.version.substring(0, 12)}',
                          ),
                        DropdownButton<int>(
                          isExpanded: true,
                          value: index,
                          items: [
                            for (var i = 0; i < board.states.length; i++)
                              DropdownMenuItem(
                                value: i,
                                child: Text(
                                  '${board.states[i].screen} / ${board.states[i].state}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => index = v);
                          },
                        ),
                        SelectableText(current.transition),
                        Text(
                          current.choice == null
                              ? (current.options.length > 1
                                    ? '근거가 충돌합니다. 채택할 기대 결과를 선택하세요.'
                                    : '기대 결과를 확인하세요.')
                              : '기대 결과 확정됨',
                        ),
                        for (final (i, o) in current.options.indexed)
                          ListTile(
                            selected: i == current.choice,
                            title: Text(o.expected),
                            subtitle: SelectableText(
                              '${o.reference ?? o.role} · ${o.quote}',
                            ),
                            trailing: TextButton(
                              onPressed: () => perform(() async {
                                await vm.review(current, i, () => mounted);
                                return '검토 결정을 저장했습니다.';
                              }),
                              child: Text(i == current.choice ? '채택됨' : '채택'),
                            ),
                          ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () => perform(() async {
                              await vm.review(current, null, () => mounted);
                              return '보류했습니다. 다른 화면을 선택할 수 있습니다.';
                            }),
                            child: const Text('검토 보류'),
                          ),
                        ),
                        const Divider(),
                        Wrap(
                          spacing: 18,
                          children: [
                            dropdown(scope, {
                              StoryScope.state: '현재 상태',
                              StoryScope.screen: '현재 화면',
                              StoryScope.project: '전체 프로젝트',
                            }, (v) => scope = v),
                            dropdown(
                              platform,
                              {'web': '웹', 'android': 'Android', 'ios': 'iOS'},
                              (v) {
                                platform = v;
                                target.clear();
                              },
                            ),
                            dropdown(kind, {
                              'functional': '기능 QA',
                              'design': '디자인 QA',
                            }, (v) => kind = v),
                          ],
                        ),
                        TextField(
                          controller: target,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: platform == 'web' ? '실행 URL' : '앱 식별자',
                          ),
                        ),
                        for (final s in rows)
                          Text(
                            '${s.screen} / ${s.state} · ${vm.exclusion(s, platform, kind, target.text) ?? '생성 대상'}',
                          ),
                        FilledButton(
                          onPressed:
                              rows.every(
                                (s) =>
                                    vm.exclusion(
                                      s,
                                      platform,
                                      kind,
                                      target.text,
                                    ) !=
                                    null,
                              )
                              ? null
                              : () => perform(() async {
                                  final n = await vm.generate(
                                    scope,
                                    current,
                                    platform,
                                    kind,
                                    target.text.trim(),
                                    () => mounted,
                                  );
                                  return 'Engine 검증을 통과한 QA $n개를 프로젝트에 저장했습니다.';
                                }),
                          child: const Text('QA 생성 및 검증'),
                        ),
                      ],
                    ],
                  ),
                ),
                if (busy) const LinearProgressIndicator(),
                if (message.isNotEmpty) SelectableText(message),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('닫기'),
          ),
        ],
      ),
    );
  }
}
