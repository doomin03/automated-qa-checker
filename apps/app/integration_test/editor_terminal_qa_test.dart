import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';
import 'package:xterm2/xterm.dart';
import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/qa_app.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/terminal_workbench_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/xml_block_workbench_view_model.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'edit QA in the visible Windows terminal and execute its saved revision',
    (tester) async {
      const repo = String.fromEnvironment('QA_REPO');
      const useCodex = bool.fromEnvironment('QA_TERMINAL_LIVE_CODEX');
      expect(repo, isNotEmpty);
      final parent = await Directory('$repo/artifacts/editor-terminal')
          .create(recursive: true);
      final out = await parent.createTemp('run-');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      bool regress = false;
      server.listen((request) async {
        request.response.headers.contentType = ContentType.html;
        request.response.write(
          '<input data-testid="username"><button data-testid="submit">OK</button><h1 data-testid="greeting">${regress ? "Changed" : "Ready qa-user"}</h1>',
        );
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));
      late DesktopWorkspaceViewModel desktop;
      late TerminalWorkbenchViewModel terminals;
      late XmlBlockWorkbenchViewModel blocks;
      final boundary = GlobalKey();

      Future<void> until(
        String step,
        bool Function() ready, {
        int seconds = 60,
      }) async {
        final deadline = DateTime.now().add(Duration(seconds: seconds));
        while (!ready() && DateTime.now().isBefore(deadline)) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(
          ready(),
          isTrue,
          reason:
              '$step · ${desktop.error} / ${terminals.error} / ${terminals.selected.state}',
        );
      }

      Future<void> screenshot(String filename) async {
        await tester.pump();
        final picture =
            await (boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        try {
          final png = await picture.toByteData(format: ui.ImageByteFormat.png);
          await File('${out.path}/$filename')
              .writeAsBytes(png!.buffer.asUint8List());
        } finally {
          picture.dispose();
        }
      }

      await tester.pumpWidget(
        AppProviders(
          workspaceFileService: WorkspaceFileService(
            directory: Directory('${out.path}/workspace'),
          ),
          child: Builder(
            builder: (ctx) {
              desktop = ctx.read<DesktopWorkspaceViewModel>();
              terminals = ctx.read<TerminalWorkbenchViewModel>();
              blocks = ctx.read<XmlBlockWorkbenchViewModel>();
              return RepaintBoundary(key: boundary, child: const QaApp());
            },
          ),
        ),
      );
      try {
        await until('workspace', () => desktop.initialized);
        await desktop.createProject('Terminal QA', parent: out.path);
        final blueprint = jsonDecode(
          jsonEncode(desktop.contract!['example']),
        ) as Map<String, dynamic>;
        final url = 'http://127.0.0.1:${server.port}';
        blueprint['target']['launchTargets']['login'] = url;
        blueprint['target']['allowedOrigins'] = [url];
        expect(
          await desktop.createQaFromSource(
            'Order review',
            const JsonEncoder.withIndent('  ').convert(blueprint),
          ),
          isTrue,
        );
        await tester.pumpAndSettle();
        await until(
          'editor',
          () =>
              !blocks.busy &&
              find.byKey(const Key('terminal-add')).evaluate().isNotEmpty,
        );
        blocks.setEnabled(false);
        desktop.work.settings.update(
          desktop.work.settings.value.copyWith(
            reportRoot: '${out.path}/reports',
          ),
        );
        expect(await desktop.save(), isTrue);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('terminal-add')).first);
        await tester.pumpAndSettle();
        final dialog = find.byType(AlertDialog).last;
        await tester.tap(
          find.descendant(
            of: dialog,
            matching: find.byType(DropdownButtonFormField<String>),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('PowerShell').last);
        await tester.pumpAndSettle();
        final writer = find.widgetWithText(
          CheckboxListTile,
          '이 QA의 자동 반영 작성자로 시작',
        );
        await tester.ensureVisible(writer);
        await tester.tap(writer);
        await tester.pump();
        await tester.tap(find.text('준비 확인'));
        await until(
          'profile ready',
          () =>
              tester
                  .widget<FilledButton>(find.byKey(const Key('terminal-start')))
                  .onPressed !=
              null,
        );
        await tester.tap(find.byKey(const Key('terminal-start')));
        await until(
          'native shell',
          () =>
              terminals.selected.service.state == 'running' &&
              find.byType(TerminalView).evaluate().isNotEmpty,
        );
        final writerSession = terminals.selected;
        final view = tester.widget<TerminalView>(
          find.byType(TerminalView).last,
        );
        expect(writerSession.service.pid, greaterThan(0));
        expect(
          tester.getSize(find.byType(TerminalView).last).height,
          greaterThan(30),
        );
        // Enter through the same terminal output callback the keyboard uses. The
        // concatenated response cannot be satisfied by echoing the input command.
        void submit(String line) => view.terminal.onOutput!('$line\r');
        final pane = find.byKey(
          ValueKey('interactive-terminal-${writerSession.id}'),
        );
        final size = MediaQuery.sizeOf(tester.element(pane));
        if (size.width >= 1000 && size.height >= 620) {
          expect(
            find.ancestor(of: pane, matching: find.byType(Dialog)),
            findsNothing,
          );
        }
        await tester.tap(pane);
        await tester.pump();
        view.terminal.onOutput!("Write-Output ('EDITOR_'+'PTY_'+'READY')");
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await until(
          'visible PTY output',
          () => view.terminal.buffer.getText().contains('EDITOR_PTY_READY'),
        );
        await screenshot('terminal.png');
        final reviewerProfile = await terminals.profiles.inspect('cmd');
        expect(reviewerProfile.available, isTrue);
        await terminals.add(reviewerProfile);
        final reviewer = terminals.selected;
        expect(reviewer.session!.path, isNot(writerSession.session!.path));
        expect(reviewer.service.pid, isNot(writerSession.service.pid));
        terminals.toggleSplit();
        await until(
          'two embedded terminals',
          () => find.byType(TerminalView).evaluate().length == 2,
        );
        expect(find.text('세션 도구'), findsNWidgets(2));
        expect(find.text('파일 다시 읽기'), findsNothing);
        reviewer.input('echo %COMSPEC%\r');
        await until(
          'review shell output',
          () => reviewer.terminal.buffer.getText().toLowerCase().contains(
            'system32\\cmd.exe',
          ),
        );
        await screenshot('split.png');
        await reviewer.close();
        terminals.select(writerSession.id);
        expect(writerSession.service.state, 'running');
        final expected =
            jsonDecode(jsonEncode(blueprint)) as Map<String, dynamic>;
        final assertion = (expected['flow']['nodes'] as List).firstWhere(
          (n) => n['id'] == 'home',
        );
        assertion['params']['expected'] = 'Ready qa-user';
        if (useCodex) {
          final codex = await terminals.profiles.inspect('codex');
          expect(codex.available, isTrue);
          final executable = codex.executable.replaceAll("'", "''");
          submit(
            "& '$executable' exec --skip-git-repo-check --sandbox read-only --color never -o reviewed.json 'Read scenario.json. Return the entire scenario as only valid JSON, no markdown. Change only the home assertion expected text from Welcome qa-user to Ready qa-user. Keep every other value unchanged.'",
          );
          final candidate = File(
            '${writerSession.session!.path}/reviewed.json',
          );
          await until(
            'Codex candidate',
            () => candidate.existsSync() && candidate.lengthSync() > 0,
            seconds: 180,
          );
          expect(jsonDecode(await candidate.readAsString()), equals(expected));
          submit(
            "[IO.File]::Copy((Join-Path (Get-Location) 'reviewed.json'), (Join-Path (Get-Location) 'scenario.json'), \$true)",
          );
        } else {
          submit(
            "[IO.File]::WriteAllText('scenario.json', [IO.File]::ReadAllText('scenario.json').Replace('Welcome qa-user','Ready qa-user'))",
          );
        }
        final syncTime = Stopwatch()..start();
        await until(
          'source applied',
          () =>
              desktop.work.source.contains('Ready qa-user') &&
              writerSession.state == 'synced',
        );
        syncTime.stop();
        expect(jsonDecode(desktop.work.source), equals(expected));
        expect(
          desktop.work.flow.nodes.singleWhere((node) => node['id'] == 'home'),
          equals(assertion),
        );
        final returnToEditor = find.text('작업실로');
        if (returnToEditor.evaluate().isNotEmpty) {
          await tester.tap(returnToEditor);
          await tester.pumpAndSettle();
        }
        expect(find.byKey(const Key('blueprint-node-home')), findsOneWidget);
        await screenshot('flow-applied.png');
        await tester.tap(find.widgetWithText(TextButton, '저장').first);
        await until('saved in editor', () => !desktop.busy && !desktop.dirty);
        final project = desktop.workspace;
        final saved = project.repository.sourcePath(
          project.projectId!,
          project.qa!,
        )!;
        expect(jsonDecode(await File(saved).readAsString()), equals(expected));
        await tester.tap(find.byKey(const Key('workspace-validate')));
        await until('validated in editor', () => desktop.work.canUsePlan);
        final run = find.byKey(const Key('workspace-run'));
        await tester.tap(run);
        await until(
          'first run completed',
          () => !desktop.work.run.running && desktop.work.run.result != null,
        );
        final first = desktop.work.run.result!;
        expect(first['outcome'], 'passed');
        final closeResults = find.text('결과 닫기');
        if (closeResults.evaluate().isNotEmpty) {
          await tester.tap(closeResults);
          await tester.pumpAndSettle();
        }
        regress = true;
        await tester.tap(run);
        await until(
          'regression run completed',
          () =>
              !desktop.work.run.running &&
              desktop.work.run.result != null &&
              desktop.work.run.result!['runId'] != first['runId'],
        );
        final second = desktop.work.run.result!;
        expect(second['outcome'], 'failed');
        expect(second['failure']['nodeId'], 'home');
        await terminals.closeAll();
        expect(writerSession.service.cleanupUnknown, isFalse);
        await File('${out.path}/verification.json').writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'visibleTerminal': 'PowerShell',
            'output': 'EDITOR_PTY_READY',
            'liveCodex': useCodex,
            'flowAssertion': assertion,
            'sourceAppliedMs': syncTime.elapsedMilliseconds,
            'savedRevision': File(saved).parent.uri.pathSegments
                .where((p) => p.isNotEmpty)
                .last,
            'passRun': first['runId'],
            'regressionRun': second['runId'],
            'cleanupConfirmed': true,
          }),
        );
        debugPrint('Editor terminal QA evidence: ${out.path}');
      } finally {
        await terminals.closeAll();
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
    timeout: const Timeout(Duration(minutes: 7)),
  );
}
