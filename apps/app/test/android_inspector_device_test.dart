import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/features/project_workspace/repositories/workspace_repository.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/project_workspace/view_models/workspace_view_model.dart';
import 'package:automated_qa_desktop/features/run_review/models/engine_execution.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/engine_cli_service.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/android_inspector_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final serial = Platform.environment['QA_ANDROID_ACCEPTANCE_SERIAL'];
  final accessibility =
      Platform.environment['QA_ANDROID_ACCEPTANCE_SCREEN'] == 'accessibility';
  test(
    'inspect the English Android screen and execute a matching and a mismatching QA',
    () async {
      final repo = Directory.current.parent.parent;
      final folder = await Directory('${repo.path}/artifacts/android-inspector')
          .create(recursive: true);
      final session = await folder.createTemp('device-');
      final repository = WorkspaceRepository(
        WorkspaceFileService(directory: Directory('${session.path}/workspace')),
      );
      final workspace = WorkspaceViewModel(repository);
      addTearDown(workspace.dispose);
      expect(await workspace.initialize(), isTrue, reason: workspace.error);
      expect(
        await workspace.createProject(
          'Android inspection',
          parent: session.path,
        ),
        isTrue,
        reason: workspace.error,
      );
      final inspector = AndroidInspectorViewModel(
        AndroidInspectorService(),
        repository,
        workspace.projectId!,
      );
      addTearDown(inspector.dispose);
      await inspector.refresh();
      expect(
        inspector.devices.where(
          (d) => d.serial == serial && d.state == 'device',
        ),
        hasLength(1),
      );
      inspector.chooseDevice(serial);
      await inspector.identify();
      expect(
        inspector.package,
          accessibility ? 'org.example.qa.selectorfixture' : 'com.android.settings',
        reason: inspector.error,
      );
      await inspector.inspect();
      expect(inspector.error, isNull);
      final selector = accessibility
          ? (
              strategy: AndroidSelectorStrategy.accessibilityId,
              value: 'order-heading',
            )
          : (
              strategy: AndroidSelectorStrategy.id,
              value: 'com.android.settings:id/search_action_bar_title',
            );
      expect(inspector.screen!.selectors, contains(selector));
      await inspector.saveEvidence();
      expect(await File('${inspector.saved}/screen.png').exists(), isTrue);
      inspector.select(selector);
      expect(inspector.expected, isEmpty);

      final manifest = jsonDecode(
        await File('assets/desktop-engine-runtime.json').readAsString(),
      ) as Map<String, dynamic>;
      final receipt = jsonDecode(
        await File('assets/desktop-installation.json').readAsString(),
      );
      final engine = LocalEngineCliService(loadManifest: () async => manifest);
      addTearDown(engine.dispose);
      for (final (expected, outcome) in [
        (accessibility ? 'Order review' : 'Search settings', 'passed'),
        ('Wrong screen label', 'failed'),
      ]) {
        inspector.setExpected(expected);
        await inspector.create(
          (name, source, config) =>
              workspace.createQa(name, source, appiumConfig: config),
        );
        expect(inspector.error, isNull);
        final blueprint = jsonDecode(workspace.qa!.source);
        expect(blueprint['selectors']['selectors']['label']['android'], {
          'strategy': selector.strategy.name,
          'value': selector.value,
        });
        final settings = EngineSettings(
          nodePath: receipt['nodePath'],
          cliPath: receipt['cliPath'],
          appiumConfig: workspace.workspace.settings['appiumConfig']!,
          reportRoot: '${session.path}/reports',
        );
        final plan = await engine.prepare(settings, workspace.qa!.source);
        final run = await engine.run(plan).last;
        final result = run.result!;
        expect(
          result['outcome'],
          outcome,
          reason: '${run.reportDirectory} ${result['failure']}',
        );
        expect(result['cleanupErrors'], isEmpty);
        expect(run.images, isNotEmpty);
        if (outcome == 'failed') {
          expect(result['failure']['nodeId'], 'check');
          expect(result['failure']['phase'], 'step');
          // A native value may stay mismatched until the runner's step deadline.
          expect(
            result['failure']['code'],
            anyOf('ASSERTION_FAILED', 'TIMEOUT'),
          );
          expect(result['unvisitedNodes'], contains('capture'));
        }
        stdout.writeln('$outcome: ${run.reportDirectory}');
      }
    },
    skip: serial == null || serial.isEmpty
        ? 'Select a dedicated English API 30 emulator and open Settings, then set QA_ANDROID_ACCEPTANCE_SERIAL.'
        : false,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
