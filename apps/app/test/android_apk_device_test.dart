import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/features/project_workspace/repositories/workspace_repository.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/android_inspector_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _FixturePicker extends AndroidInspectorService {
  _FixturePicker(this.path);
  final String path;
  @override
  Future<String?> chooseApk() async => path;
}

void main() {
  final enabled = Platform.environment['QA_ANDROID_APK_FIXTURE'] == '1';
  test(
    'install and update the dedicated APK on the selected QA Studio emulator',
    () async {
      const serial = 'emulator-5580',
          package = 'org.example.qa.apkinstallfixture';
      final repo = Directory.current.parent.parent;
      final out = Directory(
        '${repo.path}/artifacts/android-inspector/apk-install-fixture',
      );
      final file = await File('${out.path}/selector-fixture.apk')
          .copy('${out.path}/QA 설치 fixture.apk');
      final adb = _FixturePicker(file.path);
      Future<String> read(List<String> args) async =>
          utf8.decode(await adb.command(['-s', serial, ...args])).trim();
      expect(await read(['emu', 'avd', 'name']), startsWith('QAStudio_API30'));
      expect(await read(['shell', 'getprop', 'sys.boot_completed']), '1');
      Future<String> list() =>
          read(['shell', 'pm', 'list', 'packages', package]);
      final before = await list();
      final vm = AndroidInspectorViewModel(
        adb,
        WorkspaceRepository(WorkspaceFileService(directory: out)),
        'fixture',
      );
      addTearDown(vm.dispose);
      await vm.refresh();
      vm.chooseDevice(serial);
      final startPackage = await adb.foreground(serial);
      String? digest;
      for (var i = 0; i < 2; i++) {
        await vm.chooseApk();
        expect(vm.error, isNull);
        digest = vm.pendingApk!.digest;
        expect(vm.pendingApk!.serial, serial);
        await vm.installApk(vm.pendingApk!);
        expect(vm.error, isNull);
        expect(vm.installMessage, contains('설치 완료'));
        expect(await list(), 'package:$package');
        expect(await adb.foreground(serial), startPackage);
      }
      final run = await out.createTemp('verification-');
      await File('${run.path}/acceptance.json').writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'testedAt': DateTime.now().toUtc().toIso8601String(),
          'serial': serial,
          'avd': 'QAStudio_API30',
          'package': package,
          'previouslyInstalled': before.isNotEmpty,
          'successfulInstalls': 2,
          'foregroundUnchanged': true,
          'apkSha256': digest,
        }),
      );
    },
    skip: enabled ? false : 'Set QA_ANDROID_APK_FIXTURE=1 after preparing the dedicated QA Studio emulator and fixture APK.',
  );
}
