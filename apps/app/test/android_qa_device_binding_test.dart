import 'dart:async';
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
        unawaited(desktop.initialize());
        for (var i = 0; i < 160 && !desktop.initialized; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        expect(desktop.initialized, isTrue);
        expect(desktop.workspace.ready, isTrue);
      }

      await open();
      late String project,
          first,
          second,
          original,
          replacement,
          other,
          webProject,
          webQa;
      const mobileRefs = r'C:\fixtures\mobile-goldens';
      const browserRefs = r'C:\fixtures\web-goldens';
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
        final example = contract['example'] as Map<String, dynamic>;
        example['target'] = {
          'schemaVersion': 'qa.target/v1',
          'id': 'app',
          'environment': 'local',
          'platform': 'android',
          'launchTargets': {'login': 'org.example.learning'},
        };
        for (final item in (example['selectors']['selectors'] as Map).entries) {
          item.value.remove('web');
          item.value['android'] = {
            'strategy': 'accessibilityId',
            'value': item.key,
          };
        }
        final source = jsonEncode(example);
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
            '<blueprint schemaVersion="qa.blueprint/v1" id="second" name="second"><flow id="flow" entryNode="start"><nodes><node id="start" type="start"/><node id="end" type="end"/></nodes><edges><edge from="start" to="end"/></edges></flow><target><![CDATA[${jsonEncode(example['target'])}]]></target></blueprint>',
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
        desktop.work.settings.value.copyWith(
          appiumConfig: replacement,
          referenceRoot: mobileRefs,
          nodePath: r'C:\qa\node',
          cliPath: r'C:\qa\engine',
        ),
      );
      expect(await tester.runAsync(desktop.save), isTrue);
      check(second, other, 'serial-b');
      expect(desktop.work.settings.execution.referenceRoot, isEmpty);
      desktop.work.design.summary = 'Previous native golden reference';
      desktop.work.design.error = 'Previous native capture';
      desktop.work.message = 'Previous document feedback';
      await tester.runAsync(() async {
        await desktop.createProject('Web reviews', parent: dir.path);
        expect(desktop.work.design.summary, isNull);
        expect(desktop.work.design.error, isNull);
        expect(desktop.work.message, isNull);
        webProject = desktop.workspace.projectId!;
        expect(desktop.work.settings.platform, 'web');
        expect(desktop.work.settings.execution.appiumConfig, isEmpty);
        await desktop.createQaFromSource(
          'Browser entry',
          jsonEncode(desktop.contract!['example']),
          appiumConfig: other,
        );
        webQa = desktop.workspace.qaId!;
        expect(
          desktop.work.settings.execution.appiumConfig,
          isEmpty,
          reason: 'The web target takes precedence over a legacy stale device value.',
        );
        expect(desktop.work.settings.execution.referenceRoot, isEmpty);
        desktop.work.settings.update(
          desktop.work.settings.value.copyWith(referenceRoot: browserRefs),
        );
        expect(await desktop.save(), true);
        expect(
          desktop.workspace.workspace.settings.containsKey('appiumConfig'),
          false,
        );
        expect(
          desktop.workspace.workspace.settings.containsKey('referenceRoot'),
          false,
        );
      });
      await tester.pumpWidget(const SizedBox.shrink());
      await open();
      desktop.select(webProject, webQa);
      expect(desktop.work.settings.platform, 'web');
      expect(desktop.work.settings.execution.appiumConfig, isEmpty);
      expect(desktop.work.settings.execution.referenceRoot, browserRefs);
      expect(desktop.work.settings.execution.nodePath, r'C:\qa\node');
      expect(desktop.work.settings.execution.cliPath, r'C:\qa\engine');
      check(second, other, 'serial-b');
      check(first, replacement, 'serial-c');
      expect(desktop.work.settings.execution.referenceRoot, mobileRefs);
      desktop.select(webProject, webQa);
      expect(desktop.work.settings.execution.referenceRoot, browserRefs);
      expect(desktop.work.settings.execution.appiumConfig, isEmpty);
      const oldDevice = r'C:\legacy\old-device.json',
          oldRoot = r'C:\legacy\refs';
      late String legacyId;
      await tester.runAsync(() async {
        await desktop.createQaFromSource(
          'Legacy iOS',
          '<blueprint schemaVersion="qa.blueprint/v1"><target><![CDATA[{"platform":"ios"}]]></target></blueprint>',
        );
        legacyId = desktop.workspace.qaId!;
        await desktop.workspace.save(
          desktop.work.source,
          settings: {
            ...desktop.savedSettings,
            'appiumConfig': oldDevice,
            'referenceRoot': oldRoot,
          },
        );
      });
      await tester.pumpWidget(const SizedBox.shrink());
      await open();
      expect(desktop.work.settings.execution.referenceRoot, isEmpty);
      expect(desktop.work.settings.execution.appiumConfig, isEmpty);
      desktop.select(webProject, legacyId);
      expect(desktop.work.settings.platform, 'ios');
      expect(desktop.legacyDocumentPath(device: true), oldDevice);
      expect(desktop.legacyDocumentPath(device: false), oldRoot);
      expect(desktop.work.settings.execution.referenceRoot, isEmpty);
      expect(desktop.work.settings.execution.appiumConfig, isEmpty);
      desktop.work.settings.update(
        desktop.work.settings.value.copyWith(
          appiumConfig: oldDevice,
          referenceRoot: oldRoot,
        ),
      );
      expect(await tester.runAsync(desktop.save), true);
      desktop.select(webProject, webQa);
      expect(desktop.legacyDocumentPath(device: true), isNull);
      expect(desktop.work.settings.execution.appiumConfig, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
