import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/terminal_workbench_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/xml_block_workbench_view_model.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/repositories/live_document_repository.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/desktop_defaults_service.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/engine_cli_service.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/android_inspector_view_model.dart';
import 'package:automated_qa_desktop/features/scenario_editor/repositories/blueprint_catalog.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

Future<Map<String, dynamic>> asset(String name) async =>
    jsonDecode(await File('assets/$name.json').readAsString())
        as Map<String, dynamic>;

// Read the same installed assets from disk in the real-I/O test zone.
class _Contracts extends BlueprintCatalog {
  @override
  Future<Map<String, dynamic>> load() => asset('desktop-engine-contract');
  @override
  Future<Map<String, dynamic>> authoring() =>
      asset('desktop-authoring-contract');
  @override
  Future<Map<String, dynamic>> runtime() => asset('desktop-engine-runtime');
}

class _Defaults extends DesktopDefaultsService {
  _Defaults(this.reportRoot);
  final String reportRoot;
  @override
  Future<Map<String, String>> load() async {
    final receipt = await asset('desktop-installation');
    return {
      'nodePath': receipt['nodePath'] as String,
      'cliPath': receipt['cliPath'] as String,
      'reportRoot': reportRoot,
    };
  }
}

void main() {
  final serial = Platform.environment['QA_ANDROID_PTY_SERIAL'];
  testWidgets(
    'Android inspector QA revisions written by the editor PTY detect an assertion regression',
    (tester) async {
      final repo = Directory.current.parent.parent;
      final parent = Directory('${repo.path}/artifacts/android-editor-terminal')
        ..createSync(recursive: true);
      final run = parent.createTempSync('run-');
      final engine = LocalEngineCliService(
        loadManifest: () => asset('desktop-engine-runtime'),
      );
      final documents = LiveDocumentRepository(
        LocalEngineCliService(
          loadManifest: () => asset('desktop-engine-runtime'),
        ),
      );
      addTearDown(engine.dispose);
      addTearDown(documents.dispose);
      late DesktopWorkspaceViewModel desktop;
      late TerminalWorkbenchViewModel terminals;
      late XmlBlockWorkbenchViewModel blocks;
      await tester.pumpWidget(
        AppProviders(
          blueprintCatalog: _Contracts(),
          desktopDefaultsService: _Defaults('${run.path}/reports'),
          workspaceFileService: WorkspaceFileService(
            directory: Directory('${run.path}/workspace'),
          ),
          engineService: engine,
          liveDocuments: documents,
          child: Builder(
            builder: (context) {
              desktop = context.read<DesktopWorkspaceViewModel>();
              terminals = context.read<TerminalWorkbenchViewModel>();
              blocks = context.read<XmlBlockWorkbenchViewModel>();
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      final finished = await tester.runAsync(() async {
        await desktop.initialize();
        expect(desktop.error, isNull);
        await desktop.createProject(
          'Android terminal review',
          parent: run.path,
        );
        final project = desktop.workspace;
        final inspector = AndroidInspectorViewModel(
          AndroidInspectorService(),
          project.repository,
          project.projectId!,
        );
        try {
          await inspector.refresh();
          inspector.chooseDevice(serial);
          await inspector.identify();
          expect(
            inspector.package,
            'com.android.settings',
            reason: inspector.error,
          );
          await inspector.inspect();
          const selector = (
            strategy: AndroidSelectorStrategy.id,
            value: 'com.android.settings:id/search_action_bar_title',
          );
          expect(inspector.screen!.selectors, contains(selector));
          inspector.select(selector);
          inspector.setExpected('Initial draft label');
          await inspector.create(
            (name, source, config) =>
                desktop.createQaFromSource(name, source, appiumConfig: config),
          );
          expect(inspector.error, isNull);
          final loadDeadline = DateTime.now().add(const Duration(seconds: 15));
          while (blocks.busy && DateTime.now().isBefore(loadDeadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          expect(blocks.busy, isFalse);
          blocks.setEnabled(false);
          final profile = await terminals.inspect('powershell');
          expect(profile.available, isTrue);
          await terminals.add(profile, writer: true);
          final writer = terminals.selected;
          final pid = writer.service.pid;
          expect(pid, greaterThan(0), reason: writer.error);
          final qa = project.qa!.id;
          final revisions = <Map<String, dynamic>>[];
          final snapshots = <String, String>{};
          for (final (before, after, outcome) in [
            ('Initial draft label', 'Search settings', 'passed'),
            ('Search settings', 'Wrong screen label', 'failed'),
          ]) {
            final approved = desktop.work.source.replaceAll(before, after);
            expect(approved, isNot(desktop.work.source));
            writer.terminal.onOutput!(
              "[IO.File]::WriteAllText('scenario.json', [IO.File]::ReadAllText('scenario.json').Replace('$before','$after'))\r",
            );
            final deadline = DateTime.now().add(const Duration(seconds: 40));
            while ((writer.state != 'synced' ||
                    desktop.work.source != approved) &&
                DateTime.now().isBefore(deadline)) {
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
            expect(
              desktop.work.source,
              approved,
              reason: '${writer.state}: ${writer.error}',
            );
            expect(writer.state, 'synced');
            expect(await desktop.save(), isTrue);
            expect(project.qa!.id, qa);
            final saved = project.repository.sourcePath(
              project.projectId!,
              project.qa!,
            )!;
            final persisted = await File(saved).readAsString();
            expect(persisted, approved);
            snapshots[saved] = persisted;
            await desktop.validate();
            expect(desktop.work.canUsePlan, isTrue, reason: desktop.error);
            await desktop.execute();
            final execution = desktop.work.run;
            final result = execution.result!;
            expect(result['outcome'], outcome, reason: '${result['failure']}');
            expect(result['cleanupErrors'], isEmpty);
            expect(execution.images, isNotEmpty);
            if (outcome == 'failed') {
              expect(result['failure']['nodeId'], 'check');
              expect(result['failure']['phase'], 'step');
              expect(
                result['failure']['code'],
                anyOf('ASSERTION_FAILED', 'TIMEOUT'),
              );
              expect(result['unvisitedNodes'], contains('capture'));
            }
            revisions.add({
              'expected': after,
              'outcome': outcome,
              'sourceSha256': sha256.convert(utf8.encode(persisted)).toString(),
              'runId': result['runId'],
              'failure': result['failure'],
              'images': execution.images.length,
              'report': execution.reportDirectory,
            });
          }
          expect(snapshots, hasLength(2));
          for (final snapshot in snapshots.entries) {
            expect(await File(snapshot.key).readAsString(), snapshot.value);
          }
          expect(revisions.first['runId'], isNot(revisions.last['runId']));
          await terminals.closeAll();
          expect(writer.service.cleanupUnknown, isFalse);
          final evidence = File('${run.path}/verification.json');
          await evidence.writeAsString(
            const JsonEncoder.withIndent('  ').convert({
              'serial': serial,
              'package': inspector.package,
              'selector': selector.value,
              'qa': qa,
              'writerPid': pid,
              'revisions': revisions,
              'cleanupConfirmed': true,
            }),
          );
          stdout.writeln(evidence.path);
          return true;
        } finally {
          await terminals.closeAll();
          inspector.dispose();
        }
      });
      expect(finished, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: !Platform.isWindows || serial == null || serial.isEmpty,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
