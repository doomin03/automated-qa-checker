import 'package:automated_qa_desktop/app/workbench/views/storyboard_execution_target.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_source_inventory.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/storyboard.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/project_story_sources.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'web and app target drafts survive platform changes in a narrow dialog',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(340, 650);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      (String, String)? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  saved = await showDialog<(String, String)>(
                    context: context,
                    builder: (_) => const JourneyTargetDialog.editDefault(
                      'web',
                      'https://sample.test',
                    ),
                  );
                },
                child: const Text('실행 대상 설정'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String value) async {
        final finder = find.text(value);
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap('실행 대상 설정');
      final target = find.byKey(const ValueKey('session-execution-target'));
      String value() => tester.widget<TextField>(target).controller!.text;
      await tap('Android');
      expect(value(), isEmpty);
      await tester.enterText(target, 'sample.mobile');
      await tap('iOS');
      expect(value(), isEmpty);
      await tap('웹');
      expect(value(), 'https://sample.test');
      await tap('Android');
      expect(value(), 'sample.mobile');
      await tap('저장');
      expect(saved, ('android', 'sample.mobile'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'source inventory searches paths without exposing the document body',
    (tester) async {
      final sources = ProjectStorySources(
        'project',
        {'docs/check.md': StorySource('document', 'docs/check.md', '본문 확인용')},
        ['old.png · 미지원 확장자'],
        roots: ['project/docs'],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showStorySourceInventory(context, sources),
                child: const Text('자료 열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('자료 열기'));
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      await tester.enterText(field, 'CHECK');
      await tester.pump();
      expect(find.text('docs/check.md'), findsOneWidget);
      expect(find.textContaining('미지원 확장자'), findsNothing);
      await tester.enterText(field, '본문 확인용');
      await tester.pump();
      expect(find.text('일치하는 자료가 없습니다.'), findsOneWidget);
      await tester.tap(find.byTooltip('검색 지우기'));
      await tester.pump();
      expect(find.text('old.png · 미지원 확장자'), findsOneWidget);
      expect(find.text('탐색 폴더 · 1개'), findsOneWidget);
    },
  );
}
