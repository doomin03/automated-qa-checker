import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'android_inspector_service.dart';
import 'android_recording_segment.dart';

final _sessionName = RegExp(r'^[a-f0-9]{32}$');
final _fileName = RegExp(r'^(?:part-[0-9]{3}\.mp4|failure\.png)$');
final _identity = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,127}$');
const _maxMediaFile = 72 * 1024 * 1024;

String _token() => List.generate(
  16,
  (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();
String _pathKey(String path) =>
    Platform.isWindows ? path.replaceAll('/', '\\').toLowerCase() : path;
Future<void> _ordinaryDirectory(Directory dir) async {
  if (!dir.isAbsolute ||
      await FileSystemEntity.type(dir.path, followLinks: false) !=
          FileSystemEntityType.directory ||
      _pathKey(await dir.resolveSymbolicLinks()) !=
          _pathKey(dir.absolute.path)) {
    throw const FormatException('프로젝트 녹화 폴더의 실제 경로를 확인하세요.');
  }
}

Future<void> _ordinaryFile(File file, int max) async {
  if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file ||
      _pathKey(await file.resolveSymbolicLinks()) !=
          _pathKey(file.absolute.path) ||
      await file.length() > max) {
    throw const FormatException('녹화 증거의 위치나 크기가 변경됐습니다.');
  }
}

String _phase(String phase) {
  if (phase.trim().isEmpty ||
      phase.length > 64 ||
      RegExp(r'[\x00-\x1f\x7f]').hasMatch(phase)) {
    throw const FormatException('녹화 단계 이름을 확인하세요.');
  }
  return phase;
}

class AndroidJourneyReceipt {
  AndroidJourneyReceipt._(this.directory, this._data);
  final String directory;
  final Map<String, dynamic> _data;
  String get metadataPath => '$directory/recording.json';
  String get projectId => _data['projectId'];
  String? get qaId => _data['qaId'];
  String? get runId => _data['runId'];
  String get serial => _data['serial'];
  String get package => _data['package'];
  String get phase => _data['phase'];
  String get outcome => _data['outcome'];
  String get status => _data['status'];
  DateTime get startedAt => DateTime.parse(_data['startedAt']).toUtc();
  List<String> get issues => List<String>.from(_data['issues']);
  List<dynamic> get _files => _data['files'];
  List<String> get videos => [
    for (final file in _files)
      if ((file['name'] as String).endsWith('.mp4'))
        '$directory/${file['name']}',
  ];
  String? get failurePng => _files.any((f) => f['name'] == 'failure.png')
      ? '$directory/failure.png'
      : null;

  Future<Uint8List> verifiedFailurePng() async {
    final info = _files.where((f) => f['name'] == 'failure.png').singleOrNull;
    if (info == null) throw const FormatException('기록된 실패 화면이 없습니다.');
    await _ordinaryDirectory(Directory(directory));
    final file = File('$directory/failure.png');
    const limit = 32 * 1024 * 1024;
    await _ordinaryFile(file, limit);
    final handle = await file.open();
    try {
      final count = await handle.length();
      if (count != info['bytes'] || count < 1 || count > limit) {
        throw const FormatException('실패 이미지 크기가 변경되었습니다.');
      }
      final bytes = await handle.read(count);
      if (bytes.length != count ||
          sha256.convert(bytes).toString() != info['sha256'] ||
          (await handle.read(1)).isNotEmpty) {
        throw const FormatException('실패 이미지의 내용이 변경되었습니다.');
      }
      return bytes;
    } finally {
      await handle.close();
    }
  }

  Future<String> verifiedFile(String absolutePath) async {
    final match = _files
        .where(
          (f) => _pathKey('$directory/${f['name']}') == _pathKey(absolutePath),
        )
        .singleOrNull;
    if (match == null || !_fileName.hasMatch(match['name'])) {
      throw const FormatException('이 기록에 포함된 증거를 선택하세요.');
    }
    await _ordinaryDirectory(Directory(directory));
    final file = File('$directory/${match['name']}');
    await _ordinaryFile(file, _maxMediaFile);
    if (await file.length() != match['bytes'] ||
        (await sha256.bind(file.openRead()).first).toString() !=
            match['sha256']) {
      throw const FormatException('녹화한 증거의 내용이 변경되었습니다.');
    }
    return file.path;
  }
}

class AndroidJourneyRecorder {
  static final _activeSerials = <String>{};
  AndroidJourneyRecorder(
    this.device, {
    this.segmentSeconds = 60,
    this.pollInterval = const Duration(milliseconds: 450),
  });
  final AndroidInspectorService device;
  final int segmentSeconds;
  final Duration pollInterval;

  Future<Directory> _base(String projectRoot, {bool create = false}) async {
    await _ordinaryDirectory(Directory(projectRoot));
    final base = Directory('$projectRoot/android-journeys');
    if (create &&
        await FileSystemEntity.type(base.path, followLinks: false) ==
            FileSystemEntityType.notFound) {
      await base.create();
    }
    return base;
  }

  Future<AndroidJourneySession> start({
    required String projectRoot,
    required String projectId,
    required String serial,
    required String package,
    String? qaId,
    String phase = 'journey',
  }) async {
    if (!_identity.hasMatch(projectId) ||
        (qaId != null && !_identity.hasMatch(qaId)) ||
        serial.isEmpty ||
        !AndroidInspectorService.validPackage(package) ||
        segmentSeconds < 1 ||
        segmentSeconds > 180 ||
        pollInterval <= Duration.zero) {
      throw const FormatException('녹화할 프로젝트와 연결된 기기·앱을 확인하세요.');
    }
    _phase(phase);
    if (!_activeSerials.add(serial)) {
      throw const FormatException('이 기기에는 이미 녹화 중인 QA가 있습니다.');
    }
    try {
      return await _start(projectRoot, projectId, serial, package, qaId, phase);
    } catch (_) {
      _activeSerials.remove(serial);
      rethrow;
    }
  }

  Future<AndroidJourneySession> _start(
    String projectRoot,
    String projectId,
    String serial,
    String package,
    String? qaId,
    String phase,
  ) async {
    await device.verifyJourneySurface(serial, package);
    final base = await _base(projectRoot, create: true);
    await _ordinaryDirectory(base);
    final dir = Directory('${base.path}/${_token()}');
    await dir.create();
    await _ordinaryDirectory(dir);
    final session = AndroidJourneySession._(
      this,
      dir,
      projectId,
      serial,
      package,
      qaId,
      phase,
    );
    try {
      final first = await device.beginJourneySegment(
        serial,
        _token(),
        segmentSeconds,
      );
      session._worker = session._record(first);
      return session;
    } catch (_) {
      await dir.delete();
      rethrow;
    }
  }

  Future<List<AndroidJourneyReceipt>> list({
    required String projectRoot,
    required String projectId,
    String? qaId,
  }) async {
    final base = await _base(projectRoot);
    if (await FileSystemEntity.type(base.path, followLinks: false) ==
        FileSystemEntityType.notFound) {
      return [];
    }
    await _ordinaryDirectory(base);
    final result = <AndroidJourneyReceipt>[];
    await for (final dir in base.list(followLinks: false)) {
      if (dir is! Directory ||
          !_sessionName.hasMatch(
            dir.uri.pathSegments.where((s) => s.isNotEmpty).last,
          )) {
        continue;
      }
      try {
        await _ordinaryDirectory(dir);
        final file = File('${dir.path}/recording.json');
        await _ordinaryFile(file, 128 * 1024);
        final data = jsonDecode(await file.readAsString());
        if (data is! Map<String, dynamic> ||
            data['schemaVersion'] != 'qa.android-journey/v1' ||
            data['projectId'] != projectId ||
            (qaId != null && data['qaId'] != qaId) ||
            data['serial'] is! String ||
            data['package'] is! String ||
            !AndroidInspectorService.validPackage(data['package']) ||
            data['phase'] is! String ||
            data['status'] is! String ||
            data['outcome'] is! String ||
            (data['qaId'] != null && data['qaId'] is! String) ||
            (data['runId'] != null && data['runId'] is! String) ||
            data['startedAt'] is! String ||
            DateTime.tryParse(data['startedAt']) == null ||
            data['issues'] is! List ||
            (data['issues'] as List).any((v) => v is! String) ||
            data['files'] is! List) {
          continue;
        }
        final files = data['files'] as List;
        if (files.length > 121 ||
            files.any(
              (m) =>
                  m is! Map ||
                  m['name'] is! String ||
                  !_fileName.hasMatch(m['name']) ||
                  m['sha256'] is! String ||
                  !RegExp(r'^[a-f0-9]{64}$').hasMatch(m['sha256']) ||
                  m['bytes'] is! int ||
                  m['bytes'] <= 0 ||
                  m['bytes'] > _maxMediaFile,
            ) ||
            files.map((f) => f['name']).toSet().length != files.length) {
          continue;
        }
        result.add(AndroidJourneyReceipt._(dir.path, data));
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      }
    }
    return result..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }
}

class AndroidJourneySession {
  AndroidJourneySession._(
    this._owner,
    this._dir,
    this.projectId,
    this.serial,
    this.package,
    this.qaId,
    this._startPhase,
  );
  final AndroidJourneyRecorder _owner;
  final Directory _dir;
  final String projectId, serial, package, _startPhase;
  final String? qaId;
  final _start = DateTime.now().toUtc();
  final _files = <Map<String, dynamic>>[];
  final _issues = <String>[];
  final _stop = Completer<void>();
  late Future<void> _worker;
  Future<AndroidJourneyReceipt>? _finishing;
  AndroidRecordingSegment? _current;
  bool _protected = false;
  bool get active => !_stop.isCompleted && !_protected && _issues.isEmpty;
  Future<void> get captureEnded => _worker;
  String get directory => _dir.path;

  Future<void> _record(AndroidRecordingSegment first) async {
    AndroidRecordingSegment? next = first;
    var stage = '기기 인코더 준비';
    try {
      while (next != null) {
        final segment = _current = next;
        next = null;
        final since = DateTime.now().toUtc();
        try {
          int? exit;
          final ended = segment.done.then((v) => exit = v);
          final interrupted = Future.any([ended, _stop.future]);
          while (!_stop.isCompleted && exit == null) {
            await Future.any([
              interrupted,
              Future<void>.delayed(_owner.pollInterval),
            ]);
            if (!_stop.isCompleted && exit == null) await _guard(full: false);
          }
          stage = '기기 인코더 정상 종료';
          await segment.stop();
          final code = await ended;
          final stoppedAt = DateTime.now().toUtc();
          if (code != 0 && code != 130) {
            final why = segment is AdbRecordingSegment
                ? segment.diagnostic
                : null;
            stage =
                '기기 screenrecord 종료 코드 $code${why == null ? '' : ' · $why'}';
            throw const FormatException('화면 녹화 도구가 영상을 완성하지 못했습니다.');
          }
          await _guard(full: true);
          final file = File(
            '${_dir.path}/part-${(_files.length + 1).toString().padLeft(3, '0')}.mp4',
          );
          await _ordinaryDirectory(_dir);
          final pending = File('${_dir.path}/.pending-${_token()}.mp4');
          try {
            await pending.create(exclusive: true);
            stage = '기기 MP4 복사';
            await segment.copyTo(pending);
            stage = '로컬 MP4 위치와 크기 검사';
            await _ordinaryFile(pending, _maxMediaFile);
            stage = 'MP4 컨테이너 검사 (${await pending.length()} bytes)';
            if (!await _completeMp4(pending)) {
              throw const FormatException('완성된 MP4가 아닙니다.');
            }
            stage = '프로젝트 파일 보존';
            await pending.rename(file.path);
            await _add(file, since, endedAt: stoppedAt);
          } finally {
            if (await pending.exists()) await pending.delete();
          }
        } finally {
          try {
            await segment.dispose();
          } catch (_) {
            _issues.add('기기 임시 영상 삭제를 확인하지 못했습니다. 기기 연결을 확인하세요.');
          }
          _current = null;
        }
        if (_stop.isCompleted || _issues.isNotEmpty) break;
        if (_files.length >= 120 ||
            _files.fold<int>(0, (n, f) => n + (f['bytes'] as int)) >=
                512 * 1024 * 1024) {
          _issues.add('로컬 녹화 용량 또는 구간 수 한도에 도달했습니다.');
          break;
        }
        stage = '다음 기기 인코더 시작';
        next = await _owner.device.beginJourneySegment(
          serial,
          _token(),
          _owner.segmentSeconds,
        );
      }
    } catch (e) {
      if (!_protected) {
        final detail = e is AndroidRecordingFailure
            ? ' · ${e.description}'
            : e is FileSystemException
            ? ' · 파일 시스템 ${e.osError?.errorCode ?? 0}'
            : '';
        _issues.add('녹화 중단 · $stage$detail. 완료된 영상 구간만 보존했습니다.');
      }
    } finally {
      AndroidJourneyRecorder._activeSerials.remove(serial);
    }
  }

  Future<void> _guard({required bool full}) async {
    try {
      await _owner.device.verifyJourneySurface(
        serial,
        package,
        checkFields: full,
      );
    } catch (_) {
      _protected = true;
      _issues.add('잠금·다른 앱·입력 화면 또는 기기 상태를 확인할 수 없어 현재 영상 구간을 폐기했습니다.');
      rethrow;
    }
  }

  Future<void> _add(File file, DateTime since, {DateTime? endedAt}) async {
    _files.add({
      'name': file.uri.pathSegments.last,
      'bytes': await file.length(),
      'sha256': (await sha256.bind(file.openRead()).first).toString(),
      'startedAt': since.toIso8601String(),
      if (endedAt != null) 'endedAt': endedAt.toIso8601String(),
      if (file.uri.pathSegments.last == 'failure.png')
        'capturePoint': 'checked-at-run-finish',
      'savedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<bool> _completeMp4(File file) async {
    final handle = await file.open();
    try {
      final end = await handle.length();
      var offset = 0;
      final boxes = <String>{};
      var scanned = 0;
      while (offset + 8 <= end && scanned++ < 256) {
        await handle.setPosition(offset);
        final head = await handle.read(8);
        if (head.length != 8) return false;
        var length = ByteData.sublistView(head).getUint32(0);
        final type = String.fromCharCodes(head.skip(4));
        if (length == 1) {
          final large = await handle.read(8);
          if (large.length != 8) return false;
          length = ByteData.sublistView(large).getUint64(0);
          if (length < 16) return false;
        }
        if (length == 0) length = end - offset;
        if (length < 8 || length > end - offset) return false;
        if (length > 8) boxes.add(type);
        offset += length;
      }
      return offset == end && boxes.containsAll({'ftyp', 'mdat', 'moov'});
    } finally {
      await handle.close();
    }
  }

  Future<AndroidJourneyReceipt> finish({
    String outcome = 'completed',
    String? runId,
    String? phase,
    bool captureFailure = false,
  }) {
    if (!{
          'completed',
          'passed',
          'failed',
          'blocked',
          'cancelled',
          'infra_error',
          'interrupted',
        }.contains(outcome) ||
        (runId != null && !_identity.hasMatch(runId))) {
      throw const FormatException('녹화에 연결할 QA 실행 결과를 확인하세요.');
    }
    return _finishing ??= _finish(
      outcome,
      runId,
      _phase(phase ?? _startPhase),
      captureFailure,
    );
  }

  Future<AndroidJourneyReceipt> _finish(
    String outcome,
    String? runId,
    String phase,
    bool captureFailure,
  ) async {
    _stop.complete();
    // Stop the encoder even when a separate monitoring ADB request is in flight.
    final current = _current;
    if (current != null) {
      unawaited(current.stop().catchError((Object _) {}));
    }
    await _worker;
    await _ordinaryDirectory(_dir);
    if (captureFailure &&
        !_protected &&
        {'failed', 'blocked', 'infra_error'}.contains(outcome)) {
      try {
        final at = DateTime.now().toUtc();
        final bytes = await _owner.device.journeyFailurePng(serial, package);
        final file = File('${_dir.path}/failure.png');
        await file.create(exclusive: true);
        await file.writeAsBytes(bytes, flush: true);
        await _add(file, at);
      } catch (_) {
        _issues.add('종료 시점의 안전한 실패 화면을 확인하지 못해 PNG를 생략했습니다.');
      }
    }
    final data = <String, dynamic>{
      'schemaVersion': 'qa.android-journey/v1',
      'recordingId': _dir.uri.pathSegments.where((s) => s.isNotEmpty).last,
      'captureMethod': 'android-screenrecord',
      'audioTrack': false,
      'projectId': projectId,
      'qaId': qaId,
      'runId': runId,
      'serial': serial,
      'package': package,
      'startedAt': _start.toIso8601String(),
      'finishedAt': DateTime.now().toUtc().toIso8601String(),
      'startedPhase': _startPhase,
      'phase': phase,
      'outcome': outcome,
      'status': _issues.isEmpty
          ? 'complete'
          : _files.isEmpty
          ? 'unavailable'
          : 'partial',
      'files': _files,
      'issues': _issues,
    };
    final file = File('${_dir.path}/recording.json');
    final pending = File('${_dir.path}/.metadata-${_token()}');
    try {
      await pending.writeAsString(jsonEncode(data), flush: true);
      await pending.rename(file.path);
    } finally {
      if (await pending.exists()) await pending.delete();
    }
    return AndroidJourneyReceipt._(_dir.path, data);
  }
}
