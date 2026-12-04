import 'package:flutter/foundation.dart';

import '../models/voice_qa_plan.dart';
import '../services/android_inspector_service.dart';
import '../services/voice_playback_service.dart';
import '../services/voice_emulator_input.dart';
import '../services/voice_recording_guard.dart';
import '../services/voice_qa_store.dart';

class VoiceQaViewModel extends ChangeNotifier {
  VoiceQaViewModel(
    this.store,
    this.android,
    this.playback, {
    this.serial,
    VoiceEmulatorInput? virtualInput,
  }) : virtualInput = virtualInput ?? VoiceEmulatorInput(android);
  final VoiceQaStore store;
  final AndroidInspectorService android;
  final VoiceEmulatorInput virtualInput;
  final VoicePlaybackService playback;
  final String? serial;
  Future<void>? _activeRun;
  bool _stop = false, _disposed = false;
  bool get running => _activeRun != null;
  bool get stopping => _stop && running;
  String progress = '', result = '', receiptPath = '';
  String? observedPlan;
  bool get emulator =>
      serial != null && VoiceRecordingGuard.isDedicatedEmulator(serial!);
  Future<bool> checkEmulatorRecording(String package) async {
    if (!emulator || running) return false;
    return VoiceRecordingGuard(android).targetIsRecording(serial!, package);
  }

  Map<String, Object?>? lastReceipt;
  Future<({List<VoiceQaPlan> plans, List<String> invalid})> listPlans() =>
      store.listPlans();
  Future<VoiceQaPlan> readPlan(String id) => store.readPlan(id);
  Future<void> savePlan(VoiceQaPlan plan, {VoiceQaPlan? previous}) =>
      store.savePlan(plan, previous: previous);
  Future<VoiceSpeech?> pickFixture() => store.pickFixture();
  Future<VoiceSpeech> synthesize(String phrase) async {
    final bytes = await playback.synthesizeKorean(phrase);
    if (_disposed) throw const VoicePlaybackCancelled();
    final name = String.fromCharCodes(phrase.runes.take(45));
    return store.saveFixture(bytes, '$name.wav');
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> run(VoiceQaPlan displayed) {
    if (running) throw StateError('음성 검사를 실행하고 있습니다.');
    if (serial == null) {
      throw const FormatException('실행할 Android 기기를 먼저 선택하세요.');
    }
    _stop = false;
    progress = '음성 계획과 파일을 확인하는 중';
    result = receiptPath = '';
    observedPlan = null;
    lastReceipt = null;
    final operation = _execute(displayed);
    _activeRun = operation;
    _notify();
    return operation.whenComplete(() {
      _activeRun = null;
      progress = '';
      _notify();
    });
  }

  Future<void> stop() async {
    if (!running || _stop) return;
    _stop = true;
    _notify();
    await Future.wait([playback.cancel(), virtualInput.cancel()]);
  }

  void _check() {
    if (_stop || _disposed) throw const _Stopped();
  }

  Future<void> _execute(VoiceQaPlan displayed) async {
    final plan = await store.readPlan(displayed.id);
    if (plan.canonical != displayed.canonical) {
      throw const FormatException('저장된 계획이 변경됐습니다. 다시 열어 내용을 확인하세요.');
    }
    final started = DateTime.now().toUtc();
    final events = <Map<String, Object?>>[];
    var status = 'observed', explanation = '기대 화면 모두 일치';
    try {
      for (final hash
          in plan.steps
              .whereType<VoiceSpeech>()
              .map((s) => s.fixture)
              .toSet()) {
        _check();
        await store.fixture(hash);
      }
      for (final (i, step) in plan.steps.indexed) {
        _check();
        progress = '${i + 1}/${plan.steps.length}  ${step.label}';
        _notify();
        final entry = <String, Object?>{
          'index': i + 1,
          'step': step.toJson(),
          'startedAt': DateTime.now().toUtc().toIso8601String(),
        };
        events.add(entry);
        if (step is VoiceObserve) {
          final observed = await android.checkCurrentText(
            serial!,
            plan.package,
            step.selector,
            step.expected,
            field: step.field,
          );
          _check();
          entry.addAll({
            'observation': observed.status.name,
            'matches': observed.matches,
            'targetTreeVisible': observed.targetTreeVisible,
            'actual': observed.actual,
            'foregroundPackage': observed.foregroundPackage,
          });
          final ok = step.absent
              ? observed.targetTreeVisible &&
                    observed.status == AndroidTextStatus.notFound
              : observed.status == AndroidTextStatus.matched;
          if (!ok) {
            final comparable =
                observed.targetTreeVisible &&
                const {
                  AndroidTextStatus.notFound,
                  AndroidTextStatus.mismatched,
                  AndroidTextStatus.matched,
                }.contains(observed.status);
            status = comparable ? 'mismatch' : 'blocked';
            explanation = switch (observed.status) {
              AndroidTextStatus.matched => '요소가 계속 표시됩니다.',
              AndroidTextStatus.notFound =>
                observed.targetTreeVisible
                    ? '기대 요소를 찾지 못했습니다.'
                    : '대상 앱의 요소 트리를 확인할 수 없습니다.',
              AndroidTextStatus.mismatched =>
                step.absent ? '요소가 계속 표시됩니다.' : '기대 문구와 다릅니다.',
              AndroidTextStatus.ambiguous => '같은 요소가 여러 개입니다.',
              AndroidTextStatus.wrongApp => '다른 앱이 열려 있습니다.',
              AndroidTextStatus.screenChanged => '검사 중 화면이 변경됐습니다.',
              AndroidTextStatus.protectedElement => '비밀번호 요소는 검사할 수 없습니다.',
              AndroidTextStatus.unavailableText => '요소에 비교할 속성이 없습니다.',
            };
            explanation = '${i + 1}단계 · $explanation';
            entry['finishedAt'] = DateTime.now().toUtc().toIso8601String();
            break;
          }
        } else {
          // Check the destination before a contiguous sequence. ADB polling
          // between speech and silence would extend the requested interval.
          if ((i == 0 || plan.steps[i - 1] is VoiceObserve) &&
              await android.foreground(serial!) != plan.package) {
            throw const FormatException('기기에 계획의 대상 앱을 열고 다시 실행하세요.');
          }
          _check();
          void started(String phase) {
            entry['phase'] = phase;
            entry['phaseStartedAt'] = DateTime.now().toUtc().toIso8601String();
          }

          if (step is VoiceSpeech) {
            final bytes = await store.fixture(step.fixture);
            _check();
            if (emulator) {
              await virtualInput.play(
                serial: serial!,
                package: plan.package,
                wav: bytes,
                onPhase: (phase) {
                  if (entry['phase'] == phase) return;
                  started(phase);
                  final name = switch (phase) {
                    'preparing' => '에뮬레이터 인증 세션 준비 중',
                    'awaiting-recording' => '지금 에뮬레이터의 대상 앱에서 녹음을 시작하세요',
                    'injecting' => '에뮬레이터 가상 마이크로 발화 전달 중',
                    _ => '에뮬레이터가 발화를 수신했습니다',
                  };
                  progress = '${i + 1}/${plan.steps.length}  $name';
                  _notify();
                },
              );
            } else {
              await playback.play(bytes, onPhase: started);
            }
          } else if (step is VoiceSilence) {
            await playback.silence(
              Duration(milliseconds: step.durationMs),
              onPhase: started,
            );
          }
          _check();
        }
        entry['finishedAt'] = DateTime.now().toUtc().toIso8601String();
      }
      _check();
    } catch (e) {
      status =
          _stop || _disposed || e is VoicePlaybackCancelled || e is _Stopped
          ? 'cancelled'
          : 'blocked';
      explanation = status == 'cancelled'
          ? '사용자가 중단했습니다.'
          : e is FormatException
          ? e.message
          : e.toString();
    }
    result = explanation;
    observedPlan = plan.canonical;
    final receipt = <String, Object?>{
      'schemaVersion': 'qa.voice-observation/v1',
      'plan': plan.toJson(),
      'serial': serial,
      'route': !plan.steps.any((step) => step is VoiceSpeech)
          ? 'observation-only'
          : emulator
          ? 'emulator-virtual-microphone'
          : 'host-speaker-to-device-microphone',
      'status': status,
      'summary': explanation,
      'startedAt': started.toIso8601String(),
      'finishedAt': DateTime.now().toUtc().toIso8601String(),
      'events': events,
    };
    receiptPath = await store.saveRun(receipt);
    lastReceipt = receipt;
  }

  @override
  void dispose() {
    _disposed = true;
    _stop = true;
    playback.cancel().ignore();
    virtualInput.cancel().ignore();
    super.dispose();
  }
}

class _Stopped implements Exception {
  const _Stopped();
}
