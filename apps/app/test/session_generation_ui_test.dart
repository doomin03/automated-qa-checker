import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_workspace.dart';
import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';

import 'desktop_workspace_test.dart' show FakeDefaults, WorkspaceEngine;
import 'storyboard_authoring_test.dart' show StoryAi;

class _FlowAi extends StoryAi {
  @override
  Future<Map<String, dynamic>> generateObject(
    AiSettings settings,
    Directory directory,
    String prompt,
    Map<String, dynamic> schema,
  ) async {
    if ((schema['properties'] as Map).containsKey('ready')) {
      return {'ready': true};
    }
    final request = jsonDecode(prompt) as Map;
    final ref = (request['sources'] as List).single['reference'];
    return {
      'states': [
        {
          'screen': 'Login',
          'state': 'Ready',
          'transition': 'Open Login',
          'mapping': {
            'reference': ref,
            'feature': 'LOGIN-1',
            'quote': 'LOGIN-1',
            'uncertain': false,
          },
          'options': [
            {
              'reference': ref,
              'quote': 'Login ready',
              'expected': 'Login ready',
            },
          ],
        },
      ],
      'journeys': [
        {
          'name': 'Sign in',
          'steps': [
            {'screen': 'Login', 'state': 'Ready'},
          ],
        },
      ],
      'questions': [],
    };
  }
}

void main() {
  testWidgets(
    'intake saves only the board and a reviewed row generates XML on explicit request',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 850);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dir = Directory.systemTemp.createTempSync(
        'checker-authoring-flow-',
      );
      addTearDown(() => dir.deleteSync(recursive: true));
      final files = WorkspaceFileService(directory: dir);
      final ai = _FlowAi(), engine = WorkspaceEngine();
      engine.blueprint = {
        'target': {
          'platform': 'web',
          'launchTargets': {'go': 'https://qa.test'},
        },
        'flow': {
          'entryNode': 'start',
          'nodes': [
            {'id': 'start', 'type': 'start'},
            {
              'id': 'launch',
              'action': 'launch',
              'params': {'target': 'go'},
            },
            {'id': 'step1', 'type': 'assertion'},
            {'id': 'end', 'type': 'end'},
          ],
          'edges': [
            {'from': 'start', 'to': 'launch'},
            {'from': 'launch', 'to': 'step1'},
            {'from': 'step1', 'to': 'end'},
          ],
        },
      };
      final opened = ValueNotifier<StoryboardAuthoring?>(null);
      addTearDown(opened.dispose);
      late DesktopWorkspaceViewModel desktop;
      await tester.pumpWidget(
        AppProviders(
          aiService: ai,
          engineService: engine,
          workspaceFileService: files,
          desktopDefaultsService: FakeDefaults(),
          child: Builder(
            builder: (ctx) {
              desktop = ctx.read<DesktopWorkspaceViewModel>();
              return MaterialApp(
                home: ValueListenableBuilder<StoryboardAuthoring?>(
                  valueListenable: opened,
                  builder: (_, authoring, _) => authoring == null
                      ? const SizedBox()
                      : StoryboardWorkspace(
                          authoring: authoring,
                          newSession: true,
                        ),
                ),
              );
            },
          ),
        ),
      );
      await tester.runAsync(() async {
        await desktop.workspace.initialize();
        expect(await desktop.workspace.createProject('Fixture'), true);
        desktop.contract = {'schema': {}, 'example': {}};
      });
      opened.value = StoryboardAuthoring(desktop);
      await tester.pumpAndSettle();
      Future<void> press(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pump();
      }

      Future<void> until(Finder f) async {
        for (var i = 0; i < 250 && f.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        expect(f, findsWidgets);
      }

      await press(find.text('세션 만들기'));
      await until(find.text('링크 추가'));
      await press(find.text('링크 추가'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('story-link-url')),
        'https://brief.test/login',
      );
      await tester.enterText(
        find.byKey(const ValueKey('story-link-excerpt')),
        'LOGIN-1 Login ready',
      );
      await press(find.text('적용'));
      await until(find.text('AI에 제공할 자료 확인'));
      await press(find.text('테스트 실행 대상'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('session-execution-target')),
        'https://qa.test',
      );
      await press(find.text('스토리보드 생성'));
      await until(find.text('전체 스토리보드'));
      final session = opened.value!.session!;
      final draft = await tester.runAsync(
        () async => (await files.read()).projects.single,
      );
      final board = draft!.session(session.id)!.board!;
      expect(board.plan!.journeys.single.name, 'Sign in');
      expect(draft.documents, isEmpty);
      expect(ai.requests, 0);
      await press(
        find.byKey(ValueKey('graph-state-${board.states.single.key}')),
      );
      await press(find.text('기대 결과와 근거'));
      await tester.pumpAndSettle();
      await press(find.text('이 근거 채택'));
      await until(find.textContaining('채택됨 · Login ready'));
      await press(find.text('기능 QA 추가'));
      await until(find.text('이 행의 QA XML 생성'));
      expect(ai.requests, 0);
      await press(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('QA XML 생성'),
        ),
      );
      await until(find.text('검증을 통과한 QA 1개를 프로젝트에 저장했습니다.'));
      final project = (await tester.runAsync(
        () async => (await files.read()).projects.single,
      ))!;
      expect(project.documents.single.sessionId, session.id);
      expect(
        project.documents.single.hasStoryboardState(board.states.single.key),
        true,
      );
      expect(ai.requests, 1);
      await press(find.text('같은 행에 더 추가'));
      await tester.enterText(
        find.byKey(const ValueKey('story-qa-request')),
        '인증 취소 후 버튼을 다시 확인',
      );
      await press(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('QA XML 생성'),
        ),
      );
      await until(find.text('QA를 저장했습니다'));
      await press(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('보드로 돌아가기'),
        ),
      );
      await until(find.text('전체 스토리보드'));
      expect(opened.value!.documents, hasLength(2));
      expect(ai.requests, 2);
      expect(engine.runs, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
