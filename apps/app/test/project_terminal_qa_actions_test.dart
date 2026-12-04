import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/xml_block_workbench_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/views/project_folder_dialog.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/view_models/project_agent_sessions.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/repositories/live_document_repository.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/run_review/models/engine_execution.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show WorkspaceEngine, FakeDefaults;

class _FixtureEngine extends WorkspaceEngine {
  Completer<void>? validation;
  bool waiting = false;
  @override
  Future<PreparedScenario> prepare(
    EngineSettings settings,
    String source,
  ) async {
    if (validation case final pending?) {
      waiting = true;
      await pending.future;
      waiting = false;
    }
    final scenario = await super.prepare(settings, source);
    scenario.plan['blueprintSnapshotHash'] = sha256
        .convert(utf8.encode(source))
        .toString();
    return scenario;
  }
}

void main() {
  testWidgets(
    'project terminal imports a saved draft, runs on click, reports results and blocks dirty edits',
    (tester) async {
      final files = Directory.systemTemp.createTempSync(
        'qa-terminal-controls-',
      );
      addTearDown(() async {
        for (var retry = 0; ; retry++) {
          try {
            await files.delete(recursive: true);
            return;
          } on FileSystemException {
            if (retry == 8) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
        }
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1050, 750);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final out = Platform.environment['QA_TERMINAL_QA_SCREENSHOTS'];
      if (out != null && Platform.isWindows) {
        final fonts = '${Platform.environment["SystemRoot"]}/Fonts';
        for (final (family, path) in [
          ('TerminalReview', '$fonts/malgun.ttf'),
          ('monospace', '$fonts/consola.ttf'),
          (
            'MaterialIcons',
            'build/unit_test_assets/fonts/MaterialIcons-Regular.otf',
          ),
        ]) {
          final font = File(path).readAsBytesSync();
          await tester.runAsync(
            () => (FontLoader(
              family,
            )..addFont(Future.value(ByteData.sublistView(font)))).load(),
          );
        }
      }
      final engine = _FixtureEngine();
      final live = LiveDocumentRepository(engine);
      addTearDown(live.dispose);
      late DesktopWorkspaceViewModel vm;
      late XmlBlockWorkbenchViewModel blocks;
      late ProjectAgentSessions sessions;
      final boundary = GlobalKey();
      await tester.pumpWidget(
        AppProviders(
          engineService: engine,
          liveDocuments: live,
          desktopDefaultsService: FakeDefaults(),
          workspaceFileService: WorkspaceFileService(directory: files),
          child: RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData.dark(useMaterial3: true).copyWith(
                textTheme: ThemeData.dark().textTheme.apply(
                  fontFamily: out == null ? null : 'TerminalReview',
                ),
              ),
              home: Builder(
                builder: (context) {
                  vm = context.read<DesktopWorkspaceViewModel>();
                  blocks = context.read<XmlBlockWorkbenchViewModel>();
                  sessions = context.read<ProjectAgentSessions>();
                  return Scaffold(
                    body: TextButton(
                      onPressed: () =>
                          openProjectAgentTerminal(context, vm.workspace),
                      child: const Text('프로젝트 터미널 열기'),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      Future<void> until(bool Function() ready) async {
        for (var i = 0; i < 160 && !ready(); i++) {
          await tester.pump(const Duration(milliseconds: 40));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)),
          );
        }
        expect(
          ready(),
          true,
          reason:
              'QA ${vm.workspace.qa?.name}; run ${vm.work.run.status}; workspace ${vm.workspace.error}; blocks ${blocks.error}',
        );
      }

      Future<void> capture(String name) async {
        if (out == null) return;
        final image = await tester.runAsync(
          () =>
              (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(),
        );
        final bytes = await tester.runAsync(
          () => image!.toByteData(format: ui.ImageByteFormat.png),
        );
        image!.dispose();
        final file = File('$out/$name.png');
        file.parent.createSync(recursive: true);
        file.writeAsBytesSync(bytes!.buffer.asUint8List());
      }

      unawaited(vm.initialize());
      await until(() => vm.initialized);
      await tester.runAsync(
        () => vm.createProject('학습 앱 QA', parent: files.path),
      );
      final id = vm.workspace.projectId!,
          path = vm.workspace.repository.projectPath(id)!;
      final session = sessions.forProject(id, path);
      // A deterministic transcript exercises the product renderer without a model or device.
      session.service.state = 'running';
      session.providerId = 'codex';
      session.terminal.write(
        '\x1b[36m›\x1b[0m QA fixture workspace\r\n\r\n    drafts/Lesson.json\r\n\r\n',
      );
      engine.blueprint = vm.contract!['example'];
      final draft = File('$path/drafts/Lesson.json');
      draft.parent.createSync(recursive: true);
      draft.writeAsStringSync(jsonEncode(engine.blueprint));
      await tester.tap(find.text('프로젝트 터미널 열기'));
      await until(() => find.text('작성한 QA 가져오기').evaluate().isNotEmpty);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('project-agent-run-qa')))
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('작성한 QA 가져오기'));
      await until(() => find.text('Lesson.json').evaluate().isNotEmpty);
      await tester.tap(find.text('Lesson.json'));
      await until(
        () =>
            vm.workspace.qa?.name == 'Lesson' &&
            !blocks.busy &&
            !blocks.dirty &&
            !blocks.enabled,
      );
      await tester.pumpAndSettle();
      expect(engine.runs, 0);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('project-agent-run-qa')))
            .onPressed,
        isNotNull,
      );
      engine.finishRun = Completer<void>();
      await tester.tap(find.text('검증·실행'));
      await until(() => engine.runs == 1);
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('project-agent-run-qa')))
            .onPressed,
        isNull,
      );
      engine.finishRun!.complete();
      await until(() => find.text('통과').evaluate().isNotEmpty);
      await until(() => !vm.busy && vm.workspace.qa?.lastRun != null);
      await tester.pumpAndSettle();
      await capture('project-terminal-qa-wide');
      tester.view.physicalSize = const Size(430, 520);
      await tester.pumpAndSettle();
      await capture('project-terminal-qa-compact');
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('project-agent-request')), findsNothing);
      expect(find.byKey(const Key('project-agent-pty')), findsOneWidget);
      vm.work.editor.edit('unsaved source');
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('project-agent-run-qa')))
            .onPressed,
        isNull,
      );
      expect(engine.runs, 1);
      vm.work.editor.edit(vm.workspace.qa!.source);
      await tester.pump();
      engine.validation = Completer<void>();
      await tester.tap(find.text('검증·실행'));
      await until(() => engine.waiting);
      vm.workspace.select(id, null);
      engine.validation!.complete();
      await until(() => !vm.busy);
      await tester.pump();
      expect(
        engine.runs,
        1,
        reason: 'Changing the selection during validation must not execute either document.',
      );
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      session.service.state = 'closed';
      await tester.pumpWidget(const SizedBox());
    },
  );
}
