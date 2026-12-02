import 'package:flutter/material.dart';

import '../services/jira_handoff_service.dart';
import 'jira_cloud_dialog.dart';

class JiraHandoffPanel extends StatefulWidget {
  const JiraHandoffPanel({
    required this.service,
    this.title,
    this.body,
    super.key,
  });
  final JiraHandoffService service;
  final String? title, body;

  @override
  State<JiraHandoffPanel> createState() => _JiraHandoffPanelState();
}

class _JiraHandoffPanelState extends State<JiraHandoffPanel> {
  final form = TextEditingController(), issue = TextEditingController();
  JiraHandoffReceipt? receipt;
  bool busy = true, editingKey = false;
  String? error;
  String? notice;

  @override
  void initState() {
    super.initState();
    _act(() async {
      receipt = await widget.service.read();
    });
  }

  @override
  void dispose() {
    form.dispose();
    issue.dispose();
    super.dispose();
  }

  Future<void> _act(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      await action();
    } catch (e) {
      error = e is FormatException
          ? e.message
          : 'Jira 인계 기록 또는 기본 브라우저를 확인하세요.';
      try {
        receipt = await widget.service.read();
      } catch (_) {}
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final key = receipt?.key;
    final pendingRest = receipt?.awaitingRest == true;
    final rejected = receipt?.rejectedRest == true;
    final apiRecord = receipt != null && receipt!.method != 'form';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.title != null &&
            widget.body != null &&
            widget.service.personalSite != null &&
            (receipt == null || rejected))
          OutlinedButton.icon(
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const Text('개인 Jira API로 등록'),
            onPressed:
                busy ||
                    widget.title!.trim().isEmpty ||
                    widget.body!.trim().isEmpty
                ? null
                : () => _act(() async {
                    final message = await showDialog<String>(
                      context: context,
                      barrierDismissible: false,
                      builder: (context) => JiraCloudDialog(
                        service: widget.service,
                        title: widget.title!,
                        body: widget.body!,
                        previous: receipt,
                      ),
                    );
                    receipt = await widget.service.read();
                    notice = message;
                  }),
          ),
        ExpansionTile(
          title: Text(apiRecord ? 'Jira 등록 기록' : 'Jira 폼에서 등록'),
          subtitle: Text(
            key ??
                (pendingRest
                    ? 'API 수신 여부 확인 필요'
                    : rejected
                    ? 'Jira 요청 거절'
                    : receipt == null
                    ? '프로젝트의 공유 폼 열기'
                    : '브라우저 제출 결과 확인 필요'),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (pendingRest)
              const Text(
                'Jira에서 실행 ID 또는 제목을 검색하고, 생성된 이슈의 키를 기록하세요. 이 실행은 다시 전송할 수 없습니다.',
              ),
            if (key == null && !pendingRest) ...[
              Text(
                receipt == null
                    ? '팀이 공유한 폼에서 제목·본문을 붙여넣고 제출하세요.'
                    : rejected
                    ? '${receipt!.site.host} 사이트의 팀 폼으로 등록할 수 있습니다.'
                    : '이전에 ${receipt!.site.host} 폼 열기를 요청했습니다. 중복 제출 전 Jira에서 실행 ID를 확인하세요.',
              ),
              TextField(
                controller: form,
                enabled: !busy,
                decoration: const InputDecoration(
                  labelText: 'Jira Cloud 공유 폼 URL',
                ),
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () => _act(() async {
                        receipt = await widget.service.openForm(
                          form.text,
                          resume: receipt != null,
                        );
                        notice =
                            '기본 브라우저 열기를 요청했습니다. Jira에서 제출한 뒤 이슈 키를 기록하세요.';
                      }),
                child: Text(receipt == null ? '등록 폼 열기' : '같은 사이트의 등록 폼 다시 열기'),
              ),
            ],
            if (key != null && !editingKey) ...[
              SelectableText(
                '${receipt!.method == 'restCreated' ? 'Jira가 생성한 이슈' : '담당자가 기록한 이슈'}  ${receipt!.issueUrl}',
              ),
              Wrap(
                children: [
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => _act(widget.service.openIssue),
                    child: const Text('기록한 이슈 열기'),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            editingKey = true;
                            issue.text = key;
                          }),
                    child: const Text('기록한 키 수정'),
                  ),
                ],
              ),
            ],
            if (receipt != null && (key == null || editingKey)) ...[
              TextField(
                controller: issue,
                enabled: !busy,
                decoration: const InputDecoration(
                  labelText: 'Jira에서 확인한 이슈 키',
                  hintText: 'QA-123',
                ),
              ),
              Wrap(
                children: [
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => _act(() async {
                            receipt = await widget.service.confirmKey(
                              issue.text,
                              previousKey: key,
                            );
                            editingKey = false;
                            notice = '이 실행에 Jira 키를 기록했습니다.';
                          }),
                    child: const Text('실행에 키 기록'),
                  ),
                  if (editingKey)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() => editingKey = false),
                      child: const Text('키 수정 취소'),
                    ),
                ],
              ),
            ],
          ],
        ),
        if (notice != null) Text(notice!),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}
