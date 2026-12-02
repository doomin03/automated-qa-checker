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

void main() {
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
