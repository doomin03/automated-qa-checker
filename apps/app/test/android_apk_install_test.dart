import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:automated_qa_desktop/features/project_workspace/repositories/workspace_repository.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/android_inspector_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adb extends AndroidInspectorService {
  String? path;
  String state = 'device';
  String installResult = 'Performing Streamed Install\nSuccess\n';
  final installs = <List<String>>[];
  @override
  Future<String?> chooseApk() async => path;
  @override
  Future<Uint8List> command(List<String> args, {int limit = 4194304}) async {
    String result;
    if (args.first == 'devices') {
      result = 'List of devices attached\nfirst $state\nsecond device\n';
    } else {
      installs.add(args);
      result = installResult;
    }
    return Uint8List.fromList(utf8.encode(result));
  }
}

class _Launcher extends _Adb {
  static const info = (
    package: 'org.example.Player',
    versionName: '4.0.7',
    versionCode: '1',
  );
  final launches = <List<String>>[];
  final resolves = <List<String>>[];
  String resolution =
      'priority=0 preferredOrder=0 match=0x108000\norg.example.Player/.MainActivity\n';
  String observed = info.package, response = 'Status: ok\n';
  @override
  Future<AndroidApkInfo?> apkInfo(String path) async => info;
  @override
  Future<String> foreground(String serial) async => observed;
  @override
  Future<Uint8List> command(List<String> args, {int limit = 4194304}) async {
    if (args.length > 3 && args[3] == 'cmd') {
      resolves.add(args);
      return Uint8List.fromList(utf8.encode(resolution));
    }
    if (args.length > 3 && args[3] == 'am') {
      launches.add(args);
      return Uint8List.fromList(utf8.encode(response));
    }
    return super.command(args, limit: limit);
  }
}

void main() {
  test(
    'SDK badging reads only the declared package and display-safe version',
    () {
      expect(
        AndroidInspectorService.parseApkBadging(
          "package: name='org.example.Player' versionCode='1' versionName='4.0.7'\napplication-label:'Demo'",
        ),
        _Launcher.info,
      );
      expect(
        AndroidInspectorService.parseApkBadging(
          "package: name='app;echo' versionCode='1'",
        ),
        isNull,
      );
      expect(
        AndroidInspectorService.parseApkBadging(
          "application-label:'org.example.Player'",
        ),
        isNull,
      );
      expect(
        AndroidInspectorService.parseApkBadging(
          "package: name='org.example.app' versionName='bad\u001b[0m'",
        )?.versionName,
        '',
      );
    },
  );

  test(
    'launch is explicit and bound to a successful install on this device',
    () async {
      final folder = await Directory.systemTemp.createTemp('qa-launch-');
      addTearDown(() => folder.delete(recursive: true));
      final file = await File('${folder.path}/테스트 앱.apk')
          .writeAsString('fixture');
      final adb = _Launcher()..path = file.path;
      final vm = AndroidInspectorViewModel(
        adb,
        WorkspaceRepository(WorkspaceFileService(directory: folder)),
        'qa',
      );
      addTearDown(vm.dispose);
      await vm.refresh();
      vm.chooseDevice('first');
      Future<void> install() async {
        await vm.chooseApk();
        expect(vm.installedPackage, isNull);
        expect(vm.pendingApkInfo, _Launcher.info);
        await vm.installApk(vm.pendingApk!);
        expect(vm.error, isNull);
        expect(vm.pendingApkInfo, isNull);
        expect(vm.installedPackage, _Launcher.info.package);
      }

      await install();
      expect(adb.launches, isEmpty);
      expect(vm.package, '');
      await vm.refresh();
      adb.response = 'Starting: Intent { act=android.intent.action.MAIN }\r\nStatus: ok\r\nLaunchState: COLD\r\nTotalTime: 345\r\nComplete\r\n';
      await vm.openInstalledApp();
      expect(vm.package, _Launcher.info.package);
      expect(adb.resolves.single, [
        '-s',
        'first',
        'shell',
        'cmd',
        'package',
        'resolve-activity',
        '--brief',
        '--user',
        'current',
        '-a',
        'android.intent.action.MAIN',
        '-c',
        'android.intent.category.LAUNCHER',
        '-p',
        _Launcher.info.package,
      ]);
      expect(adb.launches.single, [
        '-s',
        'first',
        'shell',
        'am',
        'start',
        '-W',
        '--user',
        'current',
        '-a',
        'android.intent.action.MAIN',
        '-c',
        'android.intent.category.LAUNCHER',
        '-n',
        'org.example.Player/.MainActivity',
      ]);
      adb.observed = 'org.other.Activity';
      await vm.openInstalledApp();
      expect(vm.error, contains('전면 앱'));
      expect(vm.installedPackage, _Launcher.info.package);
      expect(vm.package, '');
      adb.observed = _Launcher.info.package;
      adb.response = 'Warning: Activity not started, its current task has been brought to the front\nStatus: ok\nLaunchState: HOT\nComplete';
      await vm.openInstalledApp();
      expect(vm.package, _Launcher.info.package);
      expect(adb.installs, hasLength(1));
      vm.chooseDevice('second');
      await vm.openInstalledApp();
      expect(vm.error, isNotNull);
      expect(adb.launches, hasLength(3));
      await install();
      adb.path = '${folder.path}/missing.apk';
      await vm.chooseApk();
      expect(vm.installedPackage, isNull);
      expect(vm.pendingApk, isNull);
      expect(vm.pendingApkInfo, isNull);
      adb.path = file.path;
      await install();
      adb.response = 'Error: Activity not started, unable to resolve Intent';
      await vm.openInstalledApp();
      expect(vm.installedPackage, _Launcher.info.package);
      expect(vm.error, contains('런처'));
      adb.resolution = 'android/com.android.internal.app.ResolverActivity';
      final sent = adb.launches.length;
      await vm.openInstalledApp();
      expect(vm.error, contains('동일 패키지'));
      expect(adb.launches, hasLength(sent));
      adb.resolution = 'org.example.Player/.MainActivity';
      adb.response = 'Status: timeout\nLaunchState: COLD\nComplete';
      await vm.openInstalledApp();
      expect(vm.error, isNull);
      expect(vm.package, _Launcher.info.package);
    },
  );

  final apk = Platform.environment['QA_ACCEPT_APK_MANIFEST'];
  test(
    'read the selected APK with the installed Android SDK without a device',
    () async {
      final value = await AndroidInspectorService().apkInfo(apk!);
      expect(value?.package, Platform.environment['QA_EXPECT_APK_PACKAGE']);
      expect(value?.versionName, Platform.environment['QA_EXPECT_APK_VERSION']);
      expect(value?.versionCode, Platform.environment['QA_EXPECT_APK_CODE']);
    },
    skip: apk == null,
  );

  test('APK changes, selection changes and lost authorization invalidate pending install', () async {
    final folder = await Directory.systemTemp.createTemp('qa-apk-');
    addTearDown(() => folder.delete(recursive: true));
    final file = await File('${folder.path}/팀 앱.apk')
        .writeAsString('first bytes');
    final adb = _Adb()..path = file.path;
    final vm = AndroidInspectorViewModel(
      adb,
      WorkspaceRepository(WorkspaceFileService(directory: folder)),
      'qa',
    );
    addTearDown(vm.dispose);
    await vm.refresh();
    vm.chooseDevice('first');
    await vm.chooseApk();
    expect(vm.pendingApk!.digest, hasLength(64));
    final previous = vm.pendingApk!;
    vm.chooseDevice('second');
    await vm.chooseApk();
    await vm.installApk(previous);
    expect(adb.installs, isEmpty);

    vm.chooseDevice('first');
    await vm.chooseApk();
    await file.writeAsString('newer bytes');
    await vm.installApk(vm.pendingApk!);
    expect(vm.error, contains('파일이 변경'));
    expect(adb.installs, isEmpty);
    await vm.chooseApk();
    adb.state = 'unauthorized';
    await vm.installApk(vm.pendingApk!);
    expect(vm.error, contains('USB 디버깅'));
    expect(adb.installs, isEmpty);

    adb.state = 'device';
    await vm.chooseApk();
    await vm.installApk(vm.pendingApk!);
    expect(vm.error, isNull);
    expect(adb.installs.single, ['-s', 'first', 'install', '-r', file.path]);
    expect(vm.pendingApk, isNull);
    adb.installResult = 'Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE]';
    await vm.chooseApk();
    await vm.installApk(vm.pendingApk!);
    expect(vm.error, contains('같은 서명 키'));
    expect(vm.installMessage, isNull);
    expect(adb.installs, hasLength(2));
    adb.path = '${folder.path}/app.aab';
    await vm.chooseApk();
    expect(vm.pendingApk, isNull);
    expect(vm.error, contains('단일 APK'));
  });
}
