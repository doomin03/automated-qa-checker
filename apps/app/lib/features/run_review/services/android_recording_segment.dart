import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

abstract interface class AndroidRecordingSegment {
  Future<int> get done;
  Future<void> stop();
  Future<void> copyTo(File file);
  Future<void> dispose();
}

class AndroidRecordingFailure implements Exception {
  const AndroidRecordingFailure(this.description);
  final String description;
}

typedef AdbRecordingCommand = Future<Uint8List> Function(
  List<String>, {
  int limit,
});

class AdbRecordingSegment implements AndroidRecordingSegment {
  AdbRecordingSegment._(
    this._exe,
    this._adb,
    this._serial,
    this._path,
    this._process,
  );
  final AdbRecordingCommand _adb;
  final String _exe, _serial, _path;
  final Process _process;
  late int _pid;
  bool _exited = false;
  String? diagnostic;
  void _remember(String line) {
    final l = line.toLowerCase();
    final number = RegExp(r'(?:err(?:or)?|result)\s*[=:]\s*(-?\d{1,10})')
        .firstMatch(l)?[1];
    final code = number == null ? '' : ' ($number)';
    if (l.contains('encoder') || l.contains('codec') || l.contains('omx')) {
      diagnostic = '기기 동영상 인코더$code';
    } else if (l.contains('permission denied')) {
      diagnostic = '기기 파일·화면 권한';
    } else if (l.contains('virtual display')) {
      diagnostic = '가상 디스플레이 생성$code';
    } else if (l.contains('not found') || l.contains('no such file')) {
      diagnostic = '기기 명령 또는 파일 없음';
    } else if (l.contains('no space')) {
      diagnostic = '기기 저장 공간 부족';
    }
  }

  Future<void>? _stopping;
  StreamSubscription<String>? _out;
  @override
  late final Future<int> done = _process.exitCode.then((code) {
    _exited = true;
    return code;
  });

  static Future<AndroidRecordingSegment> start(
    String exe,
    AdbRecordingCommand adb,
    String serial,
    String token,
    int seconds,
  ) async {
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(token) ||
        seconds < 1 ||
        seconds > 180) {
      throw const FormatException('잘못된 녹화 구간입니다.');
    }
    final remote = '/data/local/tmp/checker-journey-$token.mp4';
    final display = utf8.decode(
      await adb(['-s', serial, 'shell', 'wm', 'size'], limit: 16384),
      allowMalformed: true,
    );
    final dims = RegExp(r'(?:Physical|Override) size:\s*(\d{1,5})x(\d{1,5})')
        .allMatches(display)
        .lastOrNull;
    var size = '';
    if (dims != null) {
      final w = int.parse(dims[1]!), h = int.parse(dims[2]!);
      if (w >= 16 && h >= 16) {
        final long = w > h ? w : h;
        final scale = long > 1280 ? 1280 / long : 1.0;
        final width = ((w * scale / 16).floor().clamp(1, 80)) * 16;
        final height = ((h * scale / 16).floor().clamp(1, 80)) * 16;
        size = '--size ${width}x$height ';
      }
    }
    final process = await Process.start(exe, [
      '-s',
      serial,
      'shell',
      'umask 077; echo \$\$; exec screenrecord $size--bit-rate 3000000 --time-limit $seconds $remote',
    ], runInShell: false);
    final segment = AdbRecordingSegment._(exe, adb, serial, remote, process);
    final ready = Completer<int>();
    segment._out = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            final pid = int.tryParse(line.trim());
            if (!ready.isCompleted && pid != null && pid > 1) {
              ready.complete(pid);
            }
            if (pid == null) segment._remember(line);
          },
          onError: (Object _) {
            if (!ready.isCompleted) {
              ready.completeError(const FormatException('녹화 시작 응답을 읽지 못했습니다.'));
            }
          },
          onDone: () {
            if (!ready.isCompleted) {
              ready.completeError(
                const FormatException('기기에서 화면 녹화를 시작할 수 없습니다.'),
              );
            }
          },
        );
    process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(segment._remember, onError: (Object _) {});
    try {
      segment._pid = await ready.future.timeout(const Duration(seconds: 5));
      return segment;
    } catch (_) {
      process.kill();
      await segment.done.timeout(const Duration(seconds: 3));
      await segment._out?.cancel();
      await adb(['-s', serial, 'shell', 'rm', '-f', remote]);
      rethrow;
    }
  }

  @override
  Future<void> stop() => _stopping ??= _stop();
  Future<void> _stop() async {
    if (!_exited) {
      // Verify the owned PID still records this exact nonce before signaling it.
      await _adb([
        '-s',
        _serial,
        'shell',
        "for n in 1 2 3 4 5; do "
            "[ -r /proc/$_pid/cmdline ] || break; "
            "if tr '\\000' '\\n' < /proc/$_pid/cmdline | grep -Fqx '$_path'; then kill -2 $_pid; break; fi; "
            "sleep 0.1; done",
      ]);
    }
    await done.timeout(const Duration(seconds: 6));
  }

  @override
  Future<void> copyTo(File file) async {
    final String response;
    try {
      response = utf8
          .decode(
            await _adb([
              '-s',
              _serial,
              'shell',
              'stat',
              '-c',
              '%s',
              _path,
            ], limit: 4096),
          )
          .trim();
    } catch (_) {
      throw const AndroidRecordingFailure('기기의 MP4 파일 크기를 읽지 못했습니다.');
    }
    final expected = int.tryParse(response);
    if (expected == null || expected < 1 || expected > 72 * 1024 * 1024) {
      throw AndroidRecordingFailure(
        '기기의 MP4 파일 크기 오류 (${expected ?? 0} bytes)',
      );
    }
    // Keep the project path on the host. Some adb pull builds cannot open long Unicode paths on Windows.
    final handle = await file.open(mode: FileMode.write);
    try {
      final read = await Process.start(_exe, [
        '-s',
        _serial,
        'exec-out',
        'cat',
        _path,
      ], runInShell: false);
      final timer = Timer(const Duration(seconds: 55), () => read.kill());
      var bytes = 0;
      unawaited(read.stderr.drain<void>().catchError((Object _) {}));
      try {
        await for (final chunk in read.stdout) {
          bytes += chunk.length;
          if (bytes > expected) {
            throw const AndroidRecordingFailure('기기의 MP4 응답이 파일 크기를 초과했습니다.');
          }
          await handle.writeFrom(chunk);
        }
        final exit = await read.exitCode;
        if (exit != 0 || bytes != expected) {
          throw AndroidRecordingFailure(
            '영상 전송이 완전하지 않습니다 ($bytes/$expected bytes, 종료 $exit).',
          );
        }
        await handle.flush();
      } finally {
        timer.cancel();
        read.kill();
        await read.exitCode.timeout(const Duration(seconds: 3));
      }
    } finally {
      await handle.close();
    }
  }

  @override
  Future<void> dispose() async {
    try {
      await stop();
    } finally {
      try {
        if (!_exited) {
          _process.kill();
          await done.timeout(const Duration(seconds: 3));
        }
      } finally {
        await _out?.cancel();
        await _adb(['-s', _serial, 'shell', 'rm', '-f', _path]);
      }
    }
  }
}
