import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:automated_qa_desktop/app/workbench/views/project_folder_dialog.dart';
import 'package:automated_qa_desktop/app/workbench/views/workbench_style.dart';

void main() {
  testWidgets(
    'project location preview follows folder input and survives compact layout',
    (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ProjectFolderDialog(defaultParent: 'C:/Documents'),
          ),
        ),
      );
      final input = find.byKey(const Key('project-parent-path'));
      await tester.enterText(input, 'C:/앱/결제/');
      await tester.pump();
      expect(find.text('C:/앱/결제/AutomatedQA'), findsOneWidget);
      expect(find.textContaining('qa 폴더는 첫 QA를 저장할 때'), findsOneWidget);
      await tester.tap(find.text('확인'));
      await tester.pump();
      expect(find.text('프로젝트 이름과 저장할 폴더를 확인하세요.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'run result summary and footer preserve intermediate and unfamiliar engine outcomes',
    (tester) async {
      for (final pair in [
        ('checking_result', '실행 결과 확인 중'),
        ('cancelled_before_start', '실행 시작 전 취소됨'),
        ('unknown_outcome', 'unknown_outcome'),
      ]) {
        await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: WorkbenchRunStatus(pair.$1))),
        );
        expect(find.text(pair.$2), findsOneWidget);
        expect(find.text('실행 전'), findsNothing);
      }
    },
  );
}
