import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_details.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_workspace.dart';
import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';

import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';

import 'fixtures/project_terminal_view_fixture.dart';
import 'desktop_workspace_test.dart' show FakeDefaults, WorkspaceEngine;
import 'storyboard_authoring_test.dart' show StoryAi;

class _FlowAi extends StoryAi {
  var objectRequests = 0;

  @override
  Future<Map<String, dynamic>> generateObject(
    AiSettings settings,
    Directory directory,
    String prompt,
    Map<String, dynamic> schema,
  ) async {
    objectRequests++;
    throw StateError('A widget must not submit a separate AI request.');
  }
}

class _PickedTcAuthoring extends StoryboardAuthoring {
  _PickedTcAuthoring(super.desktop, this.tcFile);
  final File tcFile;

  // Substitute only the native file chooser; the product reads the selected file.
  @override
  Future<String?> chooseTcFile() async => tcFile.path;
}

void main() {
  testWidgets(
    'large journey picker supports search, cancel and keyboard close at narrow width',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final labels = List.generate(
        22,
        (index) => 'TC-${index + 10} · 긴 이름의 로그인 후 복습 여정',
      );
      var selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  final next = await pickStoryboardItem(
                    context,
                    title: '여정 선택',
                    labels: labels,
                    selected: selected,
                  );
                  if (next != null) selected = next;
                },
                child: const Text('여정 선택'),
              ),
            ),
          ),
        ),
      );
      final open = find.widgetWithText(TextButton, '여정 선택');
      await tester.tap(open);
      await tester.pumpAndSettle();
      final query = find.widgetWithText(TextField, '목록 검색');
      await tester.enterText(query, '없는 TC');
      await tester.pumpAndSettle();
      expect(find.text('검색 결과가 없습니다.'), findsOneWidget);
      await tester.enterText(query, 'tc-30');
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, labels[20]));
      await tester.pumpAndSettle();
      expect(selected, 20);
      await tester.tap(open);
      await tester.pumpAndSettle();
      await tester.enterText(query, 'TC-30');
      await tester.pumpAndSettle();
      expect(tester.widget<ListTile>(find.byType(ListTile)).selected, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(selected, 20);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a local TC and reviewed terminal files create row-linked QA only after acceptance',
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
      final assertion = {
        'id': 'step1',
        'type': 'assertion',
        'action': 'assertText',
      };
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
            assertion,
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
        await isolateTerminalPrograms(
          desktop.workspace.repository.directory,
          dir.path,
        );
        await desktop.workspace.initialize();
        expect(
          await desktop.workspace.createProject(
            'Fixture',
            agentProvider: 'codex',
          ),
          true,
        );
        desktop.contract = {'schema': {}, 'example': {}};
      });
      const tc = 'LOGIN-1 Login ready';
      final tcFile = File('${dir.path}/login-tc.md')..writeAsStringSync(tc);
      opened.value = _PickedTcAuthoring(desktop, tcFile);
      await tester.pumpAndSettle();
      Future<void> until(Finder f) async {
        for (var i = 0; i < 250 && f.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        expect(
          f,
          findsWidgets,
          reason: tester
              .widgetList<Text>(find.byType(Text))
              .map((t) => t.data)
              .join(' / '),
        );
      }

      Future<void> press(Finder f) async {
        await until(f);
        await tester.ensureVisible(f);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(f);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
      }

      final author = opened.value!;
      final root = desktop.workspace.repository.projectPath(author.projectId)!;
      final drafts = Directory('$root/drafts');
      final terminalClose = find.byTooltip('닫기');

      await press(find.byKey(const ValueKey('create-agent-session')));
      await until(terminalClose);
      await press(terminalClose);
      await press(find.text('TC 파일 선택'));
      await until(find.text('AI에 제공할 자료 확인'));
      await press(find.text('테스트 실행 대상'));
      await tester.enterText(
        find.byKey(const ValueKey('session-execution-target')),
        'https://qa.test',
      );
      await press(find.text('저장'));
      await press(find.text('스토리보드 생성'));
      await until(find.text('스토리보드 파일 검토'));
      final session = author.session!;
      expect(session.inputs['tc']['tcFile'], tcFile.path);
      expect(session.board, isNull);
      expect(author.documents, isEmpty);

      // This file represents what a CLI writes after a user submits a request in the PTY.
      // Its reference is taken from the exact source snapshot provided to that CLI.
      await tester.runAsync(() async {
        final contexts = await Directory('$root/runtime')
            .list()
            .where((e) => e is File)
            .cast<File>()
            .where(
              (f) => f.uri.pathSegments.last.startsWith('authoring-context-'),
            )
            .toList();
        final context = jsonDecode(await contexts.single.readAsString()) as Map;
        expect(context['sessionId'], session.id);
        final source = (context['sources'] as List).single as Map;
        expect(source['content'], contains(tc));
        final reference = source['reference'] as String;
        await File('${drafts.path}/storyboard.json').writeAsString(
          jsonEncode({
            'states': [
              {
                'screen': 'Login',
                'state': 'Ready',
                'transition': 'Open Login',
                'mapping': {
                  'reference': reference,
                  'feature': 'LOGIN-1',
                  'quote': 'LOGIN-1',
                  'uncertain': false,
                },
                'options': [
                  {
                    'role': 'document',
                    'reference': reference,
                    'quote': 'Login ready',
                    'expected': 'Login ready',
                  },
                ],
              },
            ],
            'projectPlan': {
              'goal': 'Verify login',
              'available': 1,
              'tcReferences': [reference],
              'categories': {reference: 'tc'},
              'questions': [],
              'journeys': [
                {
                  'name': 'Sign in',
                  'steps': [
                    storyDigest(['Login', 'Ready']),
                  ],
                },
              ],
            },
          }),
        );
      });
      await press(find.text('스토리보드 파일 검토'));
      await until(find.text('스토리보드 초안 선택'));
      await press(find.widgetWithText(ListTile, 'storyboard.json'));
      await until(find.text('스토리보드에 적용'));
      expect(author.board, isNull);
      await press(find.text('스토리보드에 적용'));
      await until(find.text('스토리보드를 저장했습니다.'));
      await press(terminalClose);
      await until(find.text('전체 스토리보드'));
      final board = author.board!;
      expect(board.plan!.journeys.single.name, 'Sign in');
      expect(author.documents, isEmpty);
      final chooseJourney = find.widgetWithText(OutlinedButton, '여정 선택');
      Finder option(String label) => find.descendant(
        of: find.byType(Dialog).last,
        matching: find.widgetWithText(ListTile, label),
      );
      await press(chooseJourney);
      await press(option('Sign in'));
      await until(find.textContaining('1 / 1단계'));
      await press(chooseJourney);
      expect(tester.widget<ListTile>(option('Sign in')).selected, isTrue);
      await press(option('전체 스토리보드'));
      await press(
        find.byKey(ValueKey('graph-state-${board.states.single.key}')),
      );
      await press(find.text('기대 결과와 근거'));
      await press(find.text('이 근거 채택'));
      await until(find.textContaining('채택됨 · Login ready'));

      Future<void> importCandidate(
        String name,
        String action,
        int previousCount,
      ) async {
        final source = jsonEncode({
          ...engine.blueprint,
          'flow': {
            ...(engine.blueprint['flow'] as Map<String, dynamic>),
            'nodes': [
              for (final node in engine.blueprint['flow']['nodes'])
                if (node['id'] == 'step1')
                  {...node as Map, 'action': action}
                else
                  node,
            ],
          },
        });
        await tester.runAsync(
          () => File('${drafts.path}/$name').writeAsString(source),
        );
        await press(find.text('터미널에서 QA XML 작성'));
        await until(terminalClose);
        // A terminal can briefly enable project actions before the isolated
        // executable lookup begins. Wait for its final status before tapping.
        await until(find.textContaining('실행 파일을 설정하세요.'));
        final importButton = find
            .widgetWithText(TextButton, '작성한 QA 가져오기')
            .last;
        final candidate = find.widgetWithText(ListTile, name);
        await tester.ensureVisible(importButton);
        for (var i = 0; i < 250 && candidate.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 30));
          if (candidate.evaluate().isNotEmpty) break;
          if (importButton.hitTestable().evaluate().isNotEmpty &&
              tester.widget<TextButton>(importButton).onPressed != null) {
            await tester.tap(importButton);
            await tester.pump();
          }
        }
        await until(candidate);
        await press(candidate);
        await until(find.text('검증하고 가져오기'));
        expect(author.documents, hasLength(previousCount));
        await press(find.text('검증하고 가져오기'));
        await until(find.text('검증한 QA를 이 프로젝트에 저장했습니다.'));
        await press(terminalClose);
        await until(find.text('QA를 저장했습니다'));
        expect(author.documents.where((d) => d.source == source), hasLength(1));
      }

      await press(find.text('기능 QA 추가'));
      await until(find.text('이 행의 QA XML 생성'));
      await importCandidate('functional.json', 'assertText', 0);
      tester.view.physicalSize = const Size(360, 800);
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      final addDesign = find.descendant(
        of: dialog,
        matching: find.text('디자인 QA 추가'),
      );
      final addFunctional = find.descendant(
        of: dialog,
        matching: find.text('기능 QA 추가'),
      );
      expect(
        tester.getRect(dialog).contains(tester.getCenter(addDesign)),
        isTrue,
      );
      expect(
        tester.getRect(dialog).contains(tester.getCenter(addFunctional)),
        isTrue,
      );
      expect(
        tester.getRect(addDesign).overlaps(tester.getRect(addFunctional)),
        isFalse,
      );
      await press(addDesign);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '디자인 QA'))
            .selected,
        isTrue,
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('session-execution-target')),
            )
            .controller!
            .text,
        'https://qa.test',
      );
      tester.view.physicalSize = const Size(1200, 850);
      await tester.pumpAndSettle();
      await importCandidate('design.json', 'assertLayout', 1);
      final project = (await tester.runAsync(
        () async => (await files.read()).projects.single,
      ))!;
      expect(project.session(session.id)!.inputs['tc']['tcFile'], tcFile.path);
      expect(project.documents, hasLength(2));
      for (final doc in project.documents) {
        expect(doc.sessionId, session.id);
        expect(doc.hasStoryboardState(board.states.single.key), isTrue);
      }
      expect(
        project.documents.map((d) => jsonDecode(d.storyEvidence!)['kind']),
        unorderedEquals(['functional', 'design']),
      );
      expect(tcFile.readAsStringSync(), tc);
      expect(ai.objectRequests, 0);
      expect(ai.requests, 0);
      expect(engine.runs, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
