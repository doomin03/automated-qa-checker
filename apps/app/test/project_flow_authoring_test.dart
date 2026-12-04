import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/storyboard_authoring.dart';
import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/project_story_sources.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:flutter/material.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_sources.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show WorkspaceEngine, FakeDefaults;
import 'storyboard_authoring_test.dart' show StoryAi;
import 'tc_storyboard_sources_test.dart' show IntakeAuthor;

const specRef = 'plan.md', slideRef = 'mock.pptx#slide3.xml';
const cases = [
  ('Login', 'Ready', 'Login visible'),
  ('Home', 'Done', 'Home visible'),
];

class ProjectAi extends StoryAi {
  String fault = '';
  @override
  Future<Map<String, dynamic>> generateObject(
    AiSettings settings,
    Directory sessions,
    String prompt,
    Map<String, dynamic> schema,
  ) async {
    final request = jsonDecode(prompt);
    if (request['inventory'] != null) {
      expect(request['inventory'], hasLength(2));
      return {
        'references': [specRef, fault == 'ref' ? 'missing' : slideRef],
      };
    }
    expect(request['sources'], hasLength(2));
    return {
      'states': [
        for (final (screen, state, message) in cases)
          {
            'screen': screen,
            'state': state,
            'transition': 'Move to $screen',
            'nextScreen': screen == 'Login' ? 'Home' : null,
            'mapping': {
              'reference': specRef,
              'feature': 'AUTH-1',
              'quote': 'AUTH-1 login',
              'uncertain': screen == 'Home',
            },
            'options': [
              {
                'reference': slideRef,
                'quote': fault == 'quote' ? 'AUTH-1 login' : message,
                'expected': message,
              },
            ],
          },
      ],
      'journeys': [
        {
          'name': 'Log in',
          'steps': [
            for (final (screen, state, _) in cases)
              {'screen': screen, 'state': fault == 'step' ? 'unknown' : state},
          ],
        },
      ],
      'questions': ['Confirm the Home mapping'],
    };
  }
}

void makeSources(Directory folder) {
  File('${folder.path}/plan.md').writeAsStringSync('AUTH-1 login');
  final archive = Archive()
    ..addFile(
      ArchiveFile.string(
        'ppt/slides/slide3.xml',
        '<s><p><r><t>Login </t></r><r><t>visible</t></r></p><p><t>Home visible</t></p></s>',
      ),
    )
    ..addFile(
      ArchiveFile.string('ppt/notesSlides/notesSlide1.xml', '<p>Ignored</p>'),
    );
  File('${folder.path}/mock.pptx')
      .writeAsBytesSync(ZipEncoder().encode(archive));
  File('${folder.path}/mock.png').writeAsBytesSync([0]);
  Directory('${folder.path}/.git').createSync();
  File('${folder.path}/.git/hidden.md').writeAsStringSync('hidden');
}

void main() {
  test(
    'retains source evidence when a long journey exceeds one-state size',
    () {
      final evidence = jsonEncode({
        'steps': [
          for (var i = 0; i < 64; i++)
            {
              'screen': 'Screen $i',
              'state': 'Ready',
              'quote': 'evidence ' * 160,
            },
        ],
      });
      expect(utf8.encode(evidence).length, greaterThan(65536));
      final doc = QaDocument(
        id: 'journey',
        name: 'Journey',
        source: '<fixture/>',
        updatedAt: '',
        storyEvidence: evidence,
      );
      expect(QaDocument.fromJson(doc.toJson()).storyEvidence, evidence);
    },
  );

  testWidgets(
    'compact folder entry keeps the QA goal and generator accessible',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(560, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: StoryboardSources(IntakeAuthor()))),
      );
      expect(find.byType(DropdownButton<String>), findsNothing);
      expect(find.widgetWithText(ChoiceChip, '기획 + Figma'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '기획 폴더 · AI 자동 매핑'));
      await tester.pumpAndSettle();
      expect(find.text('기획 폴더 선택'), findsOneWidget);
      expect(find.text('AI에 맡길 QA 목표'), findsOneWidget);
      final button = find.widgetWithText(FilledButton, '스토리보드 생성');
      await tester.ensureVisible(button);
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      final choose = find.text('기획 폴더 선택');
      await tester.ensureVisible(choose);
      await tester.tap(choose);
      await tester.pumpAndSettle();
      await tester.tap(find.text('자료 목록 보기'));
      await tester.pumpAndSettle();
      expect(find.text('본문 1개 · 제외 0개'), findsOneWidget);
      expect(find.text('tc/input'), findsOneWidget);
      tester.view.physicalSize = const Size(375, 520);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.descendant(of: find.byType(Dialog), matching: find.byTooltip('닫기')),
      );
      await tester.pumpAndSettle();
      expect(find.text('tc/input'), findsNothing);
      expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'execution target editor commits only saved defaults and restores them on reopen',
    (tester) async {
      final vm = IntakeAuthor();
      await vm.createSession('codex', '');
      await vm.updateSessionInputs({
        'executionPlatform': 'android',
        'executionTarget': 'org.example.old',
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StoryboardSources(
              vm,
              sessionMode: true,
              onGenerateProject: (_, _) async {},
            ),
          ),
        ),
      );
      Future<void> press(Finder action) async {
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        await tester.tap(action);
        await tester.pumpAndSettle();
      }

      final open = find.byKey(const ValueKey('session-execution-options'));
      final target = find.byKey(const ValueKey('session-execution-target'));
      await press(open);
      expect(
        tester.widget<TextField>(target).controller!.text,
        'org.example.old',
      );
      await press(find.text('iOS'));
      await tester.enterText(target, 'org.example.edited');
      await press(find.text('취소'));
      expect(find.text('Android · org.example.old'), findsOneWidget);
      await press(open);
      expect(
        tester.widget<TextField>(target).controller!.text,
        'org.example.old',
      );
      // Windows can deliver the click before a text edit repaints the button.
      final save = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '저장'),
      ).onPressed!;
      await tester.enterText(target, 'org.example.qa');
      save();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      expect(vm.session!.executionPlatform, 'android');
      expect(vm.session!.executionTarget, 'org.example.qa');
      await press(open);
      await tester.enterText(target, '');
      await press(find.text('저장'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(vm.session!.executionTarget, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'folder to mapped storyboard to reviewed and persisted multistep QA',
    (tester) async {
      final folder = Directory.systemTemp.createTempSync('qa-story-sources-');
      final dir = Directory.systemTemp.createTempSync('qa-project-flow-');
      addTearDown(() => folder.deleteSync(recursive: true));
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = WorkspaceFileService(directory: dir),
          ai = ProjectAi(),
          engine = WorkspaceEngine();
      late DesktopWorkspaceViewModel desktop;
      await tester.pumpWidget(
        AppProviders(
          aiService: ai,
          engineService: engine,
          desktopDefaultsService: FakeDefaults(),
          workspaceFileService: file,
          child: Builder(
            builder: (context) {
              desktop = context.read<DesktopWorkspaceViewModel>();
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.runAsync(() async {
        makeSources(folder);
        final sources = await ProjectStorySources.scan(folder.path);
        expect(sources.documents.keys, unorderedEquals([specRef, slideRef]));
        expect(
          sources.documents[slideRef]!.content,
          'Login visible\nHome visible',
        );
        expect(sources.skipped.single, contains('mock.png'));
        final ws = desktop.workspace;
        await ws.initialize();
        expect(await ws.createProject('Flow'), isTrue);
        desktop.contract = {'schema': {}, 'example': {}};
        final vm = StoryboardAuthoring(desktop);
        Future<void> draft() =>
            vm.draftProject(sources, 'Login journey', () => true, (_) {});
        for (final invalid in ['ref', 'quote', 'step']) {
          ai.fault = invalid;
          await expectLater(draft(), throwsFormatException);
          expect((await file.read()).projects.single.storyboard, isNull);
        }
        ai.fault = '';
        await draft();
        final stored = (await file.read()).projects.single.storyboard!;
        expect(stored.states.first.mapping!.reference, specRef);
        expect(
          stored.sourceFor(stored.states.first.options.single).reference,
          slideRef,
        );
        final journey = stored.plan!.journeys.single;
        expect(journey.steps, orderedEquals(stored.states.map((s) => s.key)));
        Future<String> generate() =>
            vm.generateJourney(journey, 'web', 'https://qa.test', () => true);
        await expectLater(generate(), throwsStateError);
        expect(ai.requests, 0);
        await vm.review(vm.board!.states.last, 0, () => true);
        final order = ['start', 'open', 'step2', 'step1', 'end'];
        engine.blueprint = {
          'target': {
            'platform': 'web',
            'launchTargets': {'open': 'https://qa.test'},
          },
          'flow': {
            'entryNode': 'start',
            'nodes': [
              {'id': 'start', 'type': 'start'},
              {
                'id': 'open',
                'type': 'action',
                'action': 'launch',
                'params': {'target': 'open'},
              },
              for (final id in ['step1', 'step2'])
                {'id': id, 'type': 'assertion', 'action': 'assertVisible'},
              {'id': 'end', 'type': 'end'},
            ],
            'edges': [
              for (int i = 1; i < order.length; i++)
                {'from': order[i - 1], 'to': order[i]},
            ],
          },
        };
        await expectLater(generate(), throwsStateError);
        expect((await file.read()).projects.single.documents, isEmpty);
        order.setRange(2, 4, ['step1', 'step2']);
        engine.blueprint['flow']['edges'] = [
          for (int i = 1; i < order.length; i++)
            {'from': order[i - 1], 'to': order[i]},
        ];
        final id = await generate();
        expect(await generate(), id);
        expect(ai.requests, 2);
        final doc = (await file.read()).projects.single.documents.single;
        expect(journey.steps.every(doc.hasStoryboardState), isTrue);
        expect(engine.runs, 0);
      });
    },
  );
}
