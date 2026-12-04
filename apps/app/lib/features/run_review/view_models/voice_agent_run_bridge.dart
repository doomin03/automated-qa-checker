import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../models/voice_qa_plan.dart';
import 'voice_qa_view_model.dart';

/// One explicitly armed terminal session can request the reviewed project
/// plan on the selected handset. A request never supplies executable code.
class VoiceAgentRunBridge extends ChangeNotifier {
  VoiceAgentRunBridge(this.voice);
  final VoiceQaViewModel voice;
  Directory? _directory;
  VoiceQaPlan? _plan;
  final _seen = <String>{};
  int _epoch = 0;
  String _token = '', _revision = '', _lastPayload = '';
  Timer? _timer;
  Future<void>? _pending, _arming, _disarming;
  bool _enabled = false, _closed = false, _ownsRun = false;
  String? issue;
  bool get enabled => _enabled;
  bool get running => _ownsRun;
  String? get device => voice.serial;
  String get revision => _revision;
  String? get currentPlan => _plan?.name;

  void _notify() {
    if (!_closed) notifyListeners();
  }

  bool _active(int epoch) => !_closed && _enabled && epoch == _epoch;
  String _path(String value) =>
      Platform.isWindows ? value.replaceAll('/', '\\').toLowerCase() : value;

  Future<void> _checkDir(Directory dir) async {
    if (!dir.isAbsolute ||
        await FileSystemEntity.type(dir.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        _path(await dir.resolveSymbolicLinks()) != _path(dir.path)) {
      throw const FormatException('열려 있는 에이전트 작업 폴더를 다시 확인하세요.');
    }
  }

  Future<String?> _read(Directory dir, String name, int limit) async {
    await _checkDir(dir);
    final file = File('${dir.path}/$name');
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.file ||
        _path(File(await file.resolveSymbolicLinks()).parent.path) !=
            _path(dir.path)) {
      throw FormatException('$name 일반 파일을 확인하세요.');
    }
    final handle = await file.open();
    try {
      final len = await handle.length();
      if (len > limit) throw FormatException('$name 크기 한도를 초과했습니다.');
      final bytes = await handle.read(len);
      if (bytes.length != len || (await handle.read(1)).isNotEmpty) {
        throw const FormatException('요청 파일 작성 중입니다.');
      }
      return utf8.decode(bytes);
    } finally {
      await handle.close();
    }
  }

  Future<void> _write(
    Directory dir,
    String name,
    Map<String, dynamic> value,
  ) async {
    await _checkDir(dir);
    final out = File('${dir.path}/$name');
    final type = await FileSystemEntity.type(out.path, followLinks: false);
    if (type != FileSystemEntityType.notFound &&
        type != FileSystemEntityType.file) {
      throw FormatException('$name 결과 경로를 확인하세요.');
    }
    final stage = File('${dir.path}/.voice-${newVoiceId()}.tmp');
    await stage.create(exclusive: true);
    try {
      await stage.writeAsString(
        const JsonEncoder.withIndent('  ').convert(value),
        flush: true,
      );
      await stage.rename(out.path);
    } finally {
      if (await stage.exists()) await stage.delete();
    }
  }

  Future<void> enable(String directory, VoiceQaPlan approved) {
    if (_arming != null || _disarming != null) {
      return Future.error(StateError('실행 권한 변경이 진행 중입니다.'));
    }
    final job = _enable(directory, approved);
    _arming = job;
    return job.whenComplete(() => _arming = null);
  }

  Future<void> _enable(String directory, VoiceQaPlan approved) async {
    if (_closed) throw StateError('닫힌 음성 QA 터미널입니다.');
    if (device == null || device!.isEmpty) {
      throw const FormatException('실행 기기를 먼저 선택하세요.');
    }
    if (enabled || _pending != null) throw StateError('기존 실행 허용을 먼저 해제하세요.');
    final epoch = ++_epoch;
    final dir = Directory(directory);
    await _checkDir(dir);
    final saved = await voice.readPlan(approved.id);
    final draft = await _read(dir, 'voice-plan.json', 1024 * 1024);
    final existingRequest = await _read(dir, 'run-request.json', 8192);
    if (draft == null ||
        VoiceQaPlan.read(jsonDecode(draft)).canonical != approved.canonical ||
        saved.canonical != approved.canonical) {
      throw const FormatException(
        '작업 사본과 저장한 계획이 다릅니다. 변경 확인을 거쳐 프로젝트에 적용하세요.',
      );
    }
    if (epoch != _epoch || _closed) return;
    _directory = dir;
    _plan = approved;
    _token = newVoiceId();
    _seen.clear();
    _lastPayload = existingRequest ?? '';
    _revision = sha256.convert(utf8.encode(approved.canonical)).toString();
    await _write(dir, 'run-session.json', {
      'schemaVersion': 'qa.voice-run-session/v1',
      'enabled': true,
      'plan': approved.name,
      'package': approved.package,
      'instructions': 'Only upon a request to run this voice QA, copy requestTemplate to run-request.json with a fresh nonce (ASCII letters, digits, hyphen, underscore; max 80). Write UTF-8 JSON atomically. Wait for run-result.json with the same nonce. One outstanding request at a time. For plan edits use the Checker apply UI and obtain execution permission for the saved revision again. Only device UI observations count as evidence.',
      'requestTemplate': {
        'schemaVersion': 'qa.voice-run-request/v1',
        'sessionToken': _token,
        'planId': approved.id,
        'revision': _revision,
        'device': device,
        'nonce': newVoiceId(),
      },
    });
    if (epoch != _epoch || _closed) {
      await _write(dir, 'run-session.json', {
        'schemaVersion': 'qa.voice-run-session/v1',
        'enabled': false,
      });
      return;
    }
    _enabled = true;
    issue = null;
    _timer = Timer.periodic(
      const Duration(milliseconds: 400),
      (_) => unawaited(poll()),
    );
    _notify();
  }

  Future<void> poll() {
    if (!enabled || _closed) return Future.value();
    final current = _pending;
    if (current != null) return current;
    final job = _process(_epoch);
    _pending = job;
    return job.whenComplete(() {
      if (identical(_pending, job)) _pending = null;
    });
  }

  Future<void> _process(int epoch) async {
    final dir = _directory!, plan = _plan!;
    String? nonce;
    Future<void> report(
      String status,
      String message, [
      Map<String, dynamic> extra = const {},
    ]) async {
      await _write(dir, 'run-result.json', {
        'schemaVersion': 'qa.voice-run-result/v1',
        'nonce': nonce,
        'planId': plan.id,
        'revision': _revision,
        'status': status,
        'summary': message,
        'reportedAt': DateTime.now().toUtc().toIso8601String(),
        ...extra,
      });
    }

    try {
      final request = await _read(dir, 'run-request.json', 8192);
      if (request == null || !_active(epoch) || request == _lastPayload) return;
      _lastPayload = request;
      final data = jsonDecode(request);
      if (data is! Map<String, dynamic> ||
          data['schemaVersion'] != 'qa.voice-run-request/v1' ||
          data['nonce'] is! String ||
          !RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(data['nonce'])) {
        throw const FormatException('run-session.json의 요청 형식과 새 nonce를 사용하세요.');
      }
      nonce = data['nonce'];
      if (data['sessionToken'] != _token ||
          data['planId'] != plan.id ||
          data['revision'] != _revision ||
          data['device'] != device ||
          data.keys.any(
            (key) => !const {
              'schemaVersion',
              'nonce',
              'sessionToken',
              'planId',
              'revision',
              'device',
            }.contains(key),
          )) {
        throw const FormatException('요청 대상이 허용된 세션·기기·계획 버전과 다릅니다.');
      }
      if (!_seen.add(nonce!)) return;
      final current = await voice.readPlan(plan.id);
      final draft = await _read(dir, 'voice-plan.json', 1024 * 1024);
      if (!_active(epoch)) return;
      if (current.canonical != plan.canonical ||
          draft == null ||
          VoiceQaPlan.read(jsonDecode(draft)).canonical != plan.canonical) {
        throw const FormatException(
          '미적용 변경이 있거나 저장된 계획이 바뀌었습니다. 검토 후 다시 허용하세요.',
        );
      }
      if (voice.running) throw StateError('다른 음성 검사가 실행 중입니다.');
      issue = null;
      _ownsRun = true;
      _notify();
      // run() sets its ownership synchronously before returning its Future.
      // disable() can join cancellation even while preflight is awaiting I/O.
      try {
        await voice.run(plan);
      } finally {
        _ownsRun = false;
        _notify();
      }
      final receipt = voice.lastReceipt;
      if (receipt == null || voice.observedPlan != plan.canonical) {
        throw StateError('실행 기록을 확인할 수 없습니다.');
      }
      final events = receipt['events'] as List;
      await report(receipt['status'] as String, receipt['summary'] as String, {
        'startedAt': receipt['startedAt'],
        'finishedAt': receipt['finishedAt'],
        'receipt':
            'audio-qa/runs/${File(voice.receiptPath).uri.pathSegments.last}',
        'steps': [
          for (final event in events)
            {
              'index': event['index'],
              'kind': event['step']['kind'],
              if (event['observation'] != null)
                'observation': event['observation'],
              if (event['matches'] != null) 'matches': event['matches'],
              if (event['finishedAt'] != null)
                'finishedAt': event['finishedAt'],
            },
        ],
      });
    } catch (e) {
      if (!_active(epoch)) return;
      final message = e is FormatException ? e.message : e.toString();
      if (message != issue) {
        issue = message;
        _notify();
      }
      try {
        await report('blocked', message);
      } on FileSystemException {
        /* A closed terminal retains no request target. */
      } on FormatException {
        /* Never follow an invalid result path. */
      }
    }
  }

  Future<void> disable() {
    final current = _disarming;
    if (current != null) return current;
    final job = _disable();
    _disarming = job;
    return job.whenComplete(() => _disarming = null);
  }

  Future<void> _disable() async {
    ++_epoch;
    _enabled = false;
    _timer?.cancel();
    _timer = null;
    _notify();
    try {
      await _arming;
    } catch (_) {
      // The enable caller already receives its failure.
    }
    try {
      if (_ownsRun) await voice.stop();
    } finally {
      await _pending;
    }
    final dir = _directory;
    if (dir != null) {
      await _write(dir, 'run-session.json', {
        'schemaVersion': 'qa.voice-run-session/v1',
        'enabled': false,
      });
    }
    _directory = null;
    _plan = null;
  }

  Future<void> close() {
    _closed = true;
    return disable();
  }
}
