import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show WorkspaceEngine, FakeDefaults;

void main() {
  testWidgets(
    'each Android QA restores its own Appium device across selection, explicit save and a fresh provider scope',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('qa-appium-bindings-');
      addTearDown(() => dir.deleteSync(recursive: true));
      late DesktopWorkspaceViewModel desktop;
      Future<void> open() async {
        await tester.pumpWidget(
          AppProviders(
            engineService: WorkspaceEngine(),
            desktopDefaultsService: FakeDefaults(),
            workspaceFileService: WorkspaceFileService(directory: dir),
            child: Builder(
              builder: (context) {
                desktop = context.read<DesktopWorkspaceViewModel>();
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        await tester.runAsync(desktop.workspace.initialize);
        expect(desktop.workspace.ready, isTrue);
      }

      await open();
      late String project, first, second, original, replacement, other;
      await tester.runAsync(() async {
        await desktop.createProject('Device tests', parent: dir.path);
        project = desktop.workspace.projectId!;
        final repo = desktop.workspace.repository;
        original = await repo.androidConfig('serial-a');
        other = await repo.androidConfig('serial-b');
        replacement = await repo.androidConfig('serial-c');
        final contract = jsonDecode(
          await File('assets/desktop-engine-contract.json').readAsString(),
        );
        final source = jsonEncode(contract['example']);
        expect(
          await desktop.createQaFromSource(
            'First QA',
            source,
            appiumConfig: original,
          ),
          isTrue,
        );
        first = desktop.workspace.qaId!;
        expect(
          await desktop.createQaFromSource(
            'Second QA',
            source,
            appiumConfig: other,
          ),
          isTrue,
        );
        second = desktop.workspace.qaId!;
      });
      void check(String id, String path, String serial) {
        desktop.select(project, id);
        expect(desktop.workspace.qa!.appiumConfig, path);
        expect(desktop.work.settings.platform, 'android');
        expect(desktop.work.settings.execution.appiumConfig, path);
        expect(
          jsonDecode(
            File(path).readAsStringSync(),
          )['capabilities']['appium:udid'],
          serial,
        );
      }

      check(first, original, 'serial-a');
      check(second, other, 'serial-b');
      check(first, original, 'serial-a');
      desktop.work.settings.update(
        desktop.work.settings.value.copyWith(appiumConfig: replacement),
      );
      expect(await tester.runAsync(desktop.save), isTrue);
      check(second, other, 'serial-b');
      await tester.pumpWidget(const SizedBox.shrink());
      await open();
      check(second, other, 'serial-b');
      check(first, replacement, 'serial-c');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
