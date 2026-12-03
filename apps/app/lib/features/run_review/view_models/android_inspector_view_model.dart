import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../project_workspace/repositories/workspace_repository.dart';
import '../services/android_inspector_service.dart';
import '../services/android_golden_service.dart';

typedef AndroidApkSelection = ({String path, String serial, String digest});

class AndroidInspectorViewModel extends ChangeNotifier {
  AndroidInspectorViewModel(this.service, this.workspace, this.projectId);
  final AndroidInspectorService service;
  final WorkspaceRepository workspace;
  final String projectId;
  List<AndroidDevice> devices = [];
  String? serial, error, saved;
  AndroidApkSelection? pendingApk;
  String? installMessage;
  AndroidSelector? selected;
  String package = '', expected = '';
  DeviceScreen? screen;
  List<({String id, String name})> goldens = [];
  String? goldenId, comparison, comparisonPath;
  Uint8List? diff;
  bool busy = false, _closed = false;

  Future<void> operate(Future<void> Function() action) async {
    if (busy || _closed) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } catch (e) {
      error = e is FormatException ? e.message : e.toString();
    } finally {
      busy = false;
      if (!_closed) notifyListeners();
    }
  }

  void _clear() {
    screen = null;
    saved = null;
    selected = null;
    expected = '';
    goldens = [];
    goldenId = null;
    _clearComparison();
  }

  void chooseDevice(String? value) {
    if (busy) return;
    serial = value;
    pendingApk = null;
    installMessage = null;
    package = '';
    error = null;
    _clear();
    notifyListeners();
  }

  void setPackage(String value) {
    if (busy || package == value) return;
    package = value;
    error = null;
    _clear();
    notifyListeners();
  }

  void selectId(String? value) => select(
    value == null ? null : (strategy: AndroidSelectorStrategy.id, value: value),
  );

  void select(AndroidSelector? value) {
    if (busy) return;
    selected = screen?.selectors.contains(value) == true ? value : null;
    expected = '';
    notifyListeners();
  }

  void setExpected(String value) {
    expected = value;
    notifyListeners();
  }

  Future<void> refresh() => operate(() async {
    pendingApk = null;
    installMessage = null;
    _clear();
    package = '';
    final previous = serial;
    serial = null;
    devices = [];
    devices = await service.devices();
    final online = devices.where((d) => d.state == 'device').toList();
    if (online.any((d) => d.serial == previous)) {
      serial = previous;
    } else if (online.length == 1) {
      serial = online.single.serial;
    }
  });

  Future<void> chooseApk() => operate(() async {
    pendingApk = null;
    installMessage = null;
    final device = serial;
    if (device == null) throw const FormatException('연결된 기기를 먼저 선택하세요.');
    final path = await service.chooseApk();
    if (path == null || _closed) return;
    final digest = await service.apkDigest(path);
    if (!_closed) pendingApk = (path: path, serial: device, digest: digest);
  });

  Future<void> installApk(AndroidApkSelection reviewed) => operate(() async {
    final choice = pendingApk;
    if (choice == null || choice != reviewed || choice.serial != serial) {
      throw const FormatException('설치할 APK와 대상 기기를 다시 선택하세요.');
    }
    pendingApk = null;
    installMessage = null;
    if (await service.apkDigest(choice.path) != choice.digest) {
      throw const FormatException('선택한 뒤 APK 파일이 변경되었습니다. 파일을 다시 선택하세요.');
    }
    if (_closed) return;
    _clear();
    package = '';
    await service.installApk(choice.serial, choice.path);
    installMessage = '설치 완료 · 기기에서 앱을 연 뒤 전면 앱을 확인하세요.';
  });

  Future<void> identify() => operate(() async {
    _clear();
    package = '';
    package = await service.foreground(serial!);
  });
  Future<void> inspect() => operate(() async {
    final previous = goldenId;
    _clear();
    goldenId = previous;
    screen = await service.inspect(serial!, package.trim());
    goldens = await workspace.androidGoldens(projectId, screen!.package);
    goldenId = previous == null
        ? goldens.singleOrNull?.id
        : goldens.where((g) => g.id == previous).firstOrNull?.id;
  });

  void _clearComparison() {
    comparison = null;
    comparisonPath = null;
    diff = null;
  }

  void selectGolden(String? id) {
    if (busy) return;
    goldenId = id;
    _clearComparison();
    notifyListeners();
  }

  Map<String, Object> _metadata(DeviceScreen s) => {
    'package': s.package,
    'device': s.serial,
    'display': s.display,
    'capturedAt': s.captured.toIso8601String(),
  };

  Future<void> approveGolden(String name, String bounds) => operate(() async {
    final s = screen!;
    if (s.display.isEmpty) {
      throw const FormatException('기기 표시 조건을 확인할 수 없어 기준 승인을 보류했습니다.');
    }
    if (name.trim().isEmpty || name.trim().length > 100) {
      throw const FormatException('기준 이름을 1~100자로 입력하세요.');
    }
    final area = AndroidGoldenService.region(bounds, s.png);
    final path = await workspace.androidEvidence(projectId, s.png, {
      ..._metadata(s),
      'kind': 'android-golden',
      'name': name.trim(),
      'bounds': '${area.x},${area.y},${area.width},${area.height}',
      'approvedAt': DateTime.now().toUtc().toIso8601String(),
    });
    goldens = await workspace.androidGoldens(projectId, s.package);
    goldenId = path.split(RegExp(r'[/\\]')).last;
    _clearComparison();
    comparison = '기준 화면을 승인했습니다. 다시 캡처한 뒤 비교하세요.';
  });

  Future<void> compareGolden() => operate(() async {
    _clearComparison();
    final s = screen!, id = goldenId;
    if (id == null) throw const FormatException('비교할 기준을 선택하세요.');
    final approved = await workspace.androidGolden(projectId, id);
    final data = approved.data;
    if (s.display.isEmpty ||
        data['package'] != s.package ||
        data['device'] != s.serial ||
        data['display'] != s.display) {
      throw const FormatException('앱·기기·OS·화면 표시 조건이 기준과 달라 비교를 보류했습니다.');
    }
    if (data['capturedAt'] == s.captured.toIso8601String()) {
      throw const FormatException('승인에 사용한 캡처입니다. 화면·요소 확인으로 다시 촬영하세요.');
    }
    final result = await AndroidGoldenService.compare(
      Uint8List.fromList(approved.png),
      s.png,
      data['bounds'] as String,
    );
    final outcome = result.changed == 0 ? 'passed' : 'failed';
    comparisonPath = await workspace.androidEvidence(projectId, s.png, {
      ..._metadata(s),
      'kind': 'android-golden-comparison',
      'outcome': outcome,
      'baseline': id,
      'baselineSha256': data['sha256'] as String,
      'bounds': data['bounds'] as String,
      'changed': result.changed,
      'total': result.total,
    }, diff: result.png);
    diff = result.png;
    comparison =
        '${result.changed == 0 ? '통과' : '차이 발견'} · ${result.total}픽셀 중 ${result.changed}픽셀 변경';
  });
  Future<void> saveEvidence() => operate(() async {
    final s = screen!;
    saved = await workspace.androidEvidence(projectId, s.png, {
      'kind': 'android-inspection',
      'capturedAt': s.captured.toIso8601String(),
      'package': s.package,
      'device': s.serial,
    });
  });

  bool get canCreate =>
      screen != null &&
      selected != null &&
      expected.trim().isNotEmpty &&
      expected.length <= 4096;

  // Use the engine's public Blueprint contract for execution in the existing editor.
  String scenario() {
    if (!canCreate) throw const FormatException('검사할 요소와 기대 문구를 선택하세요.');
    final target = screen!.package;
    return const JsonEncoder.withIndent('  ').convert({
      'schemaVersion': 'qa.blueprint/v1',
      'id': 'android-screen-check',
      'name': 'Android 화면 문구 확인',
      'target': {
        'schemaVersion': 'qa.target/v1',
        'id': 'android-app',
        'platform': 'android',
        'environment': 'local',
        'launchTargets': {'app': target},
      },
      'selectors': {
        'schemaVersion': 'qa.selectors/v1',
        'id': 'android-screen',
        'selectors': {
          'label': {
            'android': {
              'strategy': selected!.strategy.name,
              'value': selected!.value,
            },
          },
        },
      },
      'flow': {
        'schemaVersion': 'qa.flow/v1',
        'id': 'screen-check',
        'entryNode': 'start',
        'variables': {},
        'nodes': [
          {'id': 'start', 'type': 'start'},
          {
            'id': 'open',
            'type': 'action',
            'action': 'launch',
            'params': {'target': 'app'},
          },
          {
            'id': 'check',
            'type': 'assertion',
            'action': 'assertText',
            'params': {'selector': 'label', 'expected': expected},
            'timeoutMs': 5000,
          },
          {
            'id': 'capture',
            'type': 'action',
            'action': 'screenshot',
            'params': {},
          },
          {'id': 'end', 'type': 'end'},
        ],
        'edges': [
          {'from': 'start', 'to': 'open'},
          {'from': 'open', 'to': 'check'},
          {'from': 'check', 'to': 'capture'},
          {'from': 'capture', 'to': 'end'},
        ],
      },
    });
  }

  Future<void> create(Future<bool> Function(String, String, String) accept) =>
      operate(() async {
        final draft = scenario();
        final inspected = screen!;
        if (await service.foreground(inspected.serial) != inspected.package) {
          _clear();
          throw const FormatException('표시 중인 앱이 바뀌었습니다. 대상 앱을 다시 검사하세요.');
        }
        final config = await workspace.androidConfig(inspected.serial);
        if (_closed) return;
        if (!await accept('Android · ${screen!.package}', draft, config)) {
          throw const FormatException('QA를 저장하지 못했습니다. 대상 프로젝트와 현재 작업을 확인하세요.');
        }
      });

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
