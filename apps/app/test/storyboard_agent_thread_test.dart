import 'fixtures/project_terminal_view_fixture.dart';

import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_agent_thread.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_agent_panel.dart';
import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/view_models/project_agent_sessions.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/run_review/models/engine_execution.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show WorkspaceEngine, FakeDefaults;
import 'storyboard_authoring_test.dart' show StoryAi, sources, rows;

class _ThreadAi extends StoryAi {
  final conversations = <String>[];
  Map<String, dynamic>? last;
  @override
  Future<Map<String, dynamic>> generateObject(
    AiSettings settings,
    Directory sessions,
    String prompt,
    Map<String, dynamic> schema,
  ) async {
    conversations.add(settings.sessionId!);
    expect(settings.provider, 'claude');
    expect(settings.model, 'test-model');
    last = jsonDecode(prompt);
    return {'reply': '녹음 종료 후 표시를 확인합니다.', 'qaRequest': '종료 후 말풍선 숨김 검증'};
  }
}

class _EditingEngine extends WorkspaceEngine {
  Map<String, dynamic>? candidate;
  @override
  Future<PreparedScenario> prepare(EngineSettings settings, String source) =>
      super.prepare(
        settings,
        jsonEncode(source == '<fixture/>' ? candidate ?? blueprint : blueprint),
      );
}

void main() {
  testWidgets(
    'agent keeps real provider/session context scoped and applies validated edits only after review',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('qa-agent-turns-');
      addTearDown(() => dir.deleteSync(recursive: true));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 750);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final ai = _ThreadAi(), engine = _EditingEngine();
      engine.blueprint = {
        'target': {
          'platform': 'android',
          'launchTargets': {'app': 'org.test'},
        },
        'flow': {
          'entryNode': 'start',
          'nodes': [
            {'id': 'start', 'type': 'start'},
            {
              'id': 'open',
              'type': 'action',
              'action': 'launch',
              'params': {'target': 'app'},
            },
            {'id': 'end', 'type': 'end'},
          ],
          'edges': [
            {'from': 'start', 'to': 'open'},
            {'from': 'open', 'to': 'end'},
          ],
        },
      };
      late DesktopWorkspaceViewModel desktop;
      late StoryboardAuthoring author;
      final board = Storyboard.parse(sources('mockup'), rows('mockup'));
      const document = QaDocument(
        id: 'qa1',
        name: '녹음 검증',
        source: '<before/>',
        storyEvidence: '{"screen":"Login","state":"empty","target":"org.test"}',
      );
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
                return Scaffold(
                  body: Column(
                    children: [
                      TextButton(
                        onPressed: () => showStoryboardAgent(
                          context,
                          author,
                          state: board.states.first,
                          document: document,
                        ),
                        child: const Text('열기'),
                      ),
                      TextButton(
                        onPressed: () => showStoryboardAgent(context, author),
                        child: const Text('전체'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        final ws = desktop.workspace;
        await ws.initialize();
        await ws.createProject('프로젝트', parent: dir.path);
        await isolateTerminalPrograms(ws.repository.directory, dir.path);
        desktop.contract = {'schema': {}, 'example': engine.blueprint};
        desktop.ai.configure(
          const AiSettings(
            provider: 'claude',
            model: 'test-model',
            executable: 'fake',
          ),
        );
        author = StoryboardAuthoring(desktop);
        await ws.saveStoryboard(
          author.projectId,
          ws.workspace.revision,
          board,
          generated: [document],
          isCurrent: () => true,
        );
        desktop.select(author.projectId, document.id);
        StoryboardAgentThread thread() => StoryboardAgentThread(
          author,
          state: board.states.first,
          document: document,
        );
        final first = thread(),
            sibling = StoryboardAgentThread(author, state: board.states.last);
        await first.ask('말풍선 확인', () => true);
        expect(ai.last!['selectedRow']['screen'], board.states.first.screen);
        expect(ai.last!['selectedQa']['id'], document.id);
        expect(ai.last!['selectedQa']['source'], '<before/>');
        await thread().ask('다시 설명', () => true);
        expect(ai.conversations, [first.threadId, first.threadId]);
        expect((await thread().history()).map((t) => t.request), [
          '말풍선 확인',
          '다시 설명',
        ]);
        expect(sibling.threadId, isNot(first.threadId));
        expect(await sibling.history(), isEmpty);
        for (final changes in [
          {
            'platform': 'ios',
            'launchTargets': {'app': 'org.test'},
          },
          {
            'platform': 'android',
            'launchTargets': {'app': 'org.other'},
          },
        ]) {
          engine.candidate = {...engine.blueprint, 'target': changes};
          await expectLater(
            first.proposeEdit('문구 수정', () => true),
            throwsStateError,
          );
        }
        engine.candidate = {
          ...engine.blueprint,
          'flow': {
            'entryNode': 'start',
            'nodes': [
              ...(engine.blueprint['flow']['nodes'] as List),
              {
                'id': 'compare',
                'type': 'assertion',
                'action': 'assertImage',
                'params': {},
              },
            ],
            'edges': [
              {'from': 'start', 'to': 'open'},
              {'from': 'open', 'to': 'compare'},
              {'from': 'compare', 'to': 'end'},
            ],
          },
        };
        await expectLater(
          first.proposeEdit('준비 확인 없이 비교', () => true),
          throwsStateError,
        );
        engine.candidate = null;
        final proposal = await first.proposeEdit('문구 수정', () => true);
        expect(desktop.work.source, '<before/>');
        desktop.work.editor.edit('<manual/>');
        expect(() => first.apply(proposal), throwsStateError);
        final current = await first.proposeEdit('문구 수정', () => true);
        first.apply(current);
        expect(desktop.work.source, '<fixture/>');
        expect(ws.qa!.source, '<before/>');
        expect(engine.runs, 0);
        await expectLater(
          first.proposeEdit('저장된 버전 변경', () => true, savedTarget: true),
          throwsStateError,
        );
        desktop.select(author.projectId, null);
        final detached = await first.proposeEdit(
          '저장된 버전 변경',
          () => true,
          savedTarget: true,
        );
        expect(ws.qa, isNull);
        expect(author.documents.single.source, '<before/>');
        desktop.select(author.projectId, document.id);
        await expectLater(first.applyToProject(detached), throwsStateError);
        desktop.select(author.projectId, null);
        final reviewed = await first.proposeEdit(
          '저장된 버전 변경',
          () => true,
          savedTarget: true,
        );
        await first.applyToProject(reviewed);
        expect(ws.qa!.source, '<fixture/>');
        expect(engine.runs, 0);
        await StoryboardAgentThread(author).ask('다른 행의 선택', () => true);
      });
      await tester.tap(find.text('열기'));
      final pty = find.byKey(const Key('project-agent-pty'));
      await waitForTerminalWidget(tester, pty);
      expect(find.text('작업 문맥'), findsOneWidget);
      expect(find.byKey(const Key('story-agent-input')), findsNothing);
      final pool = tester.element(pty).read<ProjectAgentSessions>();
      tester.view.physicalSize = const Size(380, 650);
      await tester.pump();
      final close = find.byTooltip('닫기').hitTestable();
      await waitForTerminalWidget(tester, close);
      await tester.tap(close);
      await waitForTerminalWidget(tester, pty, present: false);
      final reopen = find.text('전체').hitTestable();
      await waitForTerminalWidget(tester, reopen);
      await tester.tap(reopen);
      await waitForTerminalWidget(tester, pty);
      await waitForTerminalWidget(tester, close);
      await tester.tap(close);
      await waitForTerminalWidget(tester, pty, present: false);
      await finishTerminalOperation(tester, 'project terminal', pool.closeAll);
      expect(tester.takeException(), isNull);
    },
  );
}
