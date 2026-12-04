import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:automated_qa_desktop/app/qa_app.dart';
import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/views/blueprint_workspace.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_diagram.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_inspector.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';

import 'desktop_workspace_test.dart' show WorkspaceEngine, FakeDefaults;
import 'storyboard_authoring_test.dart' show rows, sources, StoryAi;

import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';

class ReadySessionUiAi extends StoryAi {
  @override
  Future<Map<String, dynamic>> generateObject(
    AiSettings settings,
    Directory sessions,
    String prompt,
    Map<String, dynamic> schema,
  ) async => {'ready': true};
}

void main() {
  test(
    'confirmed destinations survive reload, legacy transitions remain unlinked',
    () {
      final board = Storyboard.parse(sources('mockup'), rows('mockup'));
      final first = board.states.first;
      expect(first.nextScreen, isNull);
      final updated = board.connect(first.key, 'Settings').review(first.key, 0);
      expect(
        Storyboard.read(updated.toJson()).states.first.nextScreen,
        'Settings',
      );
      expect(updated.connect(first.key, null).states.first.nextScreen, isNull);
      expect(() => updated.connect(first.key, 'Absent'), throwsFormatException);
      final invalid = rows('mockup')..first['nextScreen'] = 'Absent';
      expect(
        () => Storyboard.parse(sources('mockup'), invalid),
        throwsFormatException,
      );
    },
  );
  testWidgets(
    'project home opens graph, selected state opens its QA blocks and returns to the same state',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final root = Directory.systemTemp.createTempSync('qa-story-ux-');
      addTearDown(() => root.deleteSync(recursive: true));
      final engine = WorkspaceEngine();
      late DesktopWorkspaceViewModel vm;
      final file = WorkspaceFileService(directory: root);
      await tester.pumpWidget(
        AppProviders(
          engineService: engine,
          aiService: ReadySessionUiAi(),
          desktopDefaultsService: FakeDefaults(),
          workspaceFileService: file,
          child: Builder(
            builder: (context) {
              vm = context.read<DesktopWorkspaceViewModel>();
              return const QaApp();
            },
          ),
        ),
      );
      for (var i = 0; i < 150 && !vm.initialized; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(vm.initialized, isTrue);
      final board = Storyboard.parse(sources('mockup'), rows('mockup'));
      final current = board.states[1], ws = vm.workspace;
      final path = File('${root.path}/reference.png');
      final bytes = (await tester.runAsync(() async {
        final picture = ui.PictureRecorder();
        ui.Canvas(picture)
            .drawColor(const ui.Color(0xff3352d1), ui.BlendMode.src);
        final drawing = picture.endRecording(),
            image = await drawing.toImage(32, 16);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        drawing.dispose();
        image.dispose();
        final bytes = data!.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        await path.writeAsBytes(bytes);
        return bytes;
      }))!;
      vm.work.settings.update(
        vm.work.settings.execution.copyWith(referenceRoot: root.path),
      );
      final contract = jsonDecode(
        File('assets/engine-contract.json').readAsStringSync(),
      );
      final input = jsonEncode({
        ...contract['example'] as Map<String, dynamic>,
        'references': [
          {
            'id': 'original-logo',
            'images': [
              {
                'id': 'tile',
                'path': 'reference.png',
                'sha256': sha256.convert(bytes).toString(),
                'region': 'viewport',
                'threshold': {'channelTolerance': 0, 'maxDiffRatio': 0},
              },
            ],
            'measurementRules': [
              {
                'metric': 'bbox.width',
                'expected': 320,
                'tolerance': 1,
                'unit': 'cssPx',
              },
            ],
          },
        ],
      });
      await tester.runAsync(() async {
        expect(await ws.createProject('Checkout', parent: root.path), isTrue);
      });
      await tester.pumpAndSettle();
      expect(find.text('빈 QA 직접 작성'), findsNothing);
      await tester.tap(find.byTooltip('프로젝트 작업'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('빈 QA 직접 작성'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '새 QA'));
      await tester.pumpAndSettle();
      expect(find.text('새 QA 세션'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('create-agent-session')));
      for (
        var i = 0;
        i < 200 &&
            find.byKey(const ValueKey('story-source-mode')).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
      }
      expect(ws.project!.sessions.length, 1);
      final created = ws.project!.sessions.single.id;
      Future<void> mode(String label) async {
        final choice = find.widgetWithText(ChoiceChip, label);
        await tester.ensureVisible(choice);
        await tester.pumpAndSettle();
        await tester.tap(choice);
        await tester.pumpAndSettle();
      }

      await mode('기획 + 디자인 목업');
      final plan = find.byKey(const ValueKey('source-path-plan'));
      final mock = find.byKey(const ValueKey('source-path-mockup'));
      expect(tester.getTopLeft(mock).dy, tester.getTopLeft(plan).dy);
      await tester.enterText(mock, 'design/login.html');
      await mode('기획 + Figma');
      expect(
        find.textContaining('Figma에서 내보낸 텍스트를 아래에 붙여넣으세요'),
        findsOneWidget,
      );
      await mode('기획 + 디자인 목업');
      expect(
        tester.widget<TextField>(mock).controller!.text,
        'design/login.html',
      );
      tester.view.physicalSize = const Size(640, 720);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(mock).dy,
        greaterThan(tester.getBottomLeft(plan).dy),
      );
      final captions = find.text('출처 경로 또는 원본 링크');
      expect(captions, findsNWidgets(2));
      expect(
        tester.getBottomLeft(captions.first).dy,
        lessThan(tester.getTopLeft(plan).dy),
      );
      await tester.ensureVisible(mock);
      await tester.pumpAndSettle();
      expect(mock.hitTestable(), findsOneWidget);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.view.physicalSize = const Size(1440, 900);
      await tester.pumpAndSettle();
      // A native close can arrive before the typing debounce fires.
      await tester.enterText(mock, 'design/final-edit.html');
      List<ui.AppExitResponse>? exitResults;
      Future.wait([
        tester.binding.handleRequestAppExit(),
        tester.binding.handleRequestAppExit(),
      ]).then((value) => exitResults = value);
      for (var i = 0; i < 200 && exitResults == null; i++) {
        await tester.pump(const Duration(milliseconds: 15));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
      }
      expect(exitResults, [ui.AppExitResponse.exit, ui.AppExitResponse.exit]);
      final onDisk = await tester.runAsync(() => file.read());
      expect(
        onDisk!.projects.single.session(created)!.inputs['path-mockup'],
        'design/final-edit.html',
      );
      await tester.tap(find.byTooltip('QA 목록'));
      for (
        var i = 0;
        i < 200 &&
            find.byKey(ValueKey('open-session-$created')).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
      }
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('open-session-$created')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(mock).controller!.text,
        'design/final-edit.html',
      );
      await tester.tap(find.byTooltip('QA 목록'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        expect(
          await ws.saveStoryboard(
            ws.projectId!,
            ws.workspace.revision,
            board
                .connect(board.states.first.key, 'Login')
                .connect(current.key, 'Settings'),
            isCurrent: () => true,
            generated: [
              QaDocument(
                id: 'linked',
                name: 'Login check',
                source: input,
                storyEvidence: jsonEncode({
                  'screen': board.states.first.screen,
                  'state': board.states.first.state,
                  'steps': [
                    for (final state in board.states.take(2))
                      {'screen': state.screen, 'state': state.state},
                  ],
                }),
              ),
              QaDocument(id: 'unrelated', name: 'Other check', source: input),
            ],
          ),
          isTrue,
        );
      });
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('프로젝트 작업'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('스토리보드'));
      await tester.pumpAndSettle();
      expect(find.byType(StoryboardDiagram), findsOneWidget);
      expect(find.byType(StoryboardInspector), findsNothing);
      await tester.tap(
        find.byKey(ValueKey('graph-state-${board.states.first.key}')),
      );
      await tester.pumpAndSettle();
      final next = find.byKey(const ValueKey('story-next'));
      await tester.tap(next);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Login / ${current.state}'));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(current.key)), findsOneWidget);
      expect(find.text('Login check'), findsOneWidget);
      expect(find.text('Other check'), findsNothing);
      await tester.tap(find.text('기대 결과와 근거'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('inline error'), findsOneWidget);
      expect(find.text('design/frame'), findsOneWidget);
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      expect(find.text('inline error'), findsNothing);
      expect(ws.project!.storyboard!.states[1].choice, isNull);
      final generate = find.descendant(
        of: find.byType(StoryboardInspector),
        matching: find.text('디자인 QA 추가'),
      );
      await tester.ensureVisible(generate);
      await tester.tap(generate);
      await tester.pumpAndSettle();
      expect(find.text('이 행의 QA XML 생성'), findsOneWidget);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '디자인 QA'))
            .selected,
        isTrue,
      );
      await tester.enterText(
        find.byKey(const ValueKey('story-qa-request')),
        '작은 화면에서 버튼이 잘 보인다',
      );
      expect(find.text('생성 범위'), findsNothing);
      final dialog = find.byType(AlertDialog);
      expect(
        find.descendant(
          of: dialog,
          matching: find.byType(DropdownButton<String>),
        ),
        findsNothing,
      );
      final platform = find.byKey(const ValueKey('session-target-platform'));
      Future<void> choosePlatform(String label) async {
        final choice = find.descendant(
          of: platform,
          matching: find.text(label),
        );
        await tester.ensureVisible(choice);
        await tester.tap(choice);
        await tester.pumpAndSettle();
      }

      await choosePlatform('Android');
      expect(find.text('앱 식별자'), findsOneWidget);
      await choosePlatform('웹');
      final create = find.descendant(
        of: dialog,
        matching: find.byType(FilledButton),
      );
      await tester.enterText(
        find.byKey(const ValueKey('session-execution-target')),
        'https://qa.test',
      );
      await tester.pumpAndSettle();
      await choosePlatform('iOS');
      await choosePlatform('웹');
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('session-execution-target')),
            )
            .controller!
            .text,
        'https://qa.test',
      );
      expect(tester.widget<FilledButton>(create).onPressed, isNull);
      final option = find.descendant(
        of: dialog,
        matching: find.byKey(const ValueKey('story-review-option-1')),
      );
      final staleReview = tester.widget<TextButton>(option).onPressed!;
      await tester.runAsync(() async {
        expect(
          await ws.saveStoryboard(
            ws.projectId!,
            ws.workspace.revision,
            ws.project!.storyboard!.review(current.key, 0),
            isCurrent: () => true,
          ),
          isTrue,
        );
      });
      staleReview();
      await tester.pumpAndSettle();
      expect(ws.project!.storyboard!.states[1].choice, 0);
      expect(find.textContaining('최신 근거를 확인해 주세요.'), findsOneWidget);
      final evidence = find.descendant(
        of: dialog,
        matching: find.text('근거 검토'),
      );
      await tester.ensureVisible(evidence);
      await tester.tap(evidence);
      await tester.pumpAndSettle();
      final updatedOption = find.byKey(const ValueKey('story-review-option-1'));
      await tester.ensureVisible(updatedOption);
      await tester.pumpAndSettle();
      await tester.tap(updatedOption);
      for (
        var i = 0;
        i < 60 && ws.project!.storyboard!.states[1].choice != 1;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
      }
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(create).onPressed, isNotNull);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('story-qa-request')))
            .controller!
            .text,
        '작은 화면에서 버튼이 잘 보인다',
      );
      expect(ws.project!.storyboard!.states[1].choice, 1);
      expect(ws.project!.storyboard!.states.first.choice, isNull);
      await tester.tap(find.widgetWithText(TextButton, '닫기'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('디자인 기준'));
      await tester.tap(find.text('디자인 기준'));
      await tester.pumpAndSettle();
      expect(find.text('original-logo'), findsOneWidget);
      expect(find.textContaining('320 ± 1'), findsOneWidget);
      Future<void> toggleImage() async {
        await tester.ensureVisible(find.byTooltip('기준 PNG 미리보기'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('기준 PNG 미리보기'));
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          if (find.byType(LinearProgressIndicator).evaluate().isEmpty) break;
        }
        await tester.pumpAndSettle();
      }

      await toggleImage();
      expect(find.text('32 × 16 px'), findsOneWidget);
      await tester.ensureVisible(find.text('기준 PNG 확대'));
      await tester.tap(find.text('기준 PNG 확대'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('확대 보기 닫기'), findsOneWidget);
      await tester.tap(find.byTooltip('확대 보기 닫기'));
      await tester.pumpAndSettle();
      expect(find.text('32 × 16 px'), findsOneWidget);
      await toggleImage();
      await tester.runAsync(() => path.writeAsBytes([...bytes, 0]));
      await toggleImage();
      expect(find.textContaining('해시가 다릅니다'), findsOneWidget);
      await toggleImage();
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      final linked = find.byKey(const ValueKey('story-open-qa-linked'));
      await tester.ensureVisible(linked);
      await tester.pumpAndSettle();
      await tester.tap(linked);
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
      }
      await tester.pumpAndSettle();
      expect(ws.qaId, 'linked');
      expect(find.byType(BlueprintWorkspace), findsOneWidget);
      expect(find.byKey(const Key('blueprint-node-start')), findsOneWidget);
      expect(find.byKey(const Key('blueprint-node-submit')), findsOneWidget);
      expect(vm.work.run.result, isNull);
      await tester.tap(find.text('스토리보드'));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(current.key)), findsOneWidget);
      expect(find.text('Login check'), findsOneWidget);
      tester.view.physicalSize = const Size(640, 720);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      await tester.pumpAndSettle();
      expect(find.byType(StoryboardDiagram), findsNothing);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(board.states.last.key)), findsOneWidget);
      expect(find.text('보드로 돌아가기'), findsOneWidget);
      await tester.tap(find.byTooltip('전체 흐름 보기'));
      await tester.pumpAndSettle();
      expect(find.byType(StoryboardDiagram), findsOneWidget);
      expect(find.byType(StoryboardInspector), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('QA 목록'));
      await tester.pumpAndSettle();
      expect(ws.qa, isNull);
    },
  );
}
