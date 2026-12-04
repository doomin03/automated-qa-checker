import 'dart:io';
import 'dart:ui' as ui;

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/qa_app.dart';
import 'package:automated_qa_desktop/app/workbench/views/storyboard_sources.dart';
import 'package:automated_qa_desktop/core/authoring_profile.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'open a saved TC and edit its target without expanding any section',
    (tester) async {
      final folder = await Directory.systemTemp.createTemp('qa-intake-ui-');
      addTearDown(() => folder.delete(recursive: true));
      const projectId = 'cccccccccccccccccccccccccccccccc';
      const sessionId = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
      const originalTc =
          'TC-01  학습 시작\n절차  첫 화면에서 학습 시작을 누른다.\n기대 결과  오늘의 학습 화면이 열린다.';
      final workspace = WorkspaceFileService(directory: folder);
      await workspace.write(
        Workspace(
          projects: [
            QaProject(
              id: projectId,
              name: '학습 앱 QA',
              sessions: [
                QaAuthoringSession(
                  id: sessionId,
                  number: 1,
                  createdAt: '2026-12-04T00:00:00Z',
                  profile: const AuthoringProfile('codex', ''),
                  inputs: const {
                    'tc': {'pasting': true, 'text': originalTc},
                  },
                ),
              ],
            ),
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
        final deadline = DateTime.now().add(const Duration(seconds: 20));
        while (item.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(item, findsOneWidget);
        await tester.ensureVisible(item);
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('home-project-$projectId')));
      await tap(find.byKey(const ValueKey('open-session-$sessionId')));
      final intake = find.byType(StoryboardSources);
      expect(
        find.descendant(of: intake, matching: find.byType(ExpansionTile)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: intake,
          matching: find.byType(DropdownButton<String>),
        ),
        findsNothing,
      );
      expect(find.text(originalTc), findsOneWidget);
      expect(find.text('TC 파일 선택'), findsOneWidget);

      const repo = String.fromEnvironment('QA_REPO');
      if (repo.isNotEmpty) {
        final render =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final image = await render.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        final output = await Directory('$repo/artifacts/qa-authoring-ux')
            .create(recursive: true);
        await File('${output.path}/qa-session-inputs-windows.png').writeAsBytes(
          bytes!.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
      }

      await tap(find.byKey(const ValueKey('session-execution-options')));
      final dialog = find.byType(AlertDialog);
      await tap(find.descendant(of: dialog, matching: find.text('Android')));
      final field = find.byKey(const ValueKey('session-execution-target'));
      await tester.enterText(field, 'org.example.learning');
      await tap(find.descendant(of: dialog, matching: find.text('취소')));
      await tap(find.byKey(const ValueKey('session-execution-options')));
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      await tap(find.descendant(of: dialog, matching: find.text('Android')));
      await tester.enterText(field, 'org.example.learning');
      await tap(find.descendant(of: dialog, matching: find.text('저장')));
      expect(find.text(originalTc), findsOneWidget);
      await tap(find.byKey(const ValueKey('session-execution-options')));
      expect(
        tester.widget<TextField>(field).controller!.text,
        'org.example.learning',
      );
      await tap(find.descendant(of: dialog, matching: find.text('취소')));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
