import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/features/run_review/services/jira_cloud_issue.dart';
import 'package:automated_qa_desktop/features/run_review/services/jira_handoff_service.dart';
import 'package:automated_qa_desktop/features/run_review/views/jira_handoff_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

JiraCloudIssue issue({
  String site = 'https://team.atlassian.net',
  String project = 'QA',
  String type = '10004',
}) => JiraCloudIssue(
  address: site,
  projectKey: project,
  issueTypeId: type,
  email: 'sample@example.test',
  token: 'fixture-token',
  summary: '검토된 제목',
  description: '첫 줄\n\n둘째 줄',
);

void main() {
  test(
    'tenant, project and issue type are validated before credentials are sent',
    () {
      for (final address in [
        'http://team.atlassian.net',
        'https://team.atlassian.net.attacker.test',
        'https://a@team.atlassian.net',
        'https://team.atlassian.net:8080',
        'https://team.atlassian.net/issue',
        'https://team.atlassian.net?x',
        'https://team.atlassian.net#x',
      ]) {
        expect(() => issue(site: address), throwsFormatException);
      }
      expect(() => issue(project: 'BAD/PROJECT'), throwsFormatException);
      expect(() => issue(type: 'Bug'), throwsFormatException);
    },
  );

  test('personal API requires opt-in and pins the destination before writing pending', () async {
    final dir = await Directory.systemTemp.createTemp('qa-jira-site-');
    addTearDown(() => dir.delete(recursive: true));
    for (final config in [
      '',
      'http://wrong.test',
      'https://other.atlassian.net',
    ]) {
      final service = JiraHandoffService(
        dir.path,
        'p',
        'q',
        'r',
        1,
        personalSiteAddress: config,
        sendIssue: (_) async => fail('unexpected POST'),
      );
      await expectLater(service.createIssue(issue()), throwsFormatException);
      expect(await service.read(), isNull);
    }
  });

  test('real HTTP adapter posts reviewed ADF fields once and persists only a bounded receipt', () async {
    final dir = await Directory.systemTemp.createTemp('qa-jira-api-');
    addTearDown(() => dir.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final capture =
        Completer<({String method, String? authorization, Object? json})>();
    server.listen((r) async {
      capture.complete((
        method: r.method,
        authorization: r.headers.value(HttpHeaders.authorizationHeader),
        json: jsonDecode(await utf8.decoder.bind(r).join()),
      ));
      r.response.statusCode = 201;
      r.response.write(
        jsonEncode({'key': 'QA-18', 'self': 'https://wrong.example/not-used'}),
      );
      await r.response.close();
    });
    final real = _SocketOverrides().createHttpClient(null);
    final redirect = _LocalHttpClient(
      real,
      Uri.http('127.0.0.1:${server.port}', '/rest/api/3/issue'),
    );
    final service = JiraHandoffService(
      dir.path,
      'p',
      'qa',
      'r',
      1,
      personalSiteAddress: issue().site.origin,
    );
    final receipt = await HttpOverrides.runZoned(
      () => service.createIssue(issue()),
      createHttpClient: (_) => redirect,
    );
    final wire = await capture.future;
    expect(redirect.destination, issue().endpoint);
    expect(wire.method, 'POST');
    expect(
      wire.authorization,
      'Basic ${base64Encode(utf8.encode('sample@example.test:fixture-token'))}',
    );
    expect(wire.json, issue().payload);
    expect((wire.json as Map)['fields']['description']['content'], [
      {
        'type': 'paragraph',
        'content': [
          {'type': 'text', 'text': '첫 줄'},
        ],
      },
      {'type': 'paragraph'},
      {
        'type': 'paragraph',
        'content': [
          {'type': 'text', 'text': '둘째 줄'},
        ],
      },
    ]);
    expect(receipt.issueUrl, 'https://team.atlassian.net/browse/QA-18');
    final file = (await Directory('${dir.path}/jira-handoffs').list().toList())
        .whereType<File>()
        .singleWhere((f) => f.path.endsWith('.json'));
    expect(jsonDecode(await file.readAsString()), {
      'site': 'https://team.atlassian.net',
      'project': 'QA',
      'issueType': '10004',
      'method': 'restCreated',
      'key': 'QA-18',
    });
    await expectLater(service.createIssue(issue()), throwsFormatException);
  });

  test('explicit refusal permits deliberate retry, uncertain responses lock REST and browser', () async {
    final dir = await Directory.systemTemp.createTemp('qa-jira-pending-');
    addTearDown(() => dir.delete(recursive: true));
    var calls = 0;
    final started = Completer<void>(), release = Completer<void>();
    JiraHandoffService service() => JiraHandoffService(
      dir.path,
      'p',
      'q',
      'r',
      1,
      personalSiteAddress: issue().site.origin,
      sendIssue: (i) async {
        if (++calls == 1) return (status: 401, key: null);
        started.complete();
        await release.future;
        throw const SocketException('sample network error');
      },
    );
    await expectLater(service().createIssue(issue()), throwsFormatException);
    expect((await service().read())!.rejectedRest, true);
    final attempt = service().createIssue(issue());
    await started.future;
    await expectLater(service().createIssue(issue()), throwsFormatException);
    release.complete();
    await expectLater(attempt, throwsFormatException);
    expect((await service().read())!.awaitingRest, true);
    await expectLater(
      service().openForm('https://team.atlassian.net/forms/2', resume: true),
      throwsFormatException,
    );
    await expectLater(service().confirmKey('OTHER-1'), throwsFormatException);
    expect((await service().confirmKey('QA-9')).key, 'QA-9');
    await expectLater(service().createIssue(issue()), throwsFormatException);
    expect(calls, 2);
  });

  test(
    'unexpected reply never confirms an issue or unlocks a second registration',
    () async {
      final dir = await Directory.systemTemp.createTemp('qa-jira-response-');
      addTearDown(() => dir.delete(recursive: true));
      for (final reply in <JiraCloudReply>[
        (status: 302, key: null),
        (status: 502, key: null),
        (status: 201, key: 'OTHER-9'),
        (status: 201, key: null),
      ]) {
        var count = 0;
        final service = JiraHandoffService(
          dir.path,
          'p',
          'q',
          '${reply.status}-${reply.key}',
          1,
          personalSiteAddress: issue().site.origin,
          sendIssue: (_) async {
            count++;
            return reply;
          },
        );
        await expectLater(service.createIssue(issue()), throwsFormatException);
        await expectLater(service.createIssue(issue()), throwsFormatException);
        expect(count, 1);
      }
    },
  );

  testWidgets(
    'personal API requires explicit submission of the reviewed text',
    (tester) async {
      final service = _DialogFixture();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                JiraHandoffPanel(
                  service: service,
                  title: '검토본',
                  body: '검토한 본문',
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('개인 Jira API로 등록'));
      await tester.pumpAndSettle();
      expect(service.submissions, 0);
      final fields = find.byType(TextField);
      for (final entry in [
        'QA',
        '10004',
        'user@example.test',
        'fake-token',
      ].indexed) {
        await tester.enterText(fields.at(entry.$1), entry.$2);
      }
      expect(tester.widget<TextField>(fields.last).obscureText, isTrue);
      expect(service.submissions, 0);
      await tester.tap(find.text('Jira에 이슈 생성'));
      await tester.pumpAndSettle();
      expect(service.submissions, 1);
      expect(find.text('QA-18'), findsOneWidget);
      expect(find.text('개인 Jira API로 등록'), findsNothing);
    },
  );
}

class _DialogFixture extends Fake implements JiraHandoffService {
  @override
  Uri get personalSite => issue().site;
  int submissions = 0;
  JiraHandoffReceipt? receipt;
  @override
  Future<JiraHandoffReceipt?> read() async => receipt;
  @override
  Future<JiraHandoffReceipt> createIssue(JiraCloudIssue issue) async {
    submissions++;
    expect(issue.summary, '검토본');
    expect(issue.description, '검토한 본문');
    return receipt = JiraHandoffReceipt(
      issue.site,
      'QA-18',
      method: 'restCreated',
      project: issue.project,
      issueType: issue.issueType,
    );
  }
}

class _SocketOverrides extends HttpOverrides {}

class _LocalHttpClient extends Fake implements HttpClient {
  _LocalHttpClient(this.client, this.local);
  final HttpClient client;
  final Uri local;
  Uri? destination;
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> postUrl(Uri url) {
    destination = url;
    return client.postUrl(local);
  }

  @override
  void close({bool force = false}) => client.close(force: force);
}
