import 'package:automated_qa_desktop/features/interactive_terminal/view_models/project_agent_sessions.dart';
import 'package:xterm2/xterm.dart';

import 'fixtures/project_terminal_view_fixture.dart';

import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_workspace.dart';
import 'package:automated_qa_desktop/core/authoring_profile.dart';
import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show WorkspaceEngine, FakeDefaults;
import 'storyboard_authoring_test.dart' show StoryAi;

class _Conversation extends StoryAi {
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<Map<String, dynamic>> generateObject(
    AiSettings settings,
    Directory sessions,
    String prompt,
    Map<String, dynamic> schema,
  ) async {
    calls.add((settings.provider, jsonDecode(prompt) as Map<String, dynamic>));
    return {'reply': '기대 결과와 기준을 정리했습니다.', 'qaRequest': ''};
  }
}

void main() {
  testWidgets(
    'a saved session on a narrow display reuses its project terminal before a board exists',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('checker-chat-surface-');
      addTearDown(() => dir.deleteSync(recursive: true));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 760);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final ai = _Conversation();
      final engine = WorkspaceEngine();
      final open = ValueNotifier<StoryboardAuthoring?>(null);
      addTearDown(open.dispose);
      late DesktopWorkspaceViewModel desktop;
      await tester.pumpWidget(
        AppProviders(
          aiService: ai,
          engineService: engine,
          desktopDefaultsService: FakeDefaults(),
          workspaceFileService: WorkspaceFileService(directory: dir),
          child: MaterialApp(
            home: Builder(
              builder: (context) {
                desktop = context.read<DesktopWorkspaceViewModel>();
                return ValueListenableBuilder(
                  valueListenable: open,
                  builder: (_, author, _) => author == null
                      ? const SizedBox.shrink()
                      : StoryboardWorkspace(authoring: author),
                );
              },
            ),
          ),
        ),
      );
      final sessionId = 'a' * 32;
      await tester.runAsync(() async {
        final ws = desktop.workspace;
        await ws.initialize();
        await ws.createProject('예시 프로젝트', parent: dir.path);
        await isolateTerminalPrograms(ws.repository.directory, dir.path);
        final projectId = ws.project!.id;
        expect(await ws.chooseProjectAgent(projectId, 'claude'), isTrue);
        expect(
          await ws.saveAuthoringSession(
            projectId,
            ws.workspace.revision,
            QaAuthoringSession(
              id: sessionId,
              number: 1,
              createdAt: '2026-01-01T00:00:00Z',
              profile: const AuthoringProfile('codex', ''),
            ),
            create: true,
            isCurrent: () => true,
          ),
          isTrue,
        );
        open.value = StoryboardAuthoring(desktop, sessionId: sessionId);
      });
      Future<void> until(Finder f) async {
        for (var i = 0; i < 120 && f.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 15));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        expect(f, findsWidgets);
      }

      final entry = find.byKey(const Key('story-agent-terminal'));
      await until(entry);
      await tester.tap(entry);
      await waitForTerminalWidget(
        tester,
        find.byKey(const Key('project-agent-pty')),
      );
      final host = find.byKey(const Key('project-agent-pty'));
      final pool = tester.element(host).read<ProjectAgentSessions>();
      final pid = desktop.workspace.projectId!;
      final root = desktop.workspace.repository.projectPath(pid)!;
      final primary = pool.primaryForProject(pid, root);
      expect(primary.tabId, isNotEmpty);
      expect(
        tester.widget<TerminalView>(host).terminal,
        same(primary.terminal),
      );
      expect(find.byKey(const Key('story-agent-input')), findsNothing);
      expect(find.byKey(const Key('project-agent-request')), findsNothing);
      tester.view.physicalSize = const Size(430, 720);
      await tester.pump();
      final close = find.byTooltip('닫기').hitTestable();
      await waitForTerminalWidget(tester, close);
      await tester.tap(close);
      await waitForTerminalWidget(tester, host, present: false);
      await waitForTerminalWidget(tester, entry.hitTestable());
      final secondary = pool.addTab(pid, root);
      expect(pool.forProject(pid, root), same(secondary));
      await tester.tap(entry);
      await waitForTerminalWidget(
        tester,
        find.byKey(const Key('project-agent-pty')),
      );
      expect(pool.forProject(pid, root), same(primary));
      expect(
        tester.widget<TerminalView>(host).terminal,
        same(primary.terminal),
      );
      expect(ai.calls, isEmpty);
      expect(engine.runs, 0);
      expect(tester.takeException(), isNull);
      await tester.tap(close);
      await waitForTerminalWidget(tester, host, present: false);
      await finishTerminalOperation(tester, 'project terminal', pool.closeAll);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
