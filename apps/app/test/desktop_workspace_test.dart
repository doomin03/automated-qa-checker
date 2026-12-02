import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/qa_app.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/xml_block_workbench_view_model.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/desktop_defaults_service.dart';
import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/ai_authoring/services/ai_cli_service.dart';
import 'package:automated_qa_desktop/features/run_review/models/engine_execution.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/repositories/live_document_repository.dart';

import 'engine_bridge_test.dart' show IncompleteService;

// This coordinator test validates explicitly. Automatic file preview has its
// own integration/VM tests; never launch real filesystem/CLI IO in fake time.
class ManualValidationFixture extends IncompleteService {
  @override
  Future<PreparedScenario> prepare(
    EngineSettings settings,
    String source,
  ) async => throw const EngineException('manual validation fixture');
}

class FakeDefaults extends DesktopDefaultsService {
  @override
  Future<Map<String, String>> load() async => {
    'nodePath': 'node',
    'cliPath': 'cli',
    'reportRoot': 'reports',
  };
}

class FakeAuthor implements AiCliService {
  Completer<AiAnswer>? pending;
  Completer<void>? started;
  Map<String, dynamic>? payload;
  int requests = 0, disposals = 0;
  @override
  Future<String> diagnose(AiSettings settings) async => 'fixture';
  @override
  Future<AiAnswer> generate(
    AiSettings settings,
    Directory sessions,
    String prompt,
    void Function(String) progress,
  ) {
    requests++;
    payload = jsonDecode(prompt) as Map<String, dynamic>;
    started?.complete();
    return pending!.future;
  }

  @override
  Future<void> cancel() async {}
  @override
  void dispose() {
    disposals++;
  }
}

class WorkspaceEngine extends IncompleteService {
  late Map<String, dynamic> blueprint;
  Completer<void>? finishRun;
  @override
  Future<PreparedScenario> prepare(
    EngineSettings settings,
    String source,
  ) async {
    if (source == '<invalid />') {
      throw const EngineException('INVALID_DOCUMENT fixture');
    }
    return PreparedScenario(
      settings: settings,
      inputPath: 'fixture',
      reportRoot: settings.reportRoot,
      plan: {
        'blueprint': source.startsWith('{') ? jsonDecode(source) : blueprint,
        'blueprintSnapshotHash': source,
        'nodeOrder': ['start', 'end'],
        'requiredActions': [],
      },
    );
  }

  @override
  Future<String> exportXml(EngineSettings settings, String source) async =>
      '<blueprint />';
  @override
  Stream<EngineUpdate> run(PreparedScenario scenario) async* {
    runs++;
    await finishRun?.future;
    yield EngineUpdate(event: {'type': 'run.started'});
    yield EngineUpdate(
      reportDirectory: scenario.reportRoot,
      result: {
        'runId': 'fixture-run',
        'attempt': 1,
        'outcome': 'passed',
        'unvisitedNodes': [],
        'artifacts': [],
      },
    );
  }
}

void main() {
  testWidgets(
    'new workspace navigation, prompt dirty, Flow identity, AI stale/apply/undo and result ownership',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('qa-ui-workspace-');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final engine = WorkspaceEngine();
      final preview = LiveDocumentRepository(ManualValidationFixture());
      addTearDown(preview.dispose);
      final ai = FakeAuthor();
      Future<void> waitFor(bool Function() ready) async {
        for (var i = 0; i < 150 && !ready(); i++) {
          await tester.pump(const Duration(milliseconds: 30));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        expect(ready(), isTrue);
      }

      late DesktopWorkspaceViewModel vm;
      late XmlBlockWorkbenchViewModel blocks;
      await tester.pumpWidget(
        AppProviders(
          engineService: engine,
          liveDocuments: preview,
          aiService: ai,
          workspaceFileService: WorkspaceFileService(directory: dir),
          desktopDefaultsService: FakeDefaults(),
          child: Builder(
            builder: (context) {
              vm = context.read<DesktopWorkspaceViewModel>();
              blocks = context.read<XmlBlockWorkbenchViewModel>();
              return const QaApp();
            },
          ),
        ),
      );
      for (var i = 0; i < 100 && !vm.initialized; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(vm.initialized, isTrue);
      debugPrint('workspace test: initialized');
      await tester.pumpAndSettle();
      expect(find.text('새 프로젝트'), findsOneWidget);
      await tester.tap(find.text('새 프로젝트'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('workspace-dialog-input')),
        'Project',
      );
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      await tester.pumpAndSettle();
      await waitFor(() => vm.workspace.project != null && !vm.workspace.busy);
      debugPrint('workspace test: project created');
      await tester.runAsync(() => vm.createQa('A'));
      await waitFor(() => !blocks.busy);
      blocks.setEnabled(false);
      await tester.pumpAndSettle();
      debugPrint('workspace test: QA created');
      engine.blueprint = vm.contract!['example'];
      final qaA = vm.workspace.qaId!;
      await vm.validate();
      await tester.pumpAndSettle();
      debugPrint('workspace test: validated');
      vm.work.flow.move('start', 400, 200);
      expect(vm.dirty, isTrue);
      await tester.runAsync(() => vm.save());
      await tester.pumpAndSettle();
      expect(
        vm.work.flow.blueprint,
        isNotNull,
        reason: 'save notify must not clear graph',
      );
      await tester.runAsync(() => vm.createQa('B'));
      await waitFor(() => !blocks.busy);
      blocks.setEnabled(false);
      await tester.pumpAndSettle();
      expect(vm.work.flow.blueprint, isNull);
      vm.work.applyFlow();
      expect(vm.work.source, vm.workspace.qa!.source);
      vm.workspace.editInstructions('shared instructions');
      expect(vm.dirty, isTrue);
      await tester.runAsync(() => vm.save());
      await tester.pumpAndSettle();
      vm.select(vm.workspace.projectId, qaA);
      await waitFor(() => !blocks.busy);
      blocks.setEnabled(false);
      await tester.pumpAndSettle();
      const valid = AiAnswer('candidate', '<candidate />', 'fixture');
      Future<void> generate(
        AiAnswer answer, {
        void Function()? whilePending,
      }) async {
        await tester.runAsync(() async {
          ai.pending = Completer<AiAnswer>();
          ai.started = Completer<void>();
          final request = vm.generate();
          await ai.started!.future.timeout(const Duration(seconds: 5));
          whilePending?.call();
          ai.pending!.complete(answer);
          await request;
        });
      }

      vm.ai.editRequest('add screenshot');
      final original = vm.work.source;
      await generate(
        valid,
        whilePending: () {
          vm.work.editor.edit('$original ');
          vm.work.editor.edit(original);
        },
      );
      await tester.pumpAndSettle();
      expect(vm.ai.status, 'stale');
      expect(vm.applyProposal(), isFalse);
      expect(engine.runs, 0);
      for (final scope in AiScope.values) {
        vm.selectNode('start');
        vm.ai.setScope(scope);
        await generate(valid);
        await tester.pumpAndSettle();
        expect(vm.ai.status, 'review');
        expect(ai.payload!['scope'], scope.name);
        expect(ai.payload!['selectedNodeId'], 'start');
        expect(ai.payload!['originalXml'], isNotEmpty);
        expect(ai.payload!['projectGuideFiles'], contains('QA-XML.md'));
        expect(ai.payload!['projectGuideFiles'], contains('PROJECT.md'));
        vm.ai.dismiss();
        expect(vm.work.source, original);
        expect(engine.runs, 0);
      }
      await generate(const AiAnswer('invalid', '<invalid />', 'fixture'));
      expect(vm.ai.status, 'failed');
      expect(vm.ai.proposal, isNull);
      for (final mutate in <void Function()>[
        () => vm.selectNode('end'),
        () => vm.ai.editRequest('changed request'),
        () => vm.workspace.editPrompt('changed persistent prompt'),
      ]) {
        vm.ai.setScope(AiScope.whole);
        vm.selectNode('start');
        await generate(valid, whilePending: mutate);
        expect(vm.ai.status, 'stale');
        expect(vm.applyProposal(), isFalse);
      }
      await generate(valid);
      await tester.pumpAndSettle();
      expect(vm.ai.status, 'review');
      expect(vm.applyProposal(), isTrue);
      expect(engine.runs, 0);
      vm.work.editor.edit('<later />');
      expect(vm.canUndoAi, isFalse);
      vm.undoAi();
      expect(vm.work.source, '<later />');
      await vm.validate();
      await tester.runAsync(() async {
        final gate = engine.finishRun = Completer<void>();
        final run = vm.execute();
        vm.select(
          vm.workspace.projectId,
          vm.workspace.project!.documents.last.id,
        );
        expect(vm.workspace.qaId, qaA);
        gate.complete();
        await run;
      });
      await tester.pumpAndSettle();
      blocks.compiledHash = vm.resultSnapshot;
      blocks.sourceMap = {
        'node': {'instanceId': 'instance_1', 'sourceFile': 'source.xml'},
      };
      blocks.captureRunMap();
      blocks.finishRunMap();
      expect(blocks.currentRunMapping('node')?['sourceFile'], 'source.xml');
      blocks.mappedRunId = 'previous-composition-run';
      expect(
        blocks.currentRunMapping('node'),
        isNull,
        reason: 'a later direct run must not display the earlier composition file or focus button',
      );
      final owner = vm.resultOwner;
      final completed = vm.work.run.result!;
      expect(vm.jiraHandoff(completed), isNotNull);
      expect(vm.workspace.qa!.lastRun!.runId, completed['runId']);
      vm.select(vm.workspace.projectId, qaA);
      expect(vm.work.run.result, same(completed));
      expect(vm.resultOwner, owner);
      expect(vm.work.run.events, isNotEmpty);
      vm.select(
        vm.workspace.projectId,
        vm.workspace.project!.documents.last.id,
      );
      await waitFor(() => !blocks.busy);
      blocks.setEnabled(false);
      await vm.execute();
      expect(
        vm.ai.request,
        isEmpty,
        reason: 'one-off request must not leak across QAs',
      );
      expect(vm.resultOwner, isNull);
      expect(vm.resultSnapshot, isNull);
      expect(vm.jiraHandoff(completed), isNull);
      expect(vm.work.run.result, isNull);
      expect(vm.work.run.reportDirectory, isNull);
      expect(vm.work.run.plan, isNull);
      expect(vm.work.run.events, isEmpty);
      expect(vm.work.run.images, isEmpty);
      expect(vm.work.run.checks, isEmpty);
      expect(vm.work.run.status, 'not_started');
      final history = vm.workspace.project!.documents
          .firstWhere((q) => q.id == qaA)
          .lastRun!;
      expect(history.runId, completed['runId']);
      expect(history.reportDirectory, isNotEmpty);
      expect(vm.workspace.qa!.lastRun, isNull);
      expect(engine.runs, 1);
      await vm.validate();
      await tester.runAsync(vm.execute);
      expect(vm.work.run.result, isNotNull);
      await tester.runAsync(() => vm.createQa('New QA'));
      await waitFor(() => !blocks.busy);
      blocks.setEnabled(false);
      expect(vm.work.run.result, isNull);
      expect(vm.resultOwner, isNull);
      expect(vm.work.run.events, isEmpty);
      tester.view.physicalSize = const Size(1024, 768);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      expect(ai.disposals, 0, reason: 'borrowed dependency');
    },
  );
}
