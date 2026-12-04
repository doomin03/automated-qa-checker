import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';
import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/qa_app.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('append a design rule to a saved QA from the Windows editor', (
    tester,
  ) async {
    final fixture = await Directory.systemTemp.createTemp('qa-design-author-');
    addTearDown(() => fixture.delete(recursive: true));
    final workspace = WorkspaceFileService(directory: fixture);
    final contract = jsonDecode(
      await rootBundle.loadString('assets/desktop-engine-contract.json'),
    );
    final blueprint = contract['example'];
    blueprint['target']['profile'] = {
      'viewport': {'width': 390, 'height': 844},
      'dpr': 2,
      'browserVersion': '146.0.0.0',
      'os': 'win32',
      'locale': 'ko-KR',
      'colorScheme': 'light',
      'fonts': [],
      'readiness': {'selector': 'submit', 'timeoutMs': 5000},
    };
    const projectId = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    const qaId = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    final source = jsonEncode(blueprint);
    await workspace.write(
      Workspace(
        projects: [
          QaProject(
            id: projectId,
            name: '디자인 검토',
            documents: [
              QaDocument(
                id: qaId,
                name: '로그인 오류',
                source: source,
                storyEvidence: jsonEncode({'screen': '로그인', 'state': '오류'}),
              ),
            ],
          ),
        ],
      ),
    );
    await File('${fixture.path}/metrics.json').writeAsString(
      jsonEncode([
        {
          'id': 'submit-width',
          'selectorId': 'submit',
          'metric': 'bbox.width',
          'expected': 112,
          'tolerance': 1,
        },
      ]),
    );

    final boundary = GlobalKey();
    late DesktopWorkspaceViewModel desktop;
    await tester.pumpWidget(
      AppProviders(
        workspaceFileService: workspace,
        child: Builder(
          builder: (context) {
            desktop = context.read<DesktopWorkspaceViewModel>();
            return RepaintBoundary(key: boundary, child: const QaApp());
          },
        ),
      ),
    );
    Future<void> waitFor(bool Function() ready) async {
      final until = DateTime.now().add(const Duration(seconds: 45));
      while (!ready() && DateTime.now().isBefore(until)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        ready(),
        isTrue,
        reason: desktop.work.design.error ?? desktop.error,
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder item) async {
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    Future<void> captureEditor(String filename) async {
      const repo = String.fromEnvironment('QA_REPO');
      if (repo.isEmpty) return;
      final render =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await render.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final evidence = await Directory('$repo/artifacts/qa-authoring-ux')
          .create(recursive: true);
      await File('${evidence.path}/$filename').writeAsBytes(
        png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      );
    }

    final project = find.byKey(const Key('home-project-$projectId'));
    await waitFor(() => project.evaluate().isNotEmpty);
    await tap(project);
    await tap(
      find.descendant(
        of: find.byKey(const Key('home-qa-$qaId')),
        matching: find.text('열기'),
      ),
    );
    final add = find.text('디자인 기준 추가');
    await waitFor(() => add.evaluate().isNotEmpty && !desktop.busy);
    await tap(add);
    Finder field(String id) => find.byKey(Key('design-$id'));
    final capture = find.widgetWithText(ExpansionTile, '캡처 환경');
    await waitFor(() => capture.evaluate().isNotEmpty);
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(
        of: dialog,
        matching: find.byType(DropdownButton<String>),
      ),
      findsNothing,
    );
    expect(find.text('디자인 시안').hitTestable(), findsOneWidget);
    expect(find.text('구현 화면 캡처').hitTestable(), findsOneWidget);
    expect(find.text('PNG 파일 선택').hitTestable(), findsOneWidget);
    expect(find.text('수치 JSON 선택').hitTestable(), findsOneWidget);
    expect(field('width'), findsNothing);
    expect(field('locale'), findsNothing);
    expect(field('channelTolerance'), findsNothing);
    expect(field('maxDiffRatio'), findsNothing);
    expect(find.text('390 × 844 · 배율 2'), findsOneWidget);
    await captureEditor('design-reference-entry-windows.png');
    await tap(find.text('캡처 환경'));
    expect(tester.widget<TextField>(field('width')).controller!.text, '390');
    expect(tester.widget<TextField>(field('locale')).controller!.text, 'ko-KR');
    await tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, '취소'),
      ),
    );
    expect(desktop.work.source, source);
    await tap(add);
    await waitFor(() => field('id').evaluate().isNotEmpty);
    expect(tester.widget<TextField>(field('screenId')).controller!.text, '로그인');
    expect(tester.widget<TextField>(field('stateId')).controller!.text, '오류');
    for (final entry in {
      'stateId': '인증 오류',
      'sourceLabel': '로그인 폼 시안 v1',
      'rules': 'metrics.json',
    }.entries) {
      await tester.ensureVisible(field(entry.key));
      await tester.enterText(field(entry.key), entry.value);
    }
    await tester.ensureVisible(field('rules'));
    await tester.pumpAndSettle();
    await captureEditor('design-reference-windows.png');
    await tester.ensureVisible(field('root'));
    await tester.enterText(field('root'), fixture.path);
    await tap(find.text('기준을 새 XML에 연결'));
    await waitFor(() => desktop.work.source.contains('design-v1'));
    final reference = desktop
        .work
        .flow
        .blueprint!['flow']['metadata']['presentation']['designBaselines']['design-v1'];
    expect(reference['screenId'], '로그인');
    expect(reference['stateId'], '인증 오류');
    expect(
      desktop.work.flow.nodes.where((node) => node['action'] == 'assertLayout'),
      isNotEmpty,
    );
    expect(
      (await workspace.read()).projects.single.documents.single.source,
      source,
    );
    await tap(find.widgetWithText(TextButton, '저장'));
    await waitFor(() => !desktop.dirty && !desktop.busy);
    final saved = (await workspace.read()).projects.single.documents.single;
    expect(saved.id, qaId);
    expect(saved.source, contains('assertLayout'));
    expect(saved.source, contains('submit-width'));
    expect(desktop.work.run.result, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
