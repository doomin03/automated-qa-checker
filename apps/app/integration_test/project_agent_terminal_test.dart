import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/qa_app.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/view_models/project_agent_sessions.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/view_models/project_agent_terminal_model.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/views/terminal_tab_strip.dart';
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
          '지금 이 QA 프로젝트의 runtime/engine-contract-*.json에서 example 속성의 값 전체를 그대로 읽어서 drafts/agent-example.json에 UTF-8 BOM 없는 JSON 파일로 저장해 주세요. 다른 파일이나 계정은 건드리지 말아 주세요. 저장하면 마지막 응답 한 줄에 QA_DEMO_ 와 DONE 을 공백 없이 이어 적으세요.';
      final checks = <String, dynamic>{};
      final boundary = GlobalKey();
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

      Future<void> openTerminal() async {
        await tap(find.byTooltip('보기'));
        await tap(find.text('프로젝트 터미널'));
      }

      // Only publish the real tab strip, which excludes account and agent terminal output.
      Future<void> captureTabStrip(String name) async {
        await tester.pump(const Duration(milliseconds: 250));
        final surface =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final strip = find.byType(TerminalTabStrip<int>);
        expect(strip, findsOneWidget);
        final box = tester.renderObject<RenderBox>(strip);
        final crop =
            box.localToGlobal(Offset.zero, ancestor: surface) & box.size;
        final source = await surface.toImage(pixelRatio: 1);
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawImageRect(source, crop, Offset.zero & crop.size, ui.Paint());
        final picture = recorder.endRecording();
        final image = await picture.toImage(
          crop.width.ceil(),
          crop.height.ceil(),
        );
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('${run.path}/$name.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          checks[name] = {
            'file': '$name.png',
            'width': image.width,
            'height': image.height,
          };
        } finally {
          image.dispose();
          picture.dispose();
          source.dispose();
        }
      }

      final pty = find.byKey(const Key('project-agent-pty'));
      String screen() =>
          tester.widget<TerminalView>(pty).terminal.buffer.getText();
      bool inputPrompt() {
        final buffer = tester.widget<TerminalView>(pty).terminal.buffer;
        for (var i = buffer.scrollBack; i < buffer.height; i++) {
          final row = buffer.lines[i].getText().trimLeft();
          if (row.startsWith('›') && !RegExp(r'^›\s*\d+[.)]\s').hasMatch(row)) {
            return true;
          }
        }
        return false;
      }

      Future<void> captureMarker(String marker, String name) async {
        final view = tester.state<TerminalViewState>(pty),
            render = view.renderTerminal;
        final surface =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final t = tester.widget<TerminalView>(pty).terminal, buffer = t.buffer;
        Rect? markerRect;
        for (var y = buffer.height - 1; y >= 0 && markerRect == null; y--) {
          final line = buffer.lines[y];
          for (var x = 0; x + marker.length <= t.viewWidth; x++) {
            if (!marker.codeUnits.asMap().entries.every(
              (c) => line.getCodePoint(x + c.key) == c.value,
            )) {
              continue;
            }
            final local = render.getOffset(CellOffset(x, y));
            final cellRect =
                local &
                Size(render.cellSize.width * marker.length, render.lineHeight);
            if (!(Offset.zero & render.size).contains(cellRect.center) ||
                cellRect.top < 0 ||
                cellRect.bottom > render.size.height) {
              continue;
            }
            markerRect =
                render.localToGlobal(local, ancestor: surface) & cellRect.size;
            break;
          }
        }
        expect(
          markerRect,
          isNotNull,
          reason: 'public marker must be visible inside the real PTY',
        );
        final tabs = tester.renderObject<RenderBox>(
          find.byType(TerminalTabStrip<int>),
        );
        final header =
            tabs.localToGlobal(Offset.zero, ancestor: surface) & tabs.size;
        final source = await surface.toImage(pixelRatio: 1);
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawRect(
          Offset.zero &
              Size(header.width, header.height + markerRect!.height + 12),
          ui.Paint()..color = const Color(0xff151515),
        );
        canvas.drawImageRect(
          source,
          header,
          Offset.zero & header.size,
          ui.Paint(),
        );
        canvas.drawImageRect(
          source,
          markerRect,
          Offset(8, header.height + 6) & markerRect.size,
          ui.Paint(),
        );
        final picture = recorder.endRecording(),
            image = await picture.toImage(
              header.width.ceil(),
              (header.height + markerRect.height + 12).ceil(),
            );
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('${run.path}/$name.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          checks[name] = {
            'marker': marker,
            'file': '$name.png',
            'width': image.width,
            'height': image.height,
          };
        } finally {
          image.dispose();
          picture.dispose();
          source.dispose();
        }
      }

      try {
        await tester.pumpWidget(
          AppProviders(
            workspaceFileService: storage,
            child: Builder(
              builder: (context) {
                desktop = context.read<DesktopWorkspaceViewModel>();
                sessions = context.read<ProjectAgentSessions>();
                return RepaintBoundary(key: boundary, child: const QaApp());
              },
            ),
          ),
        );
        await until(
          'installed engine contract',
          () => desktop.initialized && desktop.contract?['example'] is Map,
        );
        // Arrange only the synthetic project. Opening, switching and closing use the visible desktop UI.
        await desktop.createProject(
          project,
          parent: target.path,
          agentProvider: 'codex',
        );
        await until(
          'isolated project created',
          () => desktop.workspace.project?.name == project,
        );
        await openTerminal();
        await until(
          'project terminal opened from View',
          () => pty.evaluate().length == 1,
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
        final firstTab = find.byKey(const ValueKey('project-tab-1'));
        final secondTab = find.byKey(const ValueKey('project-tab-2'));
        const singleTerminal = bool.fromEnvironment('QA_SINGLE_TERMINAL');
        ProjectAgentTerminalModel? peer;
        if (!singleTerminal) {
          await tap(find.byKey(const Key('project-terminal-add')));
          await until('second distinct native Codex PTY', () {
            final models = sessions.tabsForProject(id, root);
            return models.length == 2 &&
                models.last.running &&
                models.last.service.pid != null;
          });
          final second = sessions.forProject(id, root),
              secondPid = second.service.pid;
          peer = second;
          checks['secondPid'] = secondPid;
          expect(secondPid, greaterThan(0));
          expect(secondPid, isNot(pid));
          await tap(firstTab);
          expect(sessions.forProject(id, root), same(current));
          expect(
            tester.widget<TerminalView>(pty).terminal,
            same(current.terminal),
          );
          await tap(secondTab);
          expect(sessions.forProject(id, root), same(second));
          expect(
            tester.widget<TerminalView>(pty).terminal,
            same(second.terminal),
          );
          expect(firstTab.hitTestable(), findsOneWidget);
          expect(secondTab.hitTestable(), findsOneWidget);
          await captureTabStrip('01-two-live-project-tabs');
          await tap(firstTab);
        } else {
          expect(sessions.tabsForProject(id, root), [current]);
          expect(secondTab, findsNothing);
          checks['singleTerminal'] = true;
        }
        await until('project TUI accepts typing', inputPrompt);
        await tap(pty);
        tester.widget<TerminalView>(pty).terminal.paste('QA_DEMO_INPUT');
        await until(
          'input is painted by native CLI',
          () => screen().contains('QA_DEMO_INPUT'),
        );
        await captureMarker('QA_DEMO_INPUT', '03-native-cli-input');
        if (peer case final second?) {
          await tap(find.byKey(const ValueKey('project-tab-close-2')));
          await until(
            'closed peer tab and retained first native PID',
            () =>
                sessions.tabsForProject(id, root).length == 1 &&
                !second.service.active &&
                !second.service.cleanupUnknown &&
                current.running &&
                current.service.pid == pid &&
                sessions.forProject(id, root) == current,
          );
          expect(secondTab, findsNothing);
          await captureTabStrip('02-project-tab-after-peer-close');
        }
        final draft = File('$root/drafts/$filename');
        expect(draft.existsSync(), false);

        await tap(pty);
        tester.widget<TerminalView>(pty).terminal.paste(' $prompt');
        // Codex may collapse a long native bracketed paste. Append a short
        // sentinel separately to confirm the focused PTY accepted input.
        await tester.pump(const Duration(milliseconds: 300));
        tester.widget<TerminalView>(pty).terminal.paste(' REQ_END');
        await until(
          'native request input acknowledged',
          () => screen().contains('REQ_END'),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        final requested = clock.elapsedMilliseconds;
        await tap(find.byTooltip('닫기'));
        await until(
          'panel hidden with native child alive',
          () =>
              pty.evaluate().isEmpty &&
              current.service.pid == pid &&
              current.running,
        );
        await openTerminal();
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
        await until(
          'native CLI wrote the public completion marker',
          () => screen().contains('QA_DEMO_DONE'),
          seconds: 75,
        );
        await captureMarker('QA_DEMO_DONE', '04-native-cli-response');
        final buffer = current.terminal.buffer;
        final visibleRows = [
          for (int i = buffer.scrollBack; i < buffer.height; i++)
            buffer.lines[i].getText(),
        ];
        checks['terminalAfterTurn'] = {
          'width': current.terminal.viewWidth,
          'height': current.terminal.viewHeight,
          'cursor': [buffer.cursorX, buffer.cursorY],
          'composerRows': [
            for (final row in visibleRows.indexed)
              if (row.$2.trimLeft().startsWith('›')) row.$1,
          ],
          'uuidRows': [
            for (final row in visibleRows.indexed)
              if (RegExp(
                r'[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}',
                caseSensitive: false,
              ).hasMatch(row.$2))
                row.$1,
          ],
          'bound': current.conversationId != null,
        };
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
        await until(
          'Codex exposed the authored conversation UUID',
          () => current.conversationId != null,
        );
        final previousConversation = current.conversationId!;
        await tap(find.byKey(const Key('toggle-qa-agent')));
        await until(
          'QA editor reopened the primary CLI conversation',
          () =>
              pty.evaluate().length == 1 &&
              identical(sessions.forProject(id, root), current) &&
              identical(
                tester.widget<TerminalView>(pty).terminal,
                current.terminal,
              ) &&
              current.service.pid == pid &&
              current.conversationId == previousConversation,
        );
        checks['editorReusedPrimaryConversation'] = true;
        await tap(find.byTooltip('닫기'));
        await until(
          'editor returned with primary PTY running',
          () =>
              pty.evaluate().isEmpty &&
              current.running &&
              current.service.pid == pid,
        );
        final editorBoundary =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final editorImage = await editorBoundary.toImage(pixelRatio: 1);
        try {
          final bytes = await editorImage.toByteData(
            format: ui.ImageByteFormat.png,
          );
          await File('${run.path}/05-workbench-editor.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          editorImage.dispose();
        }
        final previousTab = current.tabId;
        final previousSessions = sessions;
        await previousSessions.closeAll();
        expect(current.service.active, isFalse);
        expect(current.service.cleanupUnknown, isFalse);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pumpWidget(
          AppProviders(
            workspaceFileService: WorkspaceFileService(
              directory: storage.directory,
            ),
            child: Builder(
              builder: (context) {
                sessions = context.read<ProjectAgentSessions>();
                desktop = context.read<DesktopWorkspaceViewModel>();
                return const MaterialApp(home: SizedBox.shrink());
              },
            ),
          ),
        );
        expect(identical(sessions, previousSessions), isFalse);
        final restored = sessions.openPrimary(id, root);
        session = restored;
        expect(identical(restored, current), isFalse);
        expect(restored.tabId, previousTab);
        expect(restored.conversationId, isNull);
        await restored.start('codex');
        await until(
          'fresh PTY reported the original provider conversation UUID',
          () =>
              restored.running &&
              restored.conversationId == previousConversation,
          seconds: 45,
        );
        expect(restored.service.pid, isNotNull);
        expect(restored.service.pid, isNot(pid));
        checks['restoredConversation'] = {
          'freshProviderScope': true,
          'firstPid': pid,
          'secondPid': restored.service.pid,
          'firstProviderUuidSha256': sha256
              .convert(utf8.encode(previousConversation))
              .toString(),
          'secondProviderUuidSha256': sha256
              .convert(utf8.encode(restored.conversationId!))
              .toString(),
        };
        checks['complete'] = true;
      } finally {
        if (session case final current?) {
          if (pty.evaluate().isNotEmpty) {
            Navigator.of(tester.element(pty.first)).pop();
            await tester.pumpAndSettle();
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
