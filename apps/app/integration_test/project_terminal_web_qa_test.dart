import 'package:xterm2/xterm.dart';

import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/qa_app.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/view_models/project_agent_sessions.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/engine_cli_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';

const inventoryPage = '''<!doctype html><meta charset="utf-8"><title>Inventory reservations</title>
<form><label>Item code <input data-testid="item-code" required></label>
<button data-testid="reserve">Reserve</button></form><output data-testid="reservation"></output>
<script>document.querySelector('form').onsubmit=async(e)=>{
e.preventDefault();
const r=await fetch('/reserve',{method:'POST',body:document.querySelector('input').value});
document.querySelector('output').textContent=await r.text();
};</script>''';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'an independent web project imports agent-authored JSON and XML and observes Chromium PASS and FAIL',
    (tester) async {
      const repo = String.fromEnvironment('QA_REPO');
      expect(repo, isNotEmpty);
      final parent = await Directory('$repo/artifacts/project-terminal-web')
          .create(recursive: true);
      final run = await parent.createTemp('run-');
      final web = await Directory('${run.path}/inventory').create();
      final html = await File('${web.path}/index.html')
          .writeAsString(inventoryPage);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final origin = 'http://127.0.0.1:${server.port}';
      final visits = <Map<String, String>>[];
      server.listen((r) async {
        if (r.method == 'GET' && r.uri.path == '/') {
          r.response.headers.contentType = ContentType.html;
          r.response.write(await html.readAsString());
        } else if (r.method == 'POST' && r.uri.path == '/reserve') {
          final sku = await utf8.decoder.bind(r).join();
          visits.add({
            'item': sku,
            'userAgent': r.headers.value(HttpHeaders.userAgentHeader) ?? '',
          });
          r.response.write('Reserved $sku');
        } else {
          r.response.statusCode = HttpStatus.notFound;
        }
        await r.response.close();
      });
      addTearDown(() => server.close(force: true));
      final workspace = WorkspaceFileService(
        directory: Directory('${run.path}/workspace'),
      );
      await workspace.write(
        Workspace(settings: {'reportRoot': '${run.path}/reports'}),
      );
      final checks = <String, dynamic>{
        'fixture': html.path,
        'origin': origin,
        'visits': visits,
        'cases': [],
      };
      late DesktopWorkspaceViewModel desktop;
      late ProjectAgentSessions sessions;
      final timer = Stopwatch()..start();
      Future<void> until(
        String stage,
        bool Function() ready, {
        int seconds = 40,
      }) async {
        final end = DateTime.now().add(Duration(seconds: seconds));
        while (!ready() && DateTime.now().isBefore(end)) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final notes = tester
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data ?? '')
            .where(
              (s) => s.contains('차단') || s.contains('오류') || s.contains('실패'),
            );
        expect(
          ready(),
          true,
          reason:
              '$stage · ${desktop.error} / ${desktop.work.run.error} / ${notes.join(" ")}',
        );
        debugPrint('WEB_PROJECT $stage ${timer.elapsedMilliseconds}ms');
      }

      Future<void> tap(Finder f) async {
        await until(
          'UI ${f.describeMatch(Plurality.one)}',
          () => f.evaluate().isNotEmpty,
        );
        await tester.ensureVisible(f.first);
        await tester.tap(f.first);
        await tester.pump(const Duration(milliseconds: 220));
      }

      final cli = LocalEngineCliService();
      try {
        await tester.pumpWidget(
          AppProviders(
            workspaceFileService: workspace,
            child: Builder(
              builder: (ctx) {
                desktop = ctx.read<DesktopWorkspaceViewModel>();
                sessions = ctx.read<ProjectAgentSessions>();
                return const QaApp();
              },
            ),
          ),
        );
        await until(
          'pinned engine ready',
          () => desktop.initialized && desktop.contract != null,
        );
        final pin = jsonDecode(
          await rootBundle.loadString('assets/desktop-installation.json'),
        );
        checks['engine'] = {
          'version': pin['engineVersion'],
          'packageSha256': pin['sha256'],
        };
        await tap(find.text('새 프로젝트'));
        await tester.enterText(
          find.byKey(const Key('workspace-dialog-input')),
          'Inventory reservation web',
        );
        await tester.enterText(
          find.byKey(const Key('project-parent-path')),
          web.path,
        );
        await tap(find.widgetWithText(ChoiceChip, 'Codex'));
        await tap(find.widgetWithText(FilledButton, '확인'));
        final pty = find.byKey(const Key('project-agent-pty'));
        await until(
          'real project terminal running',
          () =>
              pty.evaluate().isNotEmpty && desktop.workspace.projectId != null,
        );
        final ws = desktop.workspace, id = desktop.workspace.projectId!;
        final projectRoot = ws.repository.projectPath(id)!;
        final agent = sessions.forProject(id, projectRoot);
        checks['projectId'] = id;
        checks['projectRoot'] = projectRoot;
        checks['actor'] = {
          'provider': agent.providerId,
          'pid': agent.service.pid,
          'directory': agent.directory,
        };
        await until(
          'running terminal accepts input',
          () =>
              agent.running &&
              RegExp(
                r'^\s*›(?!\s*\d+[.)]\s)',
                multiLine: true,
              ).hasMatch(agent.terminal.buffer.getText()),
        );
        expect(agent.running, true);
        expect(agent.providerId, 'codex');
        expect(agent.directory, projectRoot);
        final example = desktop.contract!['example'];
        final template = await cli.exportXml(
          desktop.work.settings.execution,
          jsonEncode(example),
        );
        await File('$projectRoot/docs/contract-example.xml')
            .writeAsString(template);
        final prompt =
            '재고 예약 웹 QA 두 파일을 작성해 주세요. runtime/engine-contract-*.json의 example, docs/contract-example.xml은 동일한 절차의 JSON/XML 예시입니다. '
            '예시에서 아래 값만 변경하고 나머지 키·노드·엣지는 원본 그대로 유지하세요. target.launchTargets.login과 target.allowedOrigins의 원소는 $origin 입니다. '
            'flow.variables.username.value는 SKU-17입니다. selectors에서 username, submit, greeting의 web.value를 각각 item-code, reserve, reservation으로 바꿉니다. '
            'home 노드 params.expected는 Reserved SKU-17로 하고 drafts/inventory-pass.json으로 저장하세요. '
            '같은 변경을 XML 샘플에도 적용하고 home 기대 문구만 Sold out SKU-17로 바꾸어 drafts/inventory-fail.xml에 저장해 주세요. '
            'UTF-8 BOM 없이 파일 두 개만 작성하고 웹이나 엔진 실행은 체커에 맡겨 주세요.';
        final json = File('$projectRoot/drafts/inventory-pass.json'),
            xml = File('$projectRoot/drafts/inventory-fail.xml');
        expect(await json.exists(), false);
        expect(await xml.exists(), false);
        await tap(pty);
        tester.widget<TerminalView>(pty).terminal.paste(prompt);
        await until(
          'native input painted',
          () => agent.terminal.buffer.getText().contains('inventory-pass.json'),
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await until(
          'agent authored both draft formats',
          () =>
              json.existsSync() &&
              json.lengthSync() > 0 &&
              xml.existsSync() &&
              xml.lengthSync() > 0,
          seconds: 210,
        );
        final desired = jsonDecode(jsonEncode(example));
        desired['target']['launchTargets']['login'] = origin;
        desired['target']['allowedOrigins'] = [origin];
        desired['flow']['variables']['username']['value'] = 'SKU-17';
        for (final (key, value) in [
          ('username', 'item-code'),
          ('submit', 'reserve'),
          ('greeting', 'reservation'),
        ]) {
          desired['selectors']['selectors'][key]['web']['value'] = value;
        }
        final assertion = (desired['flow']['nodes'] as List).singleWhere(
          (v) => v['id'] == 'home',
        );
        assertion['params']['expected'] = 'Reserved SKU-17';
        expect(jsonDecode(await json.readAsString()), desired);
        assertion['params']['expected'] = 'Sold out SKU-17';
        final failPrepared = await cli.prepare(
          desktop.work.settings.execution,
          await xml.readAsString(),
        );
        final expectedFail = await cli.prepare(
          desktop.work.settings.execution,
          jsonEncode(desired),
        );
        expect(failPrepared.plan['blueprint'], expectedFail.plan['blueprint']);
        for (final (source, outcome) in [(json, 'passed'), (xml, 'failed')]) {
          final fileName = source.uri.pathSegments.last;
          final import = find.widgetWithText(TextButton, '작성한 QA 가져오기');
          await until(
            'project terminal import enabled',
            () =>
                import.evaluate().isNotEmpty &&
                tester.widget<TextButton>(import).onPressed != null,
          );
          await tap(import);
          await tap(find.text(fileName));
          final contents = await source.readAsString();
          await until('imported $fileName', () => ws.qa?.source == contents);
          final qaId = ws.qaId!;
          final runButton = find.byKey(const Key('project-agent-run-qa'));
          await until(
            'project terminal run enabled',
            () => tester.widget<FilledButton>(runButton).onPressed != null,
          );
          await tap(runButton);
          await until(
            'recorded $fileName',
            () => ws.qa?.lastRun != null && !desktop.busy,
            seconds: 120,
          );
          final last = ws.qa!.lastRun!, owner = desktop.resultOwner;
          final resultFile = File('${last.reportDirectory}/result.json');
          final result = jsonDecode(await resultFile.readAsString());
          expect(result['runId'], last.runId);
          expect(result['outcome'], outcome);
          expect(last.outcome, outcome);
          expect(owner, contains(qaId));
          if (outcome == 'failed') expect(result['failure']['nodeId'], 'home');
          (checks['cases'] as List).add({
            'format': fileName.split('.').last,
            'file': source.path,
            'sha256': sha256.convert(utf8.encode(contents)).toString(),
            'projectId': id,
            'qaId': qaId,
            'owner': owner,
            'runId': last.runId,
            'outcome': last.outcome,
            'report': resultFile.path,
            'snapshot': last.snapshotHash,
            if (outcome == 'failed') 'failure': result['failure'],
          });
        }
        expect(ws.project!.documents.length, 2);
        expect(
          ws.project!.documents.map((q) => q.lastRun!.runId).toSet().length,
          2,
        );
        expect(visits.map((v) => v['item']), ['SKU-17', 'SKU-17']);
        expect(visits.every((v) => v['userAgent']!.contains('Chrome/')), true);
        checks['complete'] = true;
      } finally {
        cli.dispose();
        await sessions.closeAll();
        checks['terminalClosed'] = !sessions.active;
        await File('${run.path}/verification.json')
            .writeAsString(const JsonEncoder.withIndent('  ').convert(checks));
        debugPrint('WEB_PROJECT evidence ${run.path}');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
    skip:
        !Platform.isWindows ||
        !const bool.fromEnvironment('QA_TERMINAL_LIVE_CODEX'),
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
