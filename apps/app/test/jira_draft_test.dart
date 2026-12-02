import 'dart:io';

import 'package:automated_qa_desktop/features/run_review/services/jira_handoff_service.dart';
import 'package:automated_qa_desktop/features/run_review/views/jira_handoff_panel.dart';
import 'package:automated_qa_desktop/features/run_review/views/jira_draft_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('form handoff keeps pending and manually recorded keys scoped to this run', () async {
    final dir = await Directory.systemTemp.createTemp('qa-jira-form-');
    addTearDown(() => dir.delete(recursive: true));
    final opened = <String>[];
    JiraHandoffService service({String project = 'p', int attempt = 1}) =>
        JiraHandoffService(
          dir.path,
          project,
          'q',
          'run',
          attempt,
          launchBrowser: (url) async => opened.add(url),
        );
    const form =
        'https://team.atlassian.net/jira/forms/create/123?atlOrigin=form-share';
    final handoff = service();
    for (final bad in [
      'file:///jira/forms/create',
      'https://team.atlassian.net.example.org/jira/forms/create',
      'https://wrong@team.atlassian.net/jira/forms/1',
      'https://team.atlassian.net:8900/jira/forms/1',
      'https://team.atlassian.net/secure/admin',
    ]) {
      expect(() => JiraHandoffService.formUri(bad), throwsFormatException);
    }
    expect(await handoff.read(), isNull);
    expect((await handoff.openForm(form, resume: false)).key, isNull);
    expect(opened, [form]);
    await expectLater(
      service().openForm(form, resume: false),
      throwsFormatException,
    );
    await expectLater(
      service().openForm(form.replaceFirst('team.', 'other.'), resume: true),
      throwsFormatException,
    );
    expect(await service(project: 'other').read(), isNull);
    expect(await service(attempt: 2).read(), isNull);
    await handoff.confirmKey('qa-124');
    expect((await service().read())?.key, 'QA-124');
    await expectLater(
      service().openForm(form, resume: true),
      throwsFormatException,
    );
    await expectLater(service().confirmKey('QA-126'), throwsFormatException);
    await handoff.confirmKey('QA-125', previousKey: 'QA-124');
    await service().openIssue();
    expect(opened, [form, 'https://team.atlassian.net/browse/QA-125']);
    final file = (await Directory('${dir.path}/jira-handoffs').list().toList())
        .whereType<File>()
        .singleWhere((f) => f.path.endsWith('.json'));
    expect(await file.readAsString(), isNot(contains('atlOrigin')));
    await file.writeAsString('{');
    await expectLater(
      service().openForm(form, resume: false),
      throwsFormatException,
    );
    expect(opened, hasLength(2));
  });

  testWidgets('reviewer explicitly opens a form and records its issue key', (
    tester,
  ) async {
    final service = _FormFixture();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [JiraHandoffPanel(service: service)]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(service.opened, isEmpty);
    await tester.tap(find.text('Jira 폼에서 등록'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'https://team.atlassian.net/jira/forms/1',
    );
    await tester.tap(find.text('등록 폼 열기'));
    await tester.pumpAndSettle();
    expect(service.opened, ['https://team.atlassian.net/jira/forms/1']);
    expect(find.text('브라우저 제출 결과 확인 필요'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'QA-123');
    await tester.tap(find.text('실행에 키 기록'));
    await tester.pumpAndSettle();
    expect(find.text('QA-123'), findsOneWidget);
    expect(find.text('등록 폼 열기'), findsNothing);
    await tester.tap(find.text('기록한 이슈 열기'));
    await tester.pumpAndSettle();
    expect(service.opened.last, 'https://team.atlassian.net/browse/QA-123');
  });
  testWidgets('copies only the reviewed text from the failed attempt', (
    tester,
  ) async {
    final writes = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        writes.add(call.arguments['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const JiraDraftDialog(
                  result: {
                    'outcome': 'failed',
                    'runId': 'r1',
                    'attempt': 2,
                    'executed': {'blueprintSnapshotHash': 'sha256:demo'},
                    'failure': {'nodeId': 'cart', 'message': 'private log'},
                  },
                  events: [
                    {
                      'type': 'step.started',
                      'runId': 'r1',
                      'attempt': 1,
                      'nodeId': 'earlier',
                    },
                    {
                      'type': 'step.started',
                      'runId': 'r2',
                      'attempt': 2,
                      'nodeId': 'other',
                    },
                    {
                      'type': 'step.started',
                      'runId': 'r1',
                      'attempt': 2,
                      'nodeId': 'home',
                    },
                    {
                      'type': 'step.started',
                      'runId': 'r1',
                      'attempt': 2,
                      'nodeId': 'cart',
                    },
                  ],
                  checks: [
                    {
                      'nodeId': 'cart',
                      'kind': 'layout',
                      'verdict': 'failed',
                      'expected': 5,
                      'actual': 8,
                    },
                    {
                      'nodeId': 'cart',
                      'kind': 'ux',
                      'verdict': 'failed',
                      'actual': 'private value',
                    },
                  ],
                ),
              ),
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    final body = tester.widget<TextField>(fields.last).controller!.text;
    expect(body, contains('home → cart'));
    expect(body, contains('기대값 5 · 실제값 8'));
    expect(body, contains('sha256:demo'));
    for (final excluded in [
      'earlier',
      'other',
      'private log',
      'private value',
    ]) {
      expect(body, isNot(contains(excluded)));
    }
    expect(writes, isEmpty);
    await tester.enterText(fields.first, '장바구니 여백');
    await tester.enterText(fields.last, '검토한 재현 절차');
    await tester.tap(find.text('제목·본문 복사'));
    await tester.pumpAndSettle();
    expect(writes, ['장바구니 여백\n\n검토한 재현 절차']);
  });
}

class _FormFixture extends Fake implements JiraHandoffService {
  final opened = <String>[];
  JiraHandoffReceipt? receipt;
  @override
  Future<JiraHandoffReceipt?> read() async => receipt;
  @override
  Future<JiraHandoffReceipt> openForm(
    String address, {
    required bool resume,
  }) async {
    opened.add(address);
    return receipt = JiraHandoffReceipt(
      Uri.parse('https://team.atlassian.net'),
      null,
    );
  }

  @override
  Future<JiraHandoffReceipt> confirmKey(
    String text, {
    String? previousKey,
  }) async => receipt = JiraHandoffReceipt(receipt!.site, text);
  @override
  Future<void> openIssue() async => opened.add(receipt!.issueUrl!);
}
