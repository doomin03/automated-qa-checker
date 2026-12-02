import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/jira_handoff_service.dart';
import 'jira_handoff_panel.dart';

class JiraDraftDialog extends StatefulWidget {
  const JiraDraftDialog({
    required this.result,
    required this.events,
    required this.checks,
    this.handoff,
    super.key,
  });

  final Map<String, dynamic> result;
  final List<Map<String, dynamic>> events, checks;
  final JiraHandoffService? handoff;

  @override
  State<JiraDraftDialog> createState() => _JiraDraftDialogState();
}

class _JiraDraftDialogState extends State<JiraDraftDialog> {
  late final TextEditingController title, body;
  String? error;
  bool copying = false;

  @override
  void initState() {
    super.initState();
    final result = widget.result;
    final failure = result['failure'];
    final node = failure is Map ? failure['nodeId'] : null;
    final runId = result['runId'];
    final attempt = result['attempt'];
    final executed = result['executed'];
    final hash = executed is Map ? executed['blueprintSnapshotHash'] : null;
    final steps = [
      for (final e in widget.events)
        if (e['runId'] == runId &&
            e['attempt'] == attempt &&
            e['type'] == 'step.started' &&
            e['nodeId'] is String)
          e['nodeId'] as String,
    ];
    final lines = [
      '실행 ID  $runId',
      if (attempt != null) '시도  $attempt',
      if (hash is String) '시나리오 버전  $hash',
      if (node != null) '실패 단계  $node',
      if (steps.isNotEmpty) '방문 단계  ${steps.join(' → ')}',
      for (final check in widget.checks)
        if (check['nodeId'] == node && check['verdict'] == 'failed')
          [
            '실패 검사  ${check['kind']}',
            if (check['expected'] is num) '기대값 ${check['expected']}',
            if (check['actual'] is num) '실제값 ${check['actual']}',
            if (check['tolerance'] is num) '허용 오차 ${check['tolerance']}',
          ].join(' · '),
    ];
    title = TextEditingController(
      text: node == null ? 'QA 실행 실패' : 'QA 실행 실패 · $node',
    );
    body = TextEditingController(text: lines.join('\n'));
  }

  @override
  void dispose() {
    title.dispose();
    body.dispose();
    super.dispose();
  }

  Future<void> copy({String? field}) async {
    if (copying || title.text.trim().isEmpty || body.text.trim().isEmpty) {
      return;
    }
    setState(() {
      copying = true;
      error = null;
    });
    try {
      await Clipboard.setData(
        ClipboardData(
          text: field ?? '${title.text.trim()}\n\n${body.text.trim()}',
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Jira 초안을 복사했습니다.')));
      if (field == null) Navigator.of(context).pop();
    } on PlatformException {
      if (mounted) {
        setState(() {
          error = '클립보드에 쓸 수 없습니다. 내용을 선택해 복사하세요.';
        });
      }
    } finally {
      if (mounted) setState(() => copying = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Jira 이슈 초안'),
    scrollable: true,
    content: SizedBox(
      width: 520,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('재현 조건과 기대 동작을 보완한 뒤 Jira 등록에 사용할 문구를 확인하세요.'),
          const SizedBox(height: 12),
          TextField(
            controller: title,
            decoration: const InputDecoration(labelText: '제목'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: body,
            minLines: 4,
            maxLines: 10,
            decoration: const InputDecoration(
              labelText: '본문',
              alignLabelWithHint: true,
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (widget.handoff != null) ...[
            Wrap(
              children: [
                TextButton(
                  onPressed: copying
                      ? null
                      : () => copy(field: title.text.trim()),
                  child: const Text('제목 복사'),
                ),
                TextButton(
                  onPressed: copying
                      ? null
                      : () => copy(field: body.text.trim()),
                  child: const Text('본문 복사'),
                ),
              ],
            ),
            JiraHandoffPanel(
              service: widget.handoff!,
              title: title.text,
              body: body.text,
            ),
          ],
          if (error != null) Text(error!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('닫기'),
      ),
      FilledButton(
        onPressed:
            copying || title.text.trim().isEmpty || body.text.trim().isEmpty
            ? null
            : copy,
        child: const Text('제목·본문 복사'),
      ),
    ],
  );
}
