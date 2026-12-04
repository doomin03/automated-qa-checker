import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:automated_qa_desktop/features/run_review/services/voice_playback_service.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _wav({
  int frames = 80,
  int rate = 8000,
  int channels = 1,
  bool metadata = false,
}) {
  final extra = metadata ? 12 : 0;
  final size = frames * channels * 2;
  final bytes = Uint8List(44 + extra + size), d = ByteData.sublistView(bytes);
  void u16(int i, int v) => d.setUint16(i, v, Endian.little);
  void u32(int i, int v) => d.setUint32(i, v, Endian.little);
  void tag(int i, String v) => bytes.setAll(i, v.codeUnits);
  tag(0, 'RIFF');
  u32(4, bytes.length - 8);
  tag(8, 'WAVE');
  if (metadata) {
    tag(12, 'JUNK');
    u32(16, 3);
  }
  tag(12 + extra, 'fmt ');
  u32(16 + extra, 16);
  u16(20 + extra, 1);
  u16(22 + extra, channels);
  u32(24 + extra, rate);
  u32(28 + extra, rate * channels * 2);
  u16(32 + extra, channels * 2);
  u16(34 + extra, 16);
  tag(36 + extra, 'data');
  u32(40 + extra, size);
  return bytes;
}

void main() {
  test('Korean speech rejects blank or oversized text before starting an output worker', () async {
    final service = VoicePlaybackService();
    await expectLater(service.synthesizeKorean('  '), throwsFormatException);
    await expectLater(
      service.synthesizeKorean('가' * 301),
      throwsFormatException,
    );
  });
  test(
    'installed Windows Korean voice creates PCM speech and cancels cleanly',
    () async {
      final service = VoicePlaybackService();
      final wav = await service.synthesizeKorean('안녕하세요. 오늘의 음성 확인입니다.');
      final info = VoicePlaybackService.inspect(wav);
      expect(info.channels, 1);
      expect(info.bitsPerSample, 16);
      expect(info.duration, greaterThan(const Duration(milliseconds: 400)));
      final pending = service.synthesizeKorean('다시 시도합니다.');
      final stopped = expectLater(
        pending,
        throwsA(isA<VoicePlaybackCancelled>()),
      );
      await service.cancel().timeout(const Duration(seconds: 5));
      await stopped;
    },
    skip:
        !(Platform.isWindows &&
            Platform.environment['QA_ACCEPT_KOREAN_SPEECH'] == '1')
        ? 'Requires an installed Korean Windows desktop SAPI voice'
        : false,
  );
  test(
    'validates PCM geometry and duration including padded metadata and views',
    () {
      final data = _wav(frames: 480, channels: 2, rate: 48000, metadata: true);
      final envelope = Uint8List(data.length + 9)..setAll(5, data);
      final info = VoicePlaybackService.inspect(
        Uint8List.sublistView(envelope, 5, 5 + data.length),
      );
      expect(info.sampleRate, 48000);
      expect(info.bitsPerSample, 16);
      expect(info.channels, 2);
      expect(info.duration, const Duration(milliseconds: 10));
      for (final invalid in [
        _wav()..[4] ^= 1,
        _wav()..[20] = 3,
        _wav()..[28] ^= 1,
        _wav()..[32] = 4,
        _wav()..[40] = 3,
        _wav(frames: 0),
        _wav(frames: 480001),
      ]) {
        expect(
          () => VoicePlaybackService.inspect(invalid),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'silence-only waits, cancels promptly, rejects overlap and can restart',
    () async {
      final service = VoicePlaybackService(), phases = <String>[];
      final pending = service.silence(
        const Duration(seconds: 60),
        onPhase: phases.add,
      );
      final canceled = expectLater(
        pending,
        throwsA(isA<VoicePlaybackCancelled>()),
      );
      await expectLater(
        service.silence(const Duration(milliseconds: 1)),
        throwsStateError,
      );
      await service.cancel().timeout(const Duration(seconds: 1));
      await canceled;
      final clock = Stopwatch()..start();
      await service.silence(
        const Duration(milliseconds: 30),
        onPhase: phases.add,
      );
      expect(clock.elapsedMilliseconds, greaterThanOrEqualTo(27));
      expect(phases, ['silence', 'silence']);
      await expectLater(service.silence(Duration.zero), throwsFormatException);
      await expectLater(
        service.silence(const Duration(seconds: 61)),
        throwsFormatException,
      );
    },
  );

  test(
    'native Windows output plays and cancels an all-zero PCM file',
    () async {
      final service = VoicePlaybackService(), phases = <String>[];
      final watch = Stopwatch()..start();
      await service
          .play(
            _wav(frames: 1600),
            silenceAfter: const Duration(milliseconds: 80),
            onPhase: phases.add,
          )
          .timeout(const Duration(seconds: 8));
      expect(phases, ['playing', 'silence']);
      expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(250));
      final started = Completer<void>();
      final pending = service.play(
        _wav(frames: 8000 * 4),
        onPhase: (_) => started.complete(),
      );
      final result = expectLater(
        pending,
        throwsA(isA<VoicePlaybackCancelled>()),
      );
      await started.future.timeout(const Duration(seconds: 3));
      await service.cancel().timeout(const Duration(seconds: 2));
      await result;
    },
    skip:
        !(Platform.isWindows &&
            Platform.environment['QA_ACCEPT_WINDOWS_AUDIO'] == '1')
        ? 'Requires Windows with an available waveaudio output device'
        : false,
  );
}
