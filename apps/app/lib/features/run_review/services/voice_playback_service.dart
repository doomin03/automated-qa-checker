import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

class VoiceWavInfo {
  const VoiceWavInfo._(
    this.sampleRate,
    this.channels,
    this.duration,
    this._offset,
    this._length,
  );
  final int sampleRate, channels;
  final Duration duration;
  final int _offset, _length;
  int get bitsPerSample => 16;
  Uint8List pcmSamples(Uint8List wav) =>
      Uint8List.sublistView(wav, _offset, _offset + _length);
}

class VoicePlaybackCancelled implements Exception {
  const VoicePlaybackCancelled();
  @override
  String toString() => '음성 입력을 중단했습니다.';
}

/// A completed playback describes the Windows output device only. The target
/// app's microphone and its response need their own observations.
class VoicePlaybackService {
  static const maxFileBytes = 24 * 1024 * 1024;
  static const maxDuration = Duration(seconds: 60);
  _Operation? _active;

  static VoiceWavInfo inspect(Uint8List bytes) {
    if (bytes.length < 44 || bytes.length > maxFileBytes) {
      throw const FormatException('WAV 파일은 44바이트 이상 24 MiB 이하여야 합니다.');
    }
    final d = ByteData.sublistView(bytes);
    int u16(int at) => d.getUint16(at, Endian.little);
    int u32(int at) => d.getUint32(at, Endian.little);
    String tag(int at) => String.fromCharCodes(bytes, at, at + 4);
    if (tag(0) != 'RIFF' || tag(8) != 'WAVE' || u32(4) != bytes.length - 8) {
      throw const FormatException('RIFF/WAVE 헤더와 파일 길이를 확인하세요.');
    }
    int? rate, channels, offset, length;
    var at = 12;
    while (at < bytes.length) {
      if (at + 8 > bytes.length) {
        throw const FormatException('WAV 청크 헤더가 잘렸습니다.');
      }
      final id = tag(at), size = u32(at + 4), data = at + 8;
      at = data + size + (size & 1);
      if (at > bytes.length) {
        throw const FormatException('WAV 청크의 길이가 파일 범위를 벗어났습니다.');
      }
      if (id == 'fmt ') {
        if (rate != null || size < 16) {
          throw const FormatException('WAV 형식 청크를 확인하세요.');
        }
        final format = u16(data);
        // KSDATAFORMAT_SUBTYPE_PCM in little-endian GUID representation.
        const pcmGuid = [
          1,
          0,
          0,
          0,
          0,
          0,
          0x10,
          0,
          0x80,
          0,
          0,
          0xaa,
          0,
          0x38,
          0x9b,
          0x71,
        ];
        final extendedPcm =
            format == 0xfffe &&
            size == 40 &&
            u16(data + 16) == 22 &&
            u16(data + 18) == 16 &&
            pcmGuid.indexed.every(
              (pair) => bytes[data + 24 + pair.$1] == pair.$2,
            );
        final classicPcm =
            format == 1 && (size == 16 || size == 18 && u16(data + 16) == 0);
        rate = u32(data + 4);
        channels = u16(data + 2);
        if (!(classicPcm || extendedPcm) ||
            u16(data + 14) != 16 ||
            (channels != 1 && channels != 2) ||
            rate < 8000 ||
            rate > 96000 ||
            u16(data + 12) != 2 * channels ||
            u32(data + 8) != rate * 2 * channels) {
          throw const FormatException(
            '8~96 kHz의 16비트 PCM WAV를 모노 또는 스테레오로 준비하세요.',
          );
        }
      } else if (id == 'data') {
        if (offset != null || size == 0) {
          throw const FormatException('비어 있거나 중복된 WAV 샘플 청크입니다.');
        }
        offset = data;
        length = size;
      }
    }
    if (rate == null ||
        channels == null ||
        offset == null ||
        length == null ||
        length % (channels * 2) != 0) {
      throw const FormatException('WAV 형식과 완전한 PCM 프레임이 필요합니다.');
    }
    final frames = length ~/ (2 * channels);
    if (frames > maxDuration.inSeconds * rate) {
      throw const FormatException('음성 파일은 60초까지 재생할 수 있습니다.');
    }
    final duration = Duration(
      microseconds: (frames * 1000000 + rate - 1) ~/ rate,
    );
    return VoiceWavInfo._(rate, channels, duration, offset, length);
  }

  /// Synthesizes plain text with an installed Korean SAPI voice, on this PC.
  Future<Uint8List> synthesizeKorean(String text) async {
    final sentence = text.trim();
    if (sentence.isEmpty ||
        sentence.runes.length > 300 ||
        RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]').hasMatch(sentence)) {
      throw const FormatException('읽을 문장을 1~300자로 입력하세요.');
    }
    if (!Platform.isWindows) {
      throw UnsupportedError('한국어 음성 파일 생성에는 Windows 데스크톱이 필요합니다.');
    }
    final op = _begin();
    try {
      final win = Platform.environment['SystemRoot'] ?? r'C:\Windows';
      final shell = '$win/System32/WindowsPowerShell/v1.0/powershell.exe';
      // Only the fixed application program is passed to PowerShell. The
      // caller's utterance goes through UTF-8 stdin and Speak(string).
      final program = ByteData(_koreanSapi.length * 2);
      for (var i = 0; i < _koreanSapi.length; i++) {
        program.setUint16(i * 2, _koreanSapi.codeUnitAt(i), Endian.little);
      }
      final child = await Process.start(shell, [
        '-NoLogo',
        '-NoProfile',
        '-NonInteractive',
        '-WindowStyle',
        'Hidden',
        '-EncodedCommand',
        base64Encode(program.buffer.asUint8List()),
      ], runInShell: false);
      op.onCancel = () {
        child.kill();
      };
      if (op._canceled) child.kill();
      var tooLarge = false, timedOut = false;
      final deadline = Timer(const Duration(seconds: 30), () {
        timedOut = true;
        child.kill();
      });
      final output = BytesBuilder(copy: false);
      Future<void> sendText() async {
        try {
          child.stdin.add(utf8.encode(sentence));
          await child.stdin.close();
        } on IOException {
          // A canceled or failed worker can close the pipe before reading.
        }
      }

      try {
        final results = await (
          child.exitCode,
          child.stdout.forEach((bytes) {
            if (!tooLarge && output.length + bytes.length > maxFileBytes) {
              tooLarge = true;
              child.kill();
            }
            if (!tooLarge) output.add(bytes);
          }),
          child.stderr.drain<void>(),
          sendText(),
        ).wait;
        op.check();
        if (timedOut) throw StateError('30초 안에 한국어 음성 생성을 마치지 못했습니다.');
        if (tooLarge) throw StateError('음성 출력이 너무 큽니다. 문장을 줄여 주세요.');
        if (results.$1 == 17) {
          throw StateError(
            'Windows에서 사용할 한국어 음성을 찾지 못했습니다. 설정의 언어 및 지역에서 한국어 음성 합성 기능을 설치하세요.',
          );
        }
        if (results.$1 != 0) {
          throw StateError('Windows 한국어 음성 합성에 실패했습니다 (코드 ${results.$1}).');
        }
        final wave = output.takeBytes();
        final info = inspect(wave);
        // Silent files are valid inputs for no-speech cases, but they are
        // unusable as synthesized utterances.
        var hasSignal = false;
        for (var i = info._offset; i < info._offset + info._length; i++) {
          if (wave[i] != 0) {
            hasSignal = true;
            break;
          }
        }
        if (!hasSignal) throw StateError('합성한 WAV에 음성 신호가 없습니다.');
        return wave;
      } finally {
        deadline.cancel();
        op.onCancel = null;
      }
    } finally {
      _finish(op);
    }
  }

  Future<void> play(
    Uint8List bytes, {
    Duration silenceAfter = Duration.zero,
    void Function(String phase)? onPhase,
  }) async {
    final info = inspect(bytes);
    _validateSilence(silenceAfter, allowZero: true);
    if (!Platform.isWindows) {
      throw UnsupportedError('음성 파일 재생에는 Windows 데스크톱이 필요합니다.');
    }
    final op = _begin();
    try {
      // Only hand verified PCM frames to Windows. The caller can release or
      // edit the original byte buffer as soon as play() returns its Future.
      final wave = _canonicalWave(bytes, info);
      await _playWindows(wave, info.duration, op, onPhase);
      if (silenceAfter > Duration.zero) {
        onPhase?.call('silence');
        await op.wait(silenceAfter);
      }
    } finally {
      _finish(op);
    }
  }

  Future<void> silence(
    Duration duration, {
    void Function(String phase)? onPhase,
  }) async {
    _validateSilence(duration, allowZero: false);
    final op = _begin();
    try {
      onPhase?.call('silence');
      await op.wait(duration);
    } finally {
      _finish(op);
    }
  }

  Future<void> cancel() async {
    final op = _active;
    if (op == null) return;
    op.cancel();
    await op.done.future;
  }

  _Operation _begin() {
    if (_active != null) throw StateError('다른 음성 입력이 진행 중입니다.');
    return _active = _Operation();
  }

  void _finish(_Operation op) {
    _active = null;
    op.done.complete();
  }

  static void _validateSilence(Duration duration, {required bool allowZero}) {
    if (duration.isNegative ||
        duration > maxDuration ||
        (!allowZero && duration == Duration.zero)) {
      throw const FormatException('침묵 구간은 최대 60초입니다.');
    }
  }

  static Uint8List _canonicalWave(Uint8List original, VoiceWavInfo info) {
    final bytes = Uint8List(44 + info._length), d = ByteData.sublistView(bytes);
    void tag(int i, String value) => bytes.setAll(i, value.codeUnits);
    void u16(int i, int value) => d.setUint16(i, value, Endian.little);
    void u32(int i, int value) => d.setUint32(i, value, Endian.little);
    tag(0, 'RIFF');
    u32(4, bytes.length - 8);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    u32(16, 16);
    u16(20, 1);
    u16(22, info.channels);
    u32(24, info.sampleRate);
    u32(28, info.sampleRate * info.channels * 2);
    u16(32, info.channels * 2);
    u16(34, 16);
    tag(36, 'data');
    u32(40, info._length);
    bytes.setRange(44, bytes.length, original, info._offset);
    return bytes;
  }

  static Future<void> _playWindows(
    Uint8List wave,
    Duration duration,
    _Operation op,
    void Function(String phase)? onPhase,
  ) async {
    final folder = await Directory.systemTemp.createTemp('automated-qa-voice-');
    try {
      final file = File('${folder.path}/voice.wav');
      await file.writeAsBytes(wave, flush: true);
      op.check();
      final alias =
          'qa${DateTime.now().microsecondsSinceEpoch}x${Random.secure().nextInt(1 << 30)}';
      final mci = _Mci();
      mci.command('open "${file.absolute.path}" type waveaudio alias $alias');
      try {
        mci.command('set $alias time format milliseconds');
        mci.command('play $alias from 0');
        onPhase?.call('playing');
        final deadline = Stopwatch()..start();
        while (true) {
          op.check();
          final mode = mci.command('status $alias mode');
          if (mode == 'stopped') {
            final pos = int.tryParse(mci.command('status $alias position'));
            final end = int.tryParse(mci.command('status $alias length'));
            if (pos == null || end == null || end - pos > 1) {
              throw StateError('Windows가 WAV 끝까지 재생하기 전에 중단했습니다.');
            }
            break;
          }
          if (deadline.elapsed > duration + const Duration(seconds: 4)) {
            throw StateError('Windows에서 음성 재생 완료를 확인하지 못했습니다.');
          }
          await op.wait(const Duration(milliseconds: 20));
        }
      } finally {
        // Closing just this MCI alias stops its wave device, including when
        // canceled. No shell, child process, or global audio stop is involved.
        mci.command('close $alias');
      }
    } finally {
      final file = File('${folder.path}/voice.wav');
      if (await file.exists()) await file.delete();
      await folder.delete();
    }
    op.check();
  }
}

class _Operation {
  final done = Completer<void>();
  Completer<void>? _wake;
  bool _canceled = false;
  void Function()? onCancel;

  void check() {
    if (_canceled) throw const VoicePlaybackCancelled();
  }

  void cancel() {
    if (_canceled) return;
    _canceled = true;
    onCancel?.call();
    if (_wake case final w? when !w.isCompleted) w.complete();
  }

  Future<void> wait(Duration delay) async {
    check();
    final w = _wake = Completer<void>();
    final timer = Timer(delay, () {
      if (!w.isCompleted) w.complete();
    });
    try {
      await w.future;
      check();
    } finally {
      timer.cancel();
      _wake = null;
    }
  }
}

// Windows desktop's System.Speech writes PCM into memory. No output device or
// network is opened and the synthesized utterance is never logged.
const _koreanSapi = r'''
$ErrorActionPreference = 'Stop'
try {
  Add-Type -AssemblyName System.Speech
  $synth = [System.Speech.Synthesis.SpeechSynthesizer]::new()
  $stream = [IO.MemoryStream]::new()
  try {
    $voices = @($synth.GetInstalledVoices() | Where-Object {
      $_.Enabled -and $_.VoiceInfo.Culture.TwoLetterISOLanguageName -eq 'ko'
    })
    if ($voices.Count -eq 0) { exit 17 }
    $synth.SelectVoice($voices[0].VoiceInfo.Name)
    $synth.SetOutputToWaveStream($stream)
    $inputReader = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.Encoding]::UTF8)
    $synth.Speak($inputReader.ReadToEnd())
    $synth.SetOutputToNull()
    $wave = $stream.ToArray()
    $output = [Console]::OpenStandardOutput()
    $output.Write($wave, 0, $wave.Length)
    $output.Flush()
  } finally {
    $synth.Dispose()
    $stream.Dispose()
  }
} catch { exit 18 }
''';

class _Mci {
  final _send = DynamicLibrary.open('winmm.dll')
      .lookupFunction<
        Uint32 Function(Pointer<Utf16>, Pointer<Utf16>, Uint32, Pointer<Void>),
        int Function(Pointer<Utf16>, Pointer<Utf16>, int, Pointer<Void>)
      >('mciSendStringW');

  String command(String text) {
    final input = text.toNativeUtf16(), output = calloc<Uint16>(128);
    try {
      final result = _send(input, output.cast<Utf16>(), 128, nullptr);
      if (result != 0) {
        throw StateError('Windows 오디오 출력 장치를 확인하세요. (MCI $result)');
      }
      return output.cast<Utf16>().toDartString();
    } finally {
      calloc.free(input);
      calloc.free(output);
    }
  }
}
