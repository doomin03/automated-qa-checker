import 'package:flutter/material.dart';

import '../services/jira_cloud_issue.dart';
import '../services/jira_handoff_service.dart';

class JiraCloudDialog extends StatefulWidget {
  const JiraCloudDialog({
    required this.service,
    required this.title,
    required this.body,
    this.previous,
    super.key,
  });
  final JiraHandoffService service;
  final String title, body;
  final JiraHandoffReceipt? previous;
  @override
  State<JiraCloudDialog> createState() => _JiraCloudDialogState();
}

class _JiraCloudDialogState extends State<JiraCloudDialog> {
  late final project = TextEditingController(text: widget.previous?.project);
  late final type = TextEditingController(text: widget.previous?.issueType);
  final email = TextEditingController(), token = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    for (final controller in [project, type, email, token]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    final JiraCloudIssue issue;
    try {
      issue = JiraCloudIssue(
        address: widget.service.personalSite?.origin ?? '',
        projectKey: project.text,
        issueTypeId: type.text,
        email: email.text,
        token: token.text,
        summary: widget.title,
        description: widget.body,
      );
    } on FormatException catch (e) {
      setState(() => error = e.message);
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    token.clear();
    String result;
    try {
      final receipt = await widget.service.createIssue(issue);
      result = 'Jira 이슈 ${receipt.key}을 생성했습니다.';
    } on FormatException catch (e) {
      result = e.message;
    } catch (_) {
      result = 'Jira 연결 기록을 확인한 뒤 해당 사이트에서 실행 ID와 제목을 검색하세요.';
    }
    if (mounted) Navigator.of(context).pop(result);
  }

  Widget field(
    String label,
    TextEditingController controller, {
    String? hint,
    bool secret = false,
  }) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: TextField(
      enabled: !busy,
      controller: controller,
      obscureText: secret,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      autofillHints: null,
      decoration: InputDecoration(labelText: label, hintText: hint),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('개인 Jira Cloud에 이슈 등록'),
      scrollable: true,
      content: SizedBox(
        width: 500,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('자신의 Jira 사이트·프로젝트를 확인하세요. 아래 제목과 본문만 전송합니다.'),
            const SizedBox(height: 8),
            SelectableText(
              widget.title,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            SelectableText(widget.body),
            const SizedBox(height: 12),
            SelectableText('등록 사이트  ${widget.service.personalSite?.origin}'),
            field('프로젝트 키', project, hint: 'QA'),
            field('이슈 유형 ID', type, hint: '10004'),
            field('Atlassian 계정 이메일', email),
            field('개인 API 토큰 (범위 없음)', token, secret: true),
            const SizedBox(height: 8),
            const Text(
              '계정 정보는 이번 요청에만 사용합니다. 조직에서 개인 API 토큰을 제한하면 공유 폼을 이용하세요.',
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: busy ? null : submit,
          child: Text(busy ? '등록 확인 중…' : 'Jira에 이슈 생성'),
        ),
      ],
    ),
  );
}
