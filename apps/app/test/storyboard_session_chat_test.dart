import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_agent_thread.dart';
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
    'a saved session exposes chat before a board exists; narrow view retains its draft and response',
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
        await ws.createProject('예시 프로젝트');
        final projectId = ws.project!.id;
        expect(await ws.chooseProjectAgent(projectId, 'claude'), isTrue);
        final projectThread = StoryboardAgentThread(
          StoryboardAuthoring(desktop),
        );
        expect(projectThread.title, '예시 프로젝트');
        expect(projectThread.provider, 'claude');
        await projectThread.ask('프로젝트에서 무엇을 준비할까요?', () => true);
        expect(ai.calls.last.$1, 'claude');
        expect(ai.calls.last.$2['projectName'], '예시 프로젝트');
        expect(ai.calls.last.$2['qaSessionId'], isNull);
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

      final field = find.byKey(const ValueKey('story-agent-input'));
      await until(find.byTooltip('요청 보내기'));
      expect(tester.getTopLeft(field).dx, greaterThan(700));
      expect(find.text('프로젝트에서 무엇을 준비할까요?'), findsNothing);
      await tester.enterText(field, '입력 직후의 기대 결과는?');
      tester.view.physicalSize = const Size(430, 720);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(field).controller!.text,
        '입력 직후의 기대 결과는?',
      );
      await tester.tap(find.byKey(const ValueKey('session-agent-tab')));
      await tester.pumpAndSettle();
      expect(find.text('Codex · QA 에이전트'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('session-board-tab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('요청 보내기'));
      await until(find.text('기대 결과와 기준을 정리했습니다.'));
      expect(ai.calls.last.$1, 'codex');
      expect(ai.calls.last.$2['qaSessionId'], sessionId);
      expect(ai.calls.last.$2['request'], '입력 직후의 기대 결과는?');
      expect(find.text('Codex · QA 에이전트'), findsOneWidget);
      expect(engine.runs, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
