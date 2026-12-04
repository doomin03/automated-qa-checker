import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

import '../services/android_inspector_service.dart';
import '../services/android_journey_recorder.dart';

typedef JourneyTarget = ({
  String projectRoot,
  String projectId,
  String? qaId,
  String serial,
  String package,
});
typedef _Permission = ({JourneyTarget target, String config, String snapshot});

class JourneyRecordingViewModel extends ChangeNotifier {
  JourneyRecordingViewModel(this.recorder);
  final AndroidJourneyRecorder recorder;
  _Permission? _permission;
  AndroidJourneySession? _session;
  JourneyTarget? target;
  bool automatic = false, _closed = false;
  Future<void>? _opening, _stopping;
  String? issue;
  AndroidJourneyReceipt? last;
  bool get working => _opening != null || _stopping != null;
  bool get active => _session != null;
  bool get capturing => _session?.active == true;
  bool get occupied => working || active;
  JourneyTarget? get armed => _permission?.target;
  void _notify() {
    if (!_closed) notifyListeners();
  }

  static bool canLinkManual(String source, String package) =>
      packageFromSource(source) == package;

  static String? packageFromSource(String source) {
    try {
      final text = source.trim();
      if (text.startsWith('<')) {
        final root = XmlDocument.parse(text).rootElement;
        if (root.name.local != 'blueprint') return null;
        final variables = root.getElement('flow')?.getElement('variables');
        final target = root.getElement('target');
        if (target == null) return null;
        return _package({
          'target': jsonDecode(target.innerText),
          'flow': {
            if (variables != null) 'variables': jsonDecode(variables.innerText),
          },
        });
      }
      return _package(jsonDecode(text));
    } on FormatException {
      return null;
    } on XmlException {
      return null;
    } on TypeError {
      return null;
    }
  }

  static Future<JourneyTarget> fromPlan({
    required String projectRoot,
    required String projectId,
    required String qaId,
    required String config,
    required Map<String, dynamic> plan,
  }) async {
    final package = _package(plan['blueprint']);
    final serial = await configuredSerial(config);
    return (
      projectRoot: projectRoot,
      projectId: projectId,
      qaId: qaId,
      package: package,
      serial: serial,
    );
  }

  static String _package(dynamic blueprint) {
    if (blueprint is! Map ||
        blueprint['target'] is! Map ||
        blueprint['target']['platform'] != 'android') {
      throw const FormatException('검증된 Android QA에서 자동 녹화를 설정하세요.');
    }
    final target = blueprint['target'] as Map, flow = blueprint['flow'];
    final profile = target['profile'];
    final variables = flow is Map ? flow['variables'] : null;
    if ((profile is Map && profile['sensitive'] == true) ||
        (variables is Map &&
            variables.values.any((v) => v is Map && v['from'] == 'secret'))) {
      throw const FormatException('민감 정보 보호가 설정된 QA의 화면은 녹화할 수 없습니다.');
    }
    final launches = target['launchTargets'];
    final packages = launches is Map
        ? launches.values.whereType<String>().toSet()
        : <String>{};
    if (packages.length != 1 ||
        !AndroidInspectorService.validPackage(packages.single)) {
      throw const FormatException('한 앱을 대상으로 하는 Android QA를 선택하세요.');
    }
    return packages.single;
  }

  static Future<String> configuredSerial(String config) async {
    final f = File(config);
    if (config.isEmpty ||
        !f.isAbsolute ||
        await FileSystemEntity.type(f.path, followLinks: false) !=
            FileSystemEntityType.file) {
      throw const FormatException('이 QA의 로컬 Appium 설정 파일을 확인하세요.');
    }
    final h = await f.open();
    late final List<int> bytes;
    try {
      bytes = await h.read(65537);
    } finally {
      await h.close();
    }
    if (bytes.length > 65536) {
      throw const FormatException('Appium 설정 파일 크기를 확인하세요.');
    }
    final value = jsonDecode(utf8.decode(bytes));
    final endpoint = value is Map && value['endpoint'] is String
        ? Uri.tryParse(value['endpoint'])
        : null;
    final caps = value is Map ? value['capabilities'] : null;
    final serial = caps is Map ? caps['appium:udid'] : null;
    if (endpoint == null ||
        !{'127.0.0.1', 'localhost', '::1'}.contains(endpoint.host) ||
        serial is! String ||
        serial.isEmpty) {
      throw const FormatException(
        '녹화하려면 이 PC의 Appium 주소와 명시한 Android 기기 ID가 필요합니다.',
      );
    }
    return serial;
  }

  void arm(JourneyTarget value, String config, String snapshot) {
    if (_closed || occupied || snapshot.isEmpty) {
      throw StateError('진행 중인 녹화를 먼저 마치세요.');
    }
    _permission = (target: value, config: config, snapshot: snapshot);
    issue = null;
    _notify();
  }

  void disarm() {
    if (_permission != null) {
      _permission = null;
      _notify();
    }
  }

  Future<void> startManual(JourneyTarget value) {
    disarm();
    return _start(value, false);
  }

  Future<bool> startForRun({
    required String projectRoot,
    required String projectId,
    required String qaId,
    required String config,
    required Map<String, dynamic> plan,
  }) async {
    final permission = _permission;
    if (permission == null ||
        permission.target.projectId != projectId ||
        permission.target.qaId != qaId) {
      return false;
    }
    target = permission.target;
    disarm();
    try {
      final actual = await fromPlan(
        projectRoot: projectRoot,
        projectId: projectId,
        qaId: qaId,
        config: config,
        plan: plan,
      );
      if (actual != permission.target ||
          config != permission.config ||
          plan['blueprintSnapshotHash'] != permission.snapshot) {
        throw const FormatException('녹화 대상으로 확인한 QA·앱·기기 설정이 바뀌었습니다.');
      }
      await _start(actual, true);
      return active && automatic;
    } catch (e) {
      issue = '자동 녹화 시작 실패 · $e';
      _notify();
      return false;
    }
  }

  Future<void> _start(JourneyTarget value, bool auto) {
    if (_closed || occupied) throw StateError('진행 중인 녹화를 먼저 마치세요.');
    target = value;
    automatic = auto;
    issue = null;
    last = null;
    final job = _open(value, auto);
    _opening = job;
    _notify();
    return job.whenComplete(() {
      _opening = null;
      _notify();
    });
  }

  Future<void> _open(JourneyTarget v, bool auto) async {
    try {
      final session = await recorder.start(
        projectRoot: v.projectRoot,
        projectId: v.projectId,
        serial: v.serial,
        package: v.package,
        qaId: v.qaId,
        phase: auto ? 'engine' : 'manual',
      );
      _session = session;
      unawaited(
        session.captureEnded.whenComplete(() {
          if (identical(_session, session)) _notify();
        }),
      );
    } catch (e) {
      issue = '녹화 시작 실패 · $e';
      automatic = false;
      rethrow;
    }
  }

  Future<void> stop({
    required String outcome,
    String? runId,
    String? phase,
    bool captureFailure = false,
  }) {
    if (_stopping case final job?) return job;
    if (!active && _opening == null) return Future.value();
    final job = _finish(outcome, runId, phase, captureFailure);
    _stopping = job;
    _notify();
    return job.whenComplete(() {
      _stopping = null;
      _notify();
    });
  }

  Future<void> _finish(
    String outcome,
    String? runId,
    String? phase,
    bool captureFailure,
  ) async {
    try {
      await _opening;
      final session = _session;
      if (session != null) {
        last = await session.finish(
          outcome: outcome,
          runId: runId,
          phase: phase ?? (automatic ? 'engine' : 'manual'),
          captureFailure: captureFailure,
        );
        issue = last!.issues.isEmpty ? null : last!.issues.join('\n');
      }
    } catch (e) {
      issue = '녹화 마무리 실패 · $e';
    } finally {
      _session = null;
      automatic = false;
      _notify();
    }
  }

  Future<void> close() async {
    _closed = true;
    _permission = null;
    await stop(outcome: 'cancelled');
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}
