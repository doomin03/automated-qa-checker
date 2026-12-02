import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/features/project_workspace/repositories/workspace_repository.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/project_workspace/view_models/workspace_view_model.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_golden_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/android_inspector_view_model.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final serial = Platform.environment['QA_ANDROID_ACCEPTANCE_SERIAL'];
  test(
    'approve a Settings region, repeat real captures and detect a changed screen',
    () async {
      final target = serial!;
      final service = AndroidInspectorService();
      Future<void> openSettings(String action) async {
        await service.command([
          '-s',
          target,
          'shell',
          'am',
          'start',
          '-W',
          '--activity-clear-top',
          '-a',
          action,
          '-p',
          'com.android.settings',
        ]);
      }

      expect(
        await service.devices(),
        contains(
          predicate<AndroidDevice>(
            (d) => d.serial == target && d.state == 'device',
          ),
        ),
      );
      final api = utf8
          .decode(
            await service.command([
              '-s',
              target,
              'shell',
              'getprop',
              'ro.build.version.sdk',
            ]),
          )
          .trim();
      expect(
        api,
        '30',
        reason:
            'The region is calibrated for the English API 30 Pixel fixture.',
      );
      const home = 'android.settings.SETTINGS';
      const display = 'android.settings.DISPLAY_SETTINGS';
      await openSettings(home);
      addTearDown(() => openSettings(home));

      final root = Directory.current.parent.parent;
      final audit = await Directory('${root.path}/artifacts/android-golden')
          .create(recursive: true);
      final session = await audit.createTemp('device-');
      final repository = WorkspaceRepository(
        WorkspaceFileService(directory: Directory('${session.path}/workspace')),
      );
      final workspace = WorkspaceViewModel(repository);
      addTearDown(workspace.dispose);
      expect(await workspace.initialize(), isTrue, reason: workspace.error);
      expect(
        await workspace.createProject('Settings golden', parent: session.path),
        isTrue,
        reason: workspace.error,
      );
      final inspector = AndroidInspectorViewModel(
        service,
        repository,
        workspace.projectId!,
      );
      addTearDown(inspector.dispose);
      await inspector.refresh();
      inspector.chooseDevice(target);
      await inspector.identify();
      expect(
        inspector.package,
        'com.android.settings',
        reason: inspector.error,
      );
      await inspector.inspect();
      expect(inspector.error, isNull);
      expect(AndroidGoldenService.size(inspector.screen!.png), (1080, 1920));
      expect(
        inspector.screen!.ids,
        contains('com.android.settings:id/search_action_bar_title'),
      );
      const region = '205,139,290,57';
      await inspector.approveGolden('Settings search title', region);
      expect(inspector.error, isNull);
      final baselineId = inspector.goldenId!;
      final approved = await repository.androidGolden(
        workspace.projectId!,
        baselineId,
      );
      expect(approved.data['bounds'], region);

      Future<void> compare(String outcome) async {
        await inspector.inspect();
        expect(inspector.error, isNull);
        inspector.selectGolden(baselineId);
        await inspector.compareGolden();
        expect(inspector.error, isNull);
        final folder = inspector.comparisonPath!;
        final record = jsonDecode(
          await File('$folder/inspection.json').readAsString(),
        );
        expect(record['outcome'], outcome);
        expect(record['baseline'], baselineId);
        expect(record['baselineSha256'], approved.data['sha256']);
        expect(record['bounds'], region);
        expect(record['total'], 290 * 57);
        expect(record['changed'], outcome == 'passed' ? 0 : greaterThan(0));
        final captured = await File('$folder/screen.png').readAsBytes();
        final difference = await File('$folder/diff.png').readAsBytes();
        expect(sha256.convert(captured).toString(), record['sha256']);
        expect(sha256.convert(difference).toString(), record['diffSha256']);
        expect(AndroidGoldenService.size(difference), (290, 57));
        stdout.writeln(
          '$outcome ${record['changed']}/${record['total']} px · $folder',
        );
      }

      await compare('passed');
      await compare('passed');
      await openSettings(display);
      await compare('failed');
      await openSettings(home);
      await compare('passed');
    },
    skip: serial == null || !RegExp(r'^emulator-[0-9]+$').hasMatch(serial)
        ? 'Set QA_ANDROID_ACCEPTANCE_SERIAL to a dedicated English API 30 Pixel emulator (1080×1920, 420 dpi).'
        : false,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
