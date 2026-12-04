import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/qa_app.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/view_models/project_agent_sessions.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/view_models/project_agent_terminal_model.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';
import 'package:xterm2/xterm.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // This exercises a real signed-in Codex and the installed engine.
  testWidgets(
    'a project agent authors a QA that Checker imports',
    (tester) async {
      const repo = String.fromEnvironment('QA_REPO');
      expect(repo, isNotEmpty);
      final parent = await Directory('$repo/artifacts/project-agent-terminal')
          .create(recursive: true);
      final run = await parent.createTemp('run-');
      final target = await Directory('${run.path}/target').create();
      final storage = WorkspaceFileService(
        directory: Directory('${run.path}/workspace'),
      );
      const project = 'Project agent QA';
      const title = 'agent-example';
      const filename = '$title.json';
      const prompt =
          '지금 이 QA 프로젝트의 runtime/engine-contract-*.json에서 example 속성의 값 전체를 그대로 읽어서 drafts/agent-example.json에 UTF-8 BOM 없는 JSON 파일로 저장해 주세요. 다른 파일이나 계정은 건드리지 말아 주세요.';
      final checks = <String, dynamic>{};
      final clock = Stopwatch()..start();
      late DesktopWorkspaceViewModel desktop;
      late ProjectAgentSessions sessions;
      ProjectAgentTerminalModel? session;

      Future<void> until(
        String step,
        bool Function() ready, {
        int seconds = 30,
      }) async {
        final deadline = DateTime.now().add(Duration(seconds: seconds));
        while (!ready() && DateTime.now().isBefore(deadline)) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(
          ready(),
          isTrue,
          reason:
              '$step · ${desktop.error ?? desktop.workspace.error ?? session?.issue ?? session?.state}',
        );
        checks[step] = clock.elapsedMilliseconds;
        debugPrint('PROJECT_AGENT $step ${clock.elapsedMilliseconds}ms');
      }

      Future<void> tap(Finder finder) async {
        await until(
          'visible ${finder.describeMatch(Plurality.one)}',
          () => finder.evaluate().isNotEmpty,
        );
        await tester.ensureVisible(finder.first);
        await tester.tap(finder.first);
        await tester.pump(const Duration(milliseconds: 250));
      }

      final pty = find.byKey(const Key('project-agent-pty'));
      String screen() =>
          tester.widget<TerminalView>(pty).terminal.buffer.getText();
      try {
        await tester.pumpWidget(
          AppProviders(
            workspaceFileService: storage,
            child: Builder(
              builder: (context) {
                desktop = context.read<DesktopWorkspaceViewModel>();
                sessions = context.read<ProjectAgentSessions>();
                return const QaApp();
              },
            ),
          ),
        );
        await until(
          'installed engine contract',
          () => desktop.initialized && desktop.contract?['example'] is Map,
        );
        await tap(find.text('새 프로젝트'));
        await tester.enterText(
          find.byKey(const Key('workspace-dialog-input')),
          project,
        );
        await tester.enterText(
          find.byKey(const Key('project-parent-path')),
          target.path,
        );
        final codex = find.widgetWithText(ChoiceChip, 'Codex');
        await tap(codex);
        expect(tester.widget<ChoiceChip>(codex).selected, true);
        await tap(find.widgetWithText(FilledButton, '확인'));
        await until(
          'project terminal opened automatically',
          () => pty.evaluate().length == 1 && desktop.workspace.project != null,
        );
        final ws = desktop.workspace;
        final id = ws.project!.id;
        final root = ws.repository.projectPath(id)!;
        expect(ws.project!.agentProvider, 'codex');
        expect(
          await File('$root/.agents/skills/qa-project/SKILL.md').exists(),
          true,
        );
        session = sessions.forProject(id, root);
        final current = session;
        await until(
          'native Codex running',
          () => current.running && current.service.pid != null,
        );
        final pid = current.service.pid;
        expect(pid, greaterThan(0));
        expect(tester.getSize(pty).height, greaterThan(60));
        expect(current.providerId, 'codex');
        expect(current.directory, root);
        final draft = File('$root/drafts/$filename');
        expect(draft.existsSync(), false);

        // Submit as soon as Checker exposes the request field. Input readiness belongs to the product.
        final request = find.byKey(const Key('project-agent-request'));
        await tester.enterText(request, prompt);
        final send = find.widgetWithIcon(IconButton, Icons.send);
        await until(
          'request button enabled',
          () =>
              !current.busy &&
              tester.widget<IconButton>(send).onPressed != null,
        );
        expect(tester.widget<TextField>(request).controller!.text, prompt);
        await tap(find.byTooltip('요청 보내기'));
        final requested = clock.elapsedMilliseconds;
        await until(
          'request field cleared',
          () => tester.widget<TextField>(request).controller!.text.isEmpty,
        );
        await until(
          'terminal received Korean request',
          () =>
              screen().contains('이 QA 프로젝트') ||
              screen().contains('agent-example') ||
              screen().contains('Working (') ||
              draft.existsSync(),
        );
        await tap(find.byTooltip('닫기'));
        await until(
          'panel hidden with native child alive',
          () =>
              pty.evaluate().isEmpty &&
              current.service.pid == pid &&
              current.running,
        );
        await tap(find.text('프로젝트 에이전트'));
        await until(
          'same native child on reopen',
          () =>
              pty.evaluate().length == 1 &&
              current.running &&
              current.service.pid == pid,
        );
        checks['samePid'] = pid;
        expect(
          identical(
            tester.widget<TerminalView>(pty).terminal,
            current.terminal,
          ),
          true,
        );
        await until(
          'Codex wrote draft to project',
          draft.existsSync,
          seconds: 180,
        );
        final authored = await draft.readAsString();
        expect(jsonDecode(authored), desktop.contract!['example']);
        checks['authorMilliseconds'] = clock.elapsedMilliseconds - requested;
        checks['draftSha256'] = sha256
            .convert(utf8.encode(authored))
            .toString();
        await tap(find.byTooltip('닫기'));
        await tap(find.byTooltip('파일'));
        await tap(find.text('작성한 QA 가져오기'));
        await tap(find.text(filename));
        await until(
          'validated and opened in QA editor',
          () => ws.qa?.name == title && desktop.work.source == authored,
          seconds: 90,
        );
        expect(ws.project!.documents.single.source, authored);
        final stored = ws.repository.sourcePath(id, ws.qa!)!;
        expect(await File(stored).readAsString(), authored);
        expect(
          (await storage.read()).projects.single.documents.single.source,
          authored,
        );
        checks['persistedScenario'] = stored.substring(root.length + 1);
        checks['complete'] = true;
      } finally {
        if (session case final current?) {
          final view = pty.evaluate().isNotEmpty;
          if (view && checks['complete'] != true) {
            final tail = screen();
            await File('${run.path}/terminal-on-failure.txt').writeAsString(
              tail.substring(tail.length > 5000 ? tail.length - 5000 : 0),
            );
          }
          await sessions.closeAll();
          checks['nativeSessionClosed'] =
              !current.service.active && !current.service.cleanupUnknown;
          expect(checks['nativeSessionClosed'], true);
        }
        await File('${run.path}/verification.json')
            .writeAsString(const JsonEncoder.withIndent('  ').convert(checks));
        debugPrint('PROJECT_AGENT evidence ${run.path}');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
    skip:
        !Platform.isWindows ||
        !const bool.fromEnvironment('QA_TERMINAL_LIVE_CODEX'),
    timeout: const Timeout(Duration(minutes: 7)),
  );
}
