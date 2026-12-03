import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/desktop_workspace_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/views/project_home.dart';
import 'package:automated_qa_desktop/features/project_workspace/repositories/workspace_repository.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/android_inspector_view_model.dart';
import 'package:automated_qa_desktop/features/run_review/views/android_inspector_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'desktop_workspace_test.dart' show FakeDefaults, WorkspaceEngine;

class _Device extends AndroidInspectorService {
  static const package = 'org.example.android';
  static const selector = (
    strategy: AndroidSelectorStrategy.accessibilityId,
    value: 'screen-title',
  );
  int captures = 0;
  int pickerCalls = 0;
  String? nextApk;
  final installs = <({String serial, String path})>[];

  @override
  Future<String?> chooseApk() async {
    pickerCalls++;
    return nextApk;
  }

  @override
  Future<String> apkDigest(String path) async => 'a' * 64;

  @override
  Future<void> installApk(String serial, String path) async {
    installs.add((serial: serial, path: path));
  }

  @override
  Future<List<AndroidDevice>> devices() async => [
    (serial: 'fixture-1', state: 'device', model: 'Pixel'),
    (serial: 'fixture-2', state: 'unauthorized', model: 'Other'),
  ];
  @override
  Future<String> foreground(String serial) async {
    expect(serial, 'fixture-1');
    return package;
  }

  @override
  Future<DeviceScreen> inspect(String serial, String target) async {
    expect(serial, 'fixture-1');
    expect(target, package);
    return (
      serial: serial,
      package: target,
      captured: DateTime.utc(2026, 1, 1).add(Duration(seconds: ++captures)),
      png: base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAEklEQVR4nGMQVDL+j4wZSBcAAOAqFlEok64wAAAAAElFTkSuQmCC',
      ),
      selectors: [selector],
      display: 'fixture-display',
    );
  }
}

void main() {
  testWidgets(
    'compact APK review installs the chosen file only on explicit confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(720, 500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dir = Directory.systemTemp.createTempSync('qa-apk-review-ui-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final device = _Device();
      final vm = AndroidInspectorViewModel(
        device,
        WorkspaceRepository(WorkspaceFileService(directory: dir)),
        'fixture-project',
      );
      addTearDown(vm.dispose);
      await vm.refresh();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: vm,
          child: MaterialApp(
            home: Scaffold(
              body: AndroidInspectorDialog(
                create: (_, _, _) async =>
                    throw StateError('Unexpected QA creation'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(vm.serial, 'fixture-1');
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        expect(finder.hitTestable(), findsOneWidget);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      final picker = find.text('APK 선택');
      await tap(picker);
      expect(device.pickerCalls, 1);
      expect(device.installs, isEmpty);
      expect(find.textContaining('파일: '), findsNothing);

      device.nextApk = r'C:\releases\팀 앱.apk';
      await tap(picker);
      expect(find.textContaining('파일: 팀 앱.apk'), findsOneWidget);
      expect(find.textContaining('대상 기기: fixture-1'), findsOneWidget);
      expect(device.installs, isEmpty);
      await tap(find.widgetWithText(OutlinedButton, '이 기기에 설치'));
      expect(device.installs, [(serial: 'fixture-1', path: device.nextApk!)]);
      expect(find.textContaining('기기에서 앱을 연 뒤'), findsOneWidget);
      expect(device.captures, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'compact project home inspects Android, compares a second capture and creates a project QA',
    (tester) async {
      tester.view.physicalSize = const Size(720, 500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dir = Directory.systemTemp.createTempSync('qa-android-ui-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final device = _Device();
      late DesktopWorkspaceViewModel desktop;
      var openedQa = false;
      await tester.pumpWidget(
        AppProviders(
          workspaceFileService: WorkspaceFileService(
            directory: Directory('${dir.path}/workspace'),
          ),
          engineService: WorkspaceEngine(),
          desktopDefaultsService: FakeDefaults(),
          child: Provider<AndroidInspectorService>.value(
            value: device,
            child: MaterialApp(
              home: Builder(
                builder: (context) {
                  desktop = context.read<DesktopWorkspaceViewModel>();
                  return Scaffold(
                    body: ProjectHome(
                      onStoryboard: () {},
                      onCreate: (_) async {},
                      onOpen: (_, _) async {},
                      onReceived: () => openedQa = true,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await desktop.workspace.initialize();
        await desktop.createProject('Android UI', parent: dir.path);
      });
      await tester.pumpAndSettle();

      // File writes, PNG codecs, and the subsequent route transition complete
      // on distinct queues. Pump frames while letting real asynchronous I/O run.
      Future<void> waitFor(bool Function() ready, String reason) async {
        for (var i = 0; i < 200 && !ready(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(ready(), isTrue, reason: reason);
        await tester.pumpAndSettle();
      }

      Future<void> tapVisible(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        expect(finder.hitTestable(), findsOneWidget);
        await tester.tap(finder);
        await tester.pump();
      }

      Finder field(String label) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
      Future<void> type(String label, String value) async {
        final finder = field(label);
        await tester.ensureVisible(finder);
        await tester.enterText(finder, value);
        await tester.pump();
      }

      await tapVisible(find.text('Android 앱 검사'));
      await tester.pumpAndSettle();
      final dialog = find.byType(AndroidInspectorDialog);
      final inspector = tester
          .element(dialog)
          .read<AndroidInspectorViewModel>();
      expect(find.textContaining('USB 디버깅 승인'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '화면·요소 확인'))
            .onPressed,
        isNull,
      );
      await tapVisible(find.text('기기의 전면 앱 확인'));
      await tapVisible(find.text('화면·요소 확인'));
      await waitFor(
        () => !inspector.busy,
        'capture and load project baselines',
      );
      expect(inspector.error, isNull);
      expect(device.captures, 1);
      final create = find.widgetWithText(FilledButton, 'Android QA 만들기');
      expect(tester.widget<FilledButton>(create).onPressed, isNull);
      await tapVisible(find.text('디자인 골든 비교'));
      await tester.pumpAndSettle();
      await type('새 기준 이름', '헤더');
      await type('비교 영역 x,y,너비,높이 (px)', '0,0,2,2');
      await tapVisible(find.text('현재 캡처를 기준으로 승인'));
      await waitFor(() => !inspector.busy, 'persist approved region');
      expect(inspector.error, isNull);
      expect(inspector.goldenId, isNotNull);
      await tapVisible(find.text('화면·요소 확인'));
      await waitFor(() => !inspector.busy, 'capture again');
      expect(device.captures, 2);
      if (find.text('현재 캡처와 비교').evaluate().isEmpty) {
        await tapVisible(find.text('디자인 골든 비교'));
        await tester.pumpAndSettle();
      }
      await tapVisible(find.text('현재 캡처와 비교'));
      await waitFor(
        () => !inspector.busy,
        'compare real decoded fixture pixels',
      );
      expect(inspector.error, isNull);
      expect(find.text('통과 · 4픽셀 중 0픽셀 변경'), findsOneWidget);

      await tapVisible(find.byType(DropdownButtonFormField<AndroidSelector>));
      await tester.pumpAndSettle();
      await tapVisible(find.text('접근성 ID · screen-title').last);
      await tester.pumpAndSettle();
      await type('요구사항에서 확인한 기대 문구', '설정');
      expect(tester.widget<FilledButton>(create).onPressed, isNotNull);
      await tapVisible(create);
      await waitFor(
        () => openedQa || inspector.error != null,
        'open created QA from project home',
      );
      expect(inspector.error, isNull);
      expect(dialog, findsNothing);
      final draft = jsonDecode(desktop.workspace.qa!.source);
      expect(draft['selectors']['selectors']['label']['android'], {
        'strategy': 'accessibilityId',
        'value': 'screen-title',
      });
      expect(draft['flow']['nodes'][2]['params']['expected'], '설정');
      expect(desktop.work.settings.value.appiumConfig, isNotEmpty);
      expect(device.pickerCalls, 0);
      expect(device.installs, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
