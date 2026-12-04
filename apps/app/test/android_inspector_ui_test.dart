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
  Future<AndroidApkInfo?> apkInfo(String path) async => null;

  @override
  Future<void> installApk(String serial, String path) async {
    installs.add((serial: serial, path: path));
  }

  @override
  Future<List<AndroidDevice>> devices({AndroidDeviceScan? scan}) async => [
    (serial: 'fixture-1', state: 'device', model: 'Pixel'),
    (serial: 'fixture-2', state: 'unauthorized', model: 'Other'),
  ];
  @override
  Future<String> foreground(String serial) async {
    expect(serial, 'fixture-1');
    return package;
  }

  @override
  Future<AndroidTextObservation> checkCurrentText(
    String serial,
    String package,
    AndroidSelector element,
    String expected, {
    AndroidTextField field = AndroidTextField.visibleText,
  }) async {
    expect(element, selector);
    final actual = field == AndroidTextField.visibleText
        ? '설정'
        : 'screen-title';
    return AndroidTextObservation(
      actual == expected
          ? AndroidTextStatus.matched
          : AndroidTextStatus.mismatched,
      expected,
      package,
      field: field,
      actual: actual,
      elementClass: 'android.widget.TextView',
      matches: 1,
    );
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
      selectors: [
        for (var i = 0; i < 400; i++)
          (
            strategy: AndroidSelectorStrategy.id,
            value: 'org.example:id/row_$i',
          ),
        (strategy: AndroidSelectorStrategy.id, value: selector.value),
        selector,
      ],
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

      await tapVisible(find.byKey(const ValueKey('home-action-Android 앱 검사')));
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
      await tapVisible(find.text('캡처 확대'));
      await tester.pumpAndSettle();
      await tapVisible(find.byTooltip('두 배 확대'));
      final viewport = tester.widget<InteractiveViewer>(
        find.byType(InteractiveViewer),
      );
      expect(viewport.transformationController!.value.getMaxScaleOnAxis(), 2);
      await tapVisible(find.byTooltip('화면에 맞추기'));
      expect(viewport.transformationController!.value.getMaxScaleOnAxis(), 1);
      await tapVisible(find.byTooltip('확대 닫기'));
      await tester.pumpAndSettle();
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
      final baseline = inspector.goldenId;
      await tapVisible(find.widgetWithText(ListTile, '승인된 기준'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ListTile>(
              find.widgetWithText(ListTile, inspector.goldens.single.name).last,
            )
            .selected,
        isTrue,
      );
      await tapVisible(find.byTooltip('닫기').last);
      await tester.pumpAndSettle();
      expect(inspector.goldenId, baseline);
      await tapVisible(find.byTooltip('닫기').last);
      await tester.pumpAndSettle();
      await tapVisible(find.text('디자인 골든 비교'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field('새 기준 이름')).controller?.text, '헤더');
      expect(
        tester
            .widget<TextField>(field('비교 영역 x,y,너비,높이 (px)'))
            .controller
            ?.text,
        '0,0,2,2',
      );
      await tapVisible(find.byTooltip('닫기').last);
      await tester.pumpAndSettle();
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
      await tapVisible(find.text('차이 이미지 확대'));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tapVisible(find.byTooltip('확대 닫기'));
      await tester.pumpAndSettle();
      await tapVisible(find.byTooltip('닫기').last);
      await tester.pumpAndSettle();

      final choose = find.widgetWithText(ListTile, '검사할 화면 요소');
      final search = field('리소스 ID 또는 접근성 ID 검색');
      await tapVisible(choose);
      await tester.pumpAndSettle();
      expect(find.byType(ListTile).evaluate().length, lessThan(50));
      await tester.enterText(search, '없는 ID');
      await tester.pumpAndSettle();
      expect(find.text('검색 결과가 없습니다.'), findsOneWidget);
      await tester.enterText(search, 'SCREEN-TITLE');
      await tester.pumpAndSettle();
      expect(find.text('리소스 ID · screen-title'), findsOneWidget);
      await tapVisible(find.text('접근성 ID · screen-title'));
      await tester.pumpAndSettle();
      await type('요구사항에서 확인한 기대 문구', '설정');
      await tapVisible(choose);
      await tester.pumpAndSettle();
      await tester.enterText(search, '접근성 ID');
      await tester.pumpAndSettle();
      final selected = find
          .widgetWithText(ListTile, '접근성 ID · screen-title')
          .last;
      expect(tester.widget<ListTile>(selected).selected, isTrue);
      await tapVisible(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      expect(inspector.selected, _Device.selector);
      expect(inspector.expected, '설정');
      await tapVisible(choose);
      await tester.pumpAndSettle();
      await tester.enterText(search, '접근성 ID');
      await tester.pumpAndSettle();
      await tapVisible(selected);
      await tester.pumpAndSettle();
      expect(inspector.expected, '설정');
      final checkText = find.text('현재 화면 문구 확인');
      await tapVisible(checkText);
      await tester.pumpAndSettle();
      expect(find.text('문구 일치'), findsOneWidget);
      expect(find.text('실제 문구  설정'), findsOneWidget);
      expect(find.text('클래스  android.widget.TextView'), findsOneWidget);
      await tapVisible(find.text('접근성 문구 (content-desc)'));
      expect(find.text('문구 일치'), findsNothing);
      expect(tester.widget<FilledButton>(create).onPressed, isNull);
      await tapVisible(checkText);
      await tester.pumpAndSettle();
      expect(find.text('문구 불일치'), findsOneWidget);
      expect(find.text('실제 문구  screen-title'), findsOneWidget);
      await tapVisible(find.text('화면 문구 (text)'));
      expect(find.text('문구 불일치'), findsNothing);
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
