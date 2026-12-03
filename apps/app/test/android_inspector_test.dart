import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:automated_qa_desktop/features/project_workspace/repositories/workspace_repository.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/project_workspace/view_models/workspace_view_model.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/android_inspector_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Device extends AndroidInspectorService {
  final calls = <List<String>>[];
  String devicesText =
      'List of devices attached\nserial1 device model:Fixture\n';
  String package = 'org.example.qa';
  String activity = '.Main';
  bool switchActivity = false;
  bool changed = false;
  @override
  Future<Uint8List> command(List<String> args, {int limit = 4194304}) async {
    calls.add(args);
    String data = '';
    if (args.first == 'devices') data = devicesText;
    if (args.contains('dumpsys')) {
      data = '  mResumedActivity: ActivityRecord{12 u0 $package/$activity t1}';
    }
    if (args.contains('cat')) data = '<hierarchy><node package="org.example.qa" resource-id="org.example.qa:id/name" /><node package="org.example.qa" resource-id="repeat"/><node package="other" resource-id="repeat"/><node password="true" package="org.example.qa" resource-id="password"/></hierarchy>';
    if (args.contains('screencap')) {
      if (changed) package = 'org.other';
      if (switchActivity) activity = '.Detail';
      return base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=',
      );
    }
    return Uint8List.fromList(utf8.encode(data));
  }
}

void main() {
  test('a same-package activity switch cannot pair old elements with a new screenshot', () async {
    final device = _Device()..switchActivity = true;
    await expectLater(device.inspect('serial1', device.package), throwsFormatException);
  });
  test('native candidates are unique by strategy across all packages and exclude password nodes', () {
    const xml = '''<hierarchy>
      <node package="app" resource-id="same" content-desc="same" text="observed text"/>
      <node package="app" content-desc="shared"/>
      <node package="other" content-desc="shared"/>
      <node package="other" content-desc="only-other"/>
      <node package="app" content-desc="password-name" password="true"/>
      <node package="app" content-desc="repeated"/>
      <node package="app" content-desc="repeated" password="true"/>
      <node package="app" content-desc="   "/>
      <node package="app" content-desc="  Save &amp; continue "/>
    </hierarchy>''';
    expect(AndroidInspectorService.uniqueSelectors(xml, 'app'), [
      (strategy: AndroidSelectorStrategy.id, value: 'same'),
      (
        strategy: AndroidSelectorStrategy.accessibilityId,
        value: '  Save & continue ',
      ),
      (strategy: AndroidSelectorStrategy.accessibilityId, value: 'same'),
    ]);
  });
  test(
    'foreground ambiguity and offline/unauthorized device states are preserved',
    () {
      expect(
        AndroidInspectorService.parseDevices(
          'List of devices attached\none offline\ntwo unauthorized\n',
        ).map((d) => d.state),
        ['offline', 'unauthorized'],
      );
      expect(
        () => AndroidInspectorService.foregroundPackage(
          'mResumedActivity: ActivityRecord{a u0 com.a/.A}\nmResumedActivity: ActivityRecord{b u0 com.b/.B}',
        ),
        throwsFormatException,
      );
      expect(
        AndroidInspectorService.foregroundPackage(
          'topResumedActivity=ActivityRecord{a u10 com.demo/.A}',
        ),
        'com.demo',
      );
    },
  );
  test('inspect selected device, save project evidence and bind editable QA to the local device', () async {
    final tmp = await Directory.systemTemp.createTemp('android-inspector-');
    addTearDown(() => tmp.delete(recursive: true));
    final repo = WorkspaceRepository(WorkspaceFileService(directory: tmp));
    final ws = WorkspaceViewModel(repo);
    addTearDown(ws.dispose);
    await ws.initialize();
    await ws.createProject('Android QA', parent: tmp.path);
    final device = _Device();
    final vm = AndroidInspectorViewModel(device, repo, ws.projectId!);
    addTearDown(vm.dispose);
    await vm.refresh();
    expect(vm.serial, 'serial1');
    await vm.identify();
    expect(vm.package, 'org.example.qa');
    await vm.inspect();
    expect(vm.error, isNull);
    expect(vm.screen!.ids, ['org.example.qa:id/name']);
    expect(vm.canCreate, isFalse);
    await vm.saveEvidence();
    final observation = jsonDecode(
      await File('${vm.saved}/inspection.json').readAsString(),
    );
    expect(observation['kind'], 'android-inspection');
    expect(observation.containsKey('outcome'), isFalse);
    expect(await File('${vm.saved}/screen.png').exists(), isTrue);
    vm.selectId(vm.screen!.ids.single);
    vm.setExpected('요구사항 제목');
    await vm.create(
      (name, source, config) => ws.createQa(name, source, appiumConfig: config),
    );
    expect(vm.error, isNull);
    final source = jsonDecode(ws.qa!.source);
    expect(source['flow']['nodes'][2]['params']['expected'], '요구사항 제목');
    expect(source['target']['launchTargets']['app'], 'org.example.qa');
    final config = jsonDecode(
      await File(ws.workspace.settings['appiumConfig']!).readAsString(),
    );
    expect(config['capabilities']['appium:udid'], 'serial1');
    expect(config['capabilities']['appium:noReset'], isTrue);
    expect(
      device.calls
          .where((args) => args.first != 'devices')
          .every((args) => args.take(2).join(' ') == '-s serial1'),
      isTrue,
    );
    device.changed = true;
    await vm.inspect();
    expect(vm.error, contains('org.example.qa'));
    expect(vm.screen, isNull);
    device.devicesText += 'serial2 device model:Other\n';
    vm.chooseDevice(null);
    await vm.refresh();
    expect(vm.serial, isNull);
  });
}
