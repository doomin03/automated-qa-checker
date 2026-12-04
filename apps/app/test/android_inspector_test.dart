import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:automated_qa_desktop/features/project_workspace/repositories/workspace_repository.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/project_workspace/view_models/workspace_view_model.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/local_appium_server.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/android_inspector_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Device extends AndroidInspectorService {
  final calls = <List<String>>[];
  String devicesText =
      'List of devices attached\nserial1 device model:Fixture\n';
  String package = 'org.example.qa';
  String activity = '.Main';
  bool switchActivity = false;
  bool locked = false;
  bool changed = false;
  String? focusPackage;
  bool keyboardShown = false;
  Uint8List? previewBytes;
  void Function()? onScreencap;
  String? hierarchy, nextPackage;
  bool switchAfterDump = false;
  int interruptedDumps = 0;
  @override
  Future<Uint8List> command(List<String> args, {int limit = 4194304}) async {
    calls.add(args);
    if (args.contains('uiautomator') && interruptedDumps > 0) {
      interruptedDumps--;
      throw const AndroidHierarchyInterrupted();
    }
    String data = '';
    if (args.first == 'devices') data = devicesText;
    if (args.contains('dumpsys')) {
      data = '  mResumedActivity: ActivityRecord{12 u0 $package/$activity t1}';
    }
    if (args.contains('policy')) data = '  mInputRestricted=$locked\n';
    if (args.contains('windows')) {
      data = 'mCurrentFocus=Window{ab u0 ${focusPackage ?? package}/$activity}';
    }
    if (args.contains('input_method')) data = 'mInputShown=$keyboardShown';
    if (args.contains('cat')) {
      data = hierarchy ?? '<hierarchy><node package="org.example.qa" resource-id="org.example.qa:id/name" text="요구사항 제목" class="android.widget.TextView"/><node package="org.example.qa" resource-id="repeat"/><node package="other" resource-id="repeat"/><node password="true" package="org.example.qa" resource-id="password"/></hierarchy>';
      if (nextPackage != null) package = nextPackage!;
      if (switchAfterDump) activity = '.Changed';
    }
    if (args.contains('screencap')) {
      onScreencap?.call();
      if (changed) package = 'org.other';
      if (switchActivity) activity = '.Detail';
      return previewBytes ??
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=',
          );
    }
    return Uint8List.fromList(utf8.encode(data));
  }
}

void main() {
  const pkg = 'org.example.qa';
  const cleanHierarchy =
      '<hierarchy><node package="org.example.qa"/></hierarchy>';
  test('mosaic preview uses only the selected target and leaves Appium hierarchy alone', () async {
    for (final serial in ['physical-usb', 'emulator-5554']) {
      final device = _Device();
      final bytes = await device.previewPng(
        serial,
        pkg,
        scan: AndroidDeviceScan(),
      );
      expect(bytes.take(4), [137, 80, 78, 71]);
      expect(device.calls.where((a) => a.contains('screencap')), hasLength(1));
      expect(
        device.calls.where((a) => a.contains('input_method')),
        hasLength(2),
      );
      expect(device.calls.any((a) => a.contains('uiautomator')), false);
      expect(
        device.calls.every((a) => a.first == '-s' && a[1] == serial),
        true,
      );
    }
  });
  test(
    'preview drops frames when identity, lock or keyboard changes',
    () async {
      final before = _Device()..locked = true;
      await expectLater(before.previewPng('usb', pkg), throwsFormatException);
      expect(before.calls.any((a) => a.contains('screencap')), false);
      for (final change in <void Function(_Device)>[
        (d) => d.locked = true,
        (d) => d.package = 'org.other',
        (d) => d.focusPackage = 'org.other',
        (d) => d.keyboardShown = true,
      ]) {
        final device = _Device();
        device.onScreencap = () => change(device);
        await expectLater(device.previewPng('usb', pkg), throwsFormatException);
      }
    },
  );
  test('full-resolution preview requires a clean field hierarchy on both sides of capture', () async {
    final device = _Device()..hierarchy = cleanHierarchy;
    await device.previewPng('usb', pkg, mosaic: false);
    expect(device.calls.where((a) => a.contains('uiautomator')), hasLength(2));
    const password =
        '<hierarchy><node package="org.example.qa" password="true"/></hierarchy>';
    device.calls.clear();
    device.hierarchy = password;
    await expectLater(
      device.previewPng('usb', pkg, mosaic: false),
      throwsFormatException,
    );
    expect(device.calls.any((a) => a.contains('screencap')), false);
    device.hierarchy = cleanHierarchy;
    device.onScreencap = () => device.hierarchy = password;
    await expectLater(
      device.previewPng('usb', pkg, mosaic: false),
      throwsFormatException,
    );
  });
  test('preview cancellation discards pending frames and rejects incomplete images', () async {
    final device = _Device();
    final before = AndroidDeviceScan()..cancel();
    await expectLater(
      device.previewPng('usb', pkg, scan: before),
      throwsFormatException,
    );
    expect(device.calls, isEmpty);
    final during = AndroidDeviceScan();
    device.onScreencap = during.cancel;
    await expectLater(
      device.previewPng('usb', pkg, scan: during),
      throwsFormatException,
    );
    device.onScreencap = null;
    device.previewBytes = Uint8List(33);
    await expectLater(device.previewPng('usb', pkg), throwsFormatException);
  });
  test('interrupted UI dumps retry once with a fresh file and never replay device actions', () async {
    final d = _Device()
      ..interruptedDumps = 1
      ..hierarchy =
          '<hierarchy><node package="org.example.qa" content-desc="ready"/></hierarchy>';
    Future<AndroidTextObservation> read() => d.checkCurrentText(
      'serial1',
      'org.example.qa',
      (strategy: AndroidSelectorStrategy.accessibilityId, value: 'ready'),
      'ready',
      field: AndroidTextField.accessibilityLabel,
    );
    expect((await read()).status, AndroidTextStatus.matched);
    final dumps = d.calls.where((c) => c.contains('uiautomator')).toList();
    expect(dumps, hasLength(2));
    expect(dumps.first.last, isNot(dumps.last.last));
    d.calls.clear();
    d.interruptedDumps = 2;
    await expectLater(read(), throwsA(isA<AndroidHierarchyInterrupted>()));
    expect(d.calls.where((c) => c.contains('uiautomator')), hasLength(2));
    expect(
      d.calls.any(
        (c) => c.contains('input') || c.contains('am') || c.contains('install'),
      ),
      isFalse,
    );
  });
  test('scrolls the selected app list in both directions and rejects a changed activity', () async {
    final device = _Device();
    final png = Uint8List(33);
    ByteData.sublistView(png)
      ..setUint32(16, 600)
      ..setUint32(20, 1000);
    final screen = (
      serial: 'serial1',
      package: device.package,
      captured: DateTime.now(),
      png: png,
      selectors: <AndroidSelector>[],
      display: '',
    );
    device.hierarchy =
        '<hierarchy><node package="org.other" scrollable="true" bounds="[0,0][600,1000]"/>'
        '<node package="org.example.qa" scrollable="true" class="android.widget.HorizontalScrollView" bounds="[0,0][600,1000]"/>'
        '<node package="org.example.qa" scrollable="true" bounds="[0,100][600,900]"/></hierarchy>';
    await device.scrollList(screen, forward: true);
    await device.scrollList(screen, forward: false);
    final gestures = device.calls.where((c) => c.contains('swipe')).toList();
    expect(gestures.map((c) => c.skip(5).toList()).toList(), [
      ['300', '740', '300', '260', '420'],
      ['300', '260', '300', '740', '420'],
    ]);
    device.switchAfterDump = true;
    await expectLater(
      device.scrollList(screen, forward: true),
      throwsFormatException,
    );
    expect(device.calls.where((c) => c.contains('swipe')).length, 2);
  });
  test('ADB re-reads one exact attribute without launching an app or exposing foreign or protected text', () async {
    const target = 'org.example.qa';
    const selector = (
      strategy: AndroidSelectorStrategy.accessibilityId,
      value: 'start',
    );
    final device = _Device();
    Future<AndroidTextObservation> observe(
      String nodes,
      String expected, {
      AndroidTextField field = AndroidTextField.visibleText,
    }) {
      device.hierarchy = '<hierarchy>$nodes</hierarchy>';
      return device.checkCurrentText(
        'serial1',
        target,
        selector,
        expected,
        field: field,
      );
    }

    const node =
        '<node package="$target" resource-id="other" content-desc="start" class="android.widget.Button" text="A &amp; B "/>';
    final found = await observe(node, 'A & B ');
    expect(found.status, AndroidTextStatus.matched);
    expect(found.actual, 'A & B ');
    expect(found.elementClass, 'android.widget.Button');
    expect((await observe(node, 'A & B')).status, AndroidTextStatus.mismatched);
    expect((await observe(node, 'start')).status, AndroidTextStatus.mismatched);
    final accessible = await observe(
      node,
      'start',
      field: AndroidTextField.accessibilityLabel,
    );
    expect(accessible.status, AndroidTextStatus.matched);
    expect(accessible.field.attribute, 'content-desc');
    expect(
      (await observe(
        '<node package="$target" content-desc="start" text=""/>',
        'start',
      )).actual,
      '',
    );
    expect(
      (await observe(
        '<node package="$target" content-desc="start"/>',
        'start',
      )).status,
      AndroidTextStatus.unavailableText,
    );
    final foreign = node.replaceFirst(target, 'org.other.app');
    expect(
      (await observe(foreign, 'A & B ')).status,
      AndroidTextStatus.notFound,
    );
    final ambiguous = await observe(node + foreign, 'A & B ');
    expect(ambiguous.status, AndroidTextStatus.ambiguous);
    expect(ambiguous.matches, 2);
    expect(ambiguous.actual, isNull);
    final hidden = await observe(
      node.replaceFirst('text=', 'password="true" text='),
      'A & B ',
    );
    expect(hidden.status, AndroidTextStatus.protectedElement);
    expect(hidden.actual, isNull);
    device.switchAfterDump = true;
    expect(
      (await observe(node, 'A & B ')).status,
      AndroidTextStatus.screenChanged,
    );
    device.nextPackage = 'org.other.app';
    final changed = await observe(node, 'A & B ');
    expect(changed.status, AndroidTextStatus.wrongApp);
    expect(changed.foregroundPackage, 'org.other.app');
    expect(changed.actual, isNull);
    final dumps = device.calls.where((c) => c.contains('uiautomator')).length;
    expect((await observe(node, 'A & B ')).status, AndroidTextStatus.wrongApp);
    expect(device.calls.where((c) => c.contains('uiautomator')).length, dumps);
    expect(device.calls.where((c) => c.contains('rm')).length, dumps);
    expect(
      device.calls.expand((c) => c),
      isNot(
        anyOf(contains('install'), contains('input'), contains('screencap')),
      ),
    );
  });
  test(
    'a locked handset reports the recovery action before reading any screen',
    () async {
      final device = _Device()..locked = true;
      if (Platform.isWindows) {
        final server = LocalAppiumServer(inspector: device);
        addTearDown(server.dispose);
        await expectLater(
          server.ensureFor({
            'endpoint': 'http://127.0.0.1:4723',
            'capabilities': {
              'appium:udid': 'serial1',
              'appium:uiautomator2ServerInstallTimeout': 120000,
            },
          }, Directory.systemTemp.path),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'unlock instruction',
              contains('잠금'),
            ),
          ),
        );
      }
      await expectLater(
        device.inspect('serial1', device.package),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('잠금'),
          ),
        ),
      );
      expect(
        device.calls.any(
          (args) => args.contains('uiautomator') || args.contains('screencap'),
        ),
        isFalse,
      );
      device.locked = false;
      expect(
        (await device.inspect('serial1', device.package)).package,
        device.package,
      );
    },
  );
  test('a same-package activity switch cannot pair old elements with a new screenshot', () async {
    final device = _Device()..switchActivity = true;
    await expectLater(
      device.inspect('serial1', device.package),
      throwsFormatException,
    );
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
    await vm.checkCurrentText();
    expect(vm.textObservation?.status, AndroidTextStatus.matched);
    vm.setExpected('다른 기대 결과');
    expect(vm.textObservation, isNull);
    await vm.checkCurrentText();
    expect(vm.textObservation?.status, AndroidTextStatus.mismatched);
    vm.selectObservationField(AndroidTextField.accessibilityLabel);
    expect(vm.textObservation, isNull);
    expect(vm.canCreate, isFalse);
    expect(vm.canCheckCurrentText, isTrue);
    vm.selectObservationField(AndroidTextField.visibleText);
    vm.setExpected('요구사항 제목');
    await vm.checkCurrentText();
    await vm.create(
      (name, source, config) => ws.createQa(name, source, appiumConfig: config),
    );
    expect(vm.error, isNull);
    final source = jsonDecode(ws.qa!.source);
    expect(source['flow']['nodes'][2]['params']['expected'], '요구사항 제목');
    expect(source['target']['launchTargets']['app'], 'org.example.qa');
    final config = jsonDecode(await File(ws.qa!.appiumConfig!).readAsString());
    expect(config['capabilities']['appium:udid'], 'serial1');
    expect(config['capabilities']['appium:noReset'], isTrue);
    expect(
      config['capabilities']['appium:uiautomator2ServerInstallTimeout'],
      120000,
    );
    expect(config['requestTimeoutMs'], 120000);
    expect(
      device.calls
          .where((args) => args.first != 'devices')
          .every((args) => args.take(2).join(' ') == '-s serial1'),
      isTrue,
    );
    device.changed = true;
    await vm.inspect();
    expect(vm.textObservation, isNull);
    expect(vm.error, contains('org.example.qa'));
    expect(vm.screen, isNull);
    device.devicesText += 'serial2 device model:Other\n';
    vm.chooseDevice(null);
    await vm.refresh();
    expect(vm.serial, isNull);
  });
}
