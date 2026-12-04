import 'dart:io';
import 'dart:ui' as ui;

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/qa_app.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('open functional QA for a single row and choose batch scope', (
    tester,
  ) async {
    final fixture = await Directory.systemTemp.createTemp('qa-story-controls-');
    addTearDown(() => fixture.delete(recursive: true));
    final workspace = WorkspaceFileService(directory: fixture);
    const rows = [
      ('로그인', '이메일 오류', '잘못된 이메일을 입력하고 로그인 버튼을 누른다.', '이메일 아래에 오류 메시지가 표시된다.'),
      ('로그인', '비밀번호 오류', '틀린 비밀번호로 로그인한다.', '비밀번호를 다시 입력하라는 안내가 표시된다.'),
      ('홈', '초기 화면', '올바른 계정으로 로그인한다.', '홈 화면에 계정 이름이 표시된다.'),
    ];
    final board = Storyboard.parse(
      [
        StorySource(
          'plan',
          'docs/login.md',
          rows.map((row) => row.$4).join('\n'),
        ),
        StorySource('mockup', 'design/login.html', '이메일 입력과 비밀번호 입력'),
      ],
      [
        for (final row in rows)
          {
            'screen': row.$1,
            'state': row.$2,
            'transition': row.$3,
            'options': [
              {'role': 'plan', 'quote': row.$4, 'expected': row.$4},
            ],
            'choice': 0,
          },
      ],
      saved: true,
    );
    const projectId = 'cccccccccccccccccccccccccccccccc';
    await workspace.write(
      Workspace(
        projects: [
          QaProject(id: projectId, name: '로그인 플로우', storyboard: board),
        ],
      ),
    );
    final boundary = GlobalKey();
    await tester.pumpWidget(
      AppProviders(
        workspaceFileService: workspace,
        child: RepaintBoundary(key: boundary, child: const QaApp()),
      ),
    );
    Future<void> tap(Finder item) async {
      final until = DateTime.now().add(const Duration(seconds: 30));
      while (item.evaluate().isEmpty && DateTime.now().isBefore(until)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(item, findsOneWidget);
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    final dialog = find.byType(AlertDialog);
    Finder inside(Finder child) => find.descendant(of: dialog, matching: child);
    final rowSelector = inside(find.widgetWithText(OutlinedButton, '기준 행 선택'));
    final platform = inside(
      find.byKey(const ValueKey('session-target-platform')),
    );
    await tap(find.byKey(const Key('home-project-$projectId')));
    await tap(find.text('스토리보드'));
    await tap(find.byKey(ValueKey('graph-state-${board.states.first.key}')));
    await tap(find.text('기능 QA 추가'));
    expect(inside(find.text('이 행의 QA XML 생성')), findsOneWidget);
    expect(rowSelector, findsNothing);
    expect(inside(find.byType(ExpansionTile)), findsNothing);
    expect(inside(find.text('근거 검토')), findsOneWidget);
    expect(inside(find.byType(DropdownButton<String>)), findsNothing);
    expect(inside(find.text('생성 범위')), findsNothing);
    expect(
      tester
          .widget<ChoiceChip>(inside(find.widgetWithText(ChoiceChip, '기능 QA')))
          .selected,
      isTrue,
    );
    await tap(find.descendant(of: platform, matching: find.text('Android')));
    expect(inside(find.text('앱 식별자')), findsOneWidget);
    await tester.enterText(
      inside(find.byKey(const ValueKey('session-execution-target'))),
      'com.example.login',
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            inside(find.widgetWithText(FilledButton, 'QA XML 생성')),
          )
          .onPressed,
      isNotNull,
    );
    const repo = String.fromEnvironment('QA_REPO');
    if (repo.isNotEmpty) {
      final evidence = await Directory('$repo/artifacts/qa-authoring-ux')
          .create(recursive: true);
      final render =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await render.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await File('${evidence.path}/storyboard-functional-windows.png')
          .writeAsBytes(
            png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
          );
    }
    await tap(inside(find.text('닫기')));
    await tap(find.byTooltip('스토리보드 추가 작업'));
    await tap(find.text('범위별 QA 생성…'));
    expect(inside(find.text('범위별 QA XML 생성')), findsOneWidget);
    expect(rowSelector, findsOneWidget);
    expect(inside(find.byType(DropdownButton<String>)), findsNothing);
    expect(inside(find.byType(DropdownButton<int>)), findsNothing);
    await tap(rowSelector);
    await tap(find.widgetWithText(ListTile, '로그인 · 비밀번호 오류'));
    for (final (label, count) in [('현재 상태', 1), ('현재 화면', 2), ('전체 프로젝트', 3)]) {
      await tap(inside(find.text(label)));
      expect(
        inside(find.textContaining(RegExp(r'^(로그인|홈) / .+ · '))),
        findsNWidgets(count),
      );
    }
    final scope = tester.widget<SegmentedButton<StoryScope>>(
      inside(find.byType(SegmentedButton<StoryScope>)),
    );
    expect(scope.selected, {StoryScope.project});
    await tap(inside(find.text('닫기')));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
