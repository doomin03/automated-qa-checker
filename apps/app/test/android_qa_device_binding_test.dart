import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/project_workspace/repositories/workspace_repository.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/android_inspector_view_model.dart';
import 'package:automated_qa_desktop/features/run_review/views/android_inspector_dialog.dart';
import 'package:automated_qa_desktop/features/run_review/views/connected_android_devices.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show WorkspaceEngine, FakeDefaults;

class _DeviceList extends AndroidInspectorService {
  bool physicalConnected = true;
  @override
  Future<List<AndroidDevice>> devices({AndroidDeviceScan? scan}) async => [
    if (physicalConnected)
      (serial: 'simulated-phone', model: 'Test_Phone', state: 'device'),
    (serial: 'emulator-5562', model: 'Test_AVD', state: 'device'),
    (serial: 'offline-device', model: 'Offline', state: 'offline'),
  ];
}

void main() {
  test('upgrade only the checker-generated legacy device config', () async {
    final dir = await Directory.systemTemp.createTemp('qa-device-upgrade-');
    addTearDown(() => dir.delete(recursive: true));
    final repo = WorkspaceRepository(WorkspaceFileService(directory: dir));
    final current = await repo.androidConfig('phone');
    final body = jsonDecode(await File(current).readAsString()) as Map;
    body.remove('requestTimeoutMs');
    final caps = body['capabilities'] as Map;
    caps.remove('appium:uiautomator2ServerInstallTimeout');
    caps.remove('appium:adbExecTimeout');
    final legacy = jsonEncode(body);
    final folder = File(current).parent;
    final old = File(
      '${folder.path}/${sha256.convert(utf8.encode(legacy))}.json',
    );
    await old.writeAsString(legacy);
    expect(await repo.refreshAndroidConfig(old.path), current);
    expect(await old.readAsString(), legacy);
    final custom = File('${folder.path}/custom.json');
    await custom.writeAsString(legacy);
    expect(await repo.refreshAndroidConfig(custom.path), custom.path);
  });

  testWidgets(
    'the visible device row reflects physical and emulator connection changes',
    (tester) async {
      final inventory = _DeviceList();
      String? serial;
      await tester.pumpWidget(
        Provider<AndroidInspectorService>.value(
          value: inventory,
          child: MaterialApp(
            home: Scaffold(
              body: ConnectedAndroidDevices(
                onDevice: (device) => serial = device.serial,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('실기기 · Test Phone · 연결됨'), findsOneWidget);
      expect(find.text('에뮬레이터 · Test AVD · 연결됨'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, '실기기 · Offline · 오프라인'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('에뮬레이터 · Test AVD · 연결됨'));
      expect(serial, 'emulator-5562');
      inventory.physicalConnected = false;
      await tester.tap(find.byTooltip('연결 기기 다시 검색'));
      await tester.pump();
      expect(find.text('실기기 · Test Phone · 연결됨'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('the engine device picker selects one connected target', (
    tester,
  ) async {
    final vm = AndroidInspectorViewModel(
      _DeviceList(),
      WorkspaceRepository(
        WorkspaceFileService(directory: Directory.systemTemp),
      ),
      'project',
    );
    addTearDown(vm.dispose);
    await vm.refresh();
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await chooseAndroidRunDevice(context, vm);
              },
              child: const Text('선택'),
            ),
          ),
        ),
      ),
    );
    for (final entry in [
      ('Test AVD', 'emulator-5562'),
      ('Test Phone', 'simulated-phone'),
    ]) {
      await tester.tap(find.text('선택'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ListTile>(find.widgetWithText(ListTile, 'Offline'))
            .enabled,
        false,
      );
      await tester.tap(find.text(entry.$1));
      await tester.pump();
      await tester.tap(find.text('이 기기 사용'));
      await tester.pumpAndSettle();
      expect(result, entry.$2);
    }
  });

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
      final previousSelection = desktop.stamp;
      check(second, other, 'serial-b');
      expect(
        await tester.runAsync(
          () => desktop.selectAndroidRunDevice('serial-c', previousSelection),
        ),
        false,
      );
      check(first, original, 'serial-a');
      expect(
        await tester.runAsync(
          () => desktop.selectAndroidRunDevice('serial-c', desktop.stamp),
        ),
        true,
      );
      expect(desktop.work.settings.execution.appiumConfig, replacement);
      desktop.work.settings.update(
        desktop.work.settings.value.copyWith(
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
