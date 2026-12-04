import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:automated_qa_desktop/features/run_review/models/voice_qa_plan.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/voice_playback_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/voice_emulator_input.dart';
import 'package:automated_qa_desktop/features/run_review/services/voice_recording_guard.dart';
import 'package:automated_qa_desktop/features/run_review/services/voice_qa_store.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/voice_qa_view_model.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/voice_agent_run_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

const target = 'org.example.speech';
const marker = (
  strategy: AndroidSelectorStrategy.accessibilityId,
  value: 'prompt',
);
const present = VoiceObserve(
  marker,
  AndroidTextField.accessibilityLabel,
  'Speak now',
);
const gone = VoiceObserve(
  marker,
  AndroidTextField.accessibilityLabel,
  'Speak now',
  absent: true,
);
Uint8List pcm() {
  final bytes = Uint8List(46);
  final data = ByteData.sublistView(bytes);
  void word(int at, int val) => data.setUint16(at, val, Endian.little);
  void dword(int at, int val) => data.setUint32(at, val, Endian.little);
  void put(int at, String text) => bytes.setAll(at, ascii.encode(text));
  put(0, 'RIFF');
  dword(4, 38);
  put(8, 'WAVEfmt ');
  dword(16, 16);
  word(20, 1);
  word(22, 1);
  dword(24, 16000);
  dword(28, 32000);
  word(32, 2);
  word(34, 16);
  put(36, 'data');
  dword(40, 2);
  word(44, 3276);
  return bytes;
}

class _Device extends AndroidInspectorService {
  String active = target;
  final events = <AndroidTextStatus>[];
  bool ownsTree = true;
  @override
  Future<String> foreground(String serial) async => active;
  @override
  Future<AndroidTextObservation> checkCurrentText(
    String serial,
    String package,
    AndroidSelector selector,
    String expected, {
    AndroidTextField field = AndroidTextField.visibleText,
  }) async {
    final status = events.removeAt(0);
    return AndroidTextObservation(
      status,
      expected,
      active,
      actual: status == AndroidTextStatus.matched ? expected : null,
      targetTreeVisible: ownsTree,
    );
  }
}

class _Player extends VoicePlaybackService {
  final calls = <String>[];
  Completer<void>? waiting;
  Completer<Uint8List>? synthesized;
  final entered = Completer<void>();
  @override
  Future<Uint8List> synthesizeKorean(String text) =>
      (synthesized = Completer<Uint8List>()).future;

  @override
  Future<void> play(
    Uint8List bytes, {
    Duration silenceAfter = Duration.zero,
    void Function(String)? onPhase,
  }) async {
    calls.add('speech');
  }

  @override
  Future<void> silence(
    Duration duration, {
    void Function(String)? onPhase,
  }) async {
    calls.add('silence');
    if (!entered.isCompleted) entered.complete();
    await waiting?.future;
  }

  @override
  Future<void> cancel() async {
    if (synthesized case final job? when !job.isCompleted) {
      job.completeError(const VoicePlaybackCancelled());
    }
    if (waiting case final w?) {
      if (!w.isCompleted) w.completeError(const VoicePlaybackCancelled());
    }
  }
}

class _RecordingSample extends AndroidInspectorService {
  String output = '';
  final requests = <List<String>>[];
  @override
  Future<Uint8List> command(
    List<String> args, {
    int limit = 4 * 1024 * 1024,
  }) async {
    requests.add(args);
    return Uint8List.fromList(utf8.encode(output));
  }
}

class _VirtualInput extends VoiceEmulatorInput {
  _VirtualInput(super.android);
  bool refuse = false;
  final steps = <String>[];
  @override
  Future<void> play({
    required String serial,
    required String package,
    required Uint8List wav,
    required void Function(String) onPhase,
  }) async {
    steps.add('$serial/$package/${wav.length}');
    if (refuse) throw const FormatException('가상 마이크 권한이 없습니다.');
    onPhase('delivered');
  }
}

void main() {
  late Directory root;
  late VoiceQaStore store;
  late VoiceQaViewModel vm;
  late _Player player;
  late _Device device;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('voice-qa-product-');
    store = VoiceQaStore(root.path);
    player = _Player();
    device = _Device();
    vm = VoiceQaViewModel(store, device, player, serial: 'test-device');
  });
  tearDown(() async {
    vm.dispose();
    await root.delete(recursive: true);
  });
  test('a single serial-scoped ADB snapshot verifies lock and both foreground samples', () async {
    final sampled = _RecordingSample();
    final guard = VoiceRecordingGuard(sampled);
    String state(String pkg) =>
        'mResumedActivity: ActivityRecord{abc u0 $pkg/.MainActivity t4}';
    const audio =
        'RecordActivityMonitor dump time: 12:00\nriid 2; active? true\nsession:1 -- pack:org.example.speech -- source:MIC -- silenced:false\nEvents log:';
    String snapshot(String ending, {bool locked = false}) => [
      '  mShowingLockscreen=$locked',
      state(target),
      audio,
      state(ending),
    ].join('\r\n__CHECKER_VOICE_SECTION__\r\n');
    sampled.output = snapshot(target);
    expect(await guard.targetIsRecording('emulator-5582', target), isTrue);
    expect(sampled.requests.single.take(3), ['-s', 'emulator-5582', 'shell']);
    expect(sampled.requests.single.last, isNot(contains(target)));
    sampled.output = snapshot('org.other');
    expect(await guard.targetIsRecording('emulator-5582', target), isFalse);
    sampled.output = snapshot(target, locked: true);
    expect(await guard.targetIsRecording('emulator-5582', target), isFalse);
    expect(await guard.targetIsRecording('physical-serial', target), isFalse);
    expect(sampled.requests, hasLength(3));
  });
  test('only a current unsilenced exclusive recording grants the target access', () {
    const section = 'RecordActivityMonitor dump time: 12:00\n';
    const current =
        'riid 2; active? true\n  session:1 -- pack:org.example.speech -- source:MIC -- silenced:false\n';
    const old = 'Events log: recording activity\n';
    bool owns(String text) => VoiceRecordingGuard.ownsRecording(text, target);
    expect(owns(section + current + old), isTrue);
    expect(owns(section + old + current), isFalse);
    expect(owns(section + current + current), isFalse);
    expect(
      owns(section + current.replaceFirst('silenced:false', 'silenced:true')),
      isFalse,
    );
    expect(owns(section + current.replaceFirst(target, 'org.other')), isFalse);
    expect(
      owns(section + current.replaceFirst('active? true', 'active? false')),
      isFalse,
    );
  });
  test('the virtual route binds the project fixture, never falls through to a speaker, and needs an observation', () async {
    final input = _VirtualInput(device);
    final virtual = VoiceQaViewModel(
      store,
      device,
      player,
      serial: 'emulator-5580',
      virtualInput: input,
    );
    addTearDown(virtual.dispose);
    final fixture = await store.saveFixture(pcm(), 'test.wav');
    final plan = VoiceQaPlan(newVoiceId(), '음성', 'TC-V', target, [
      fixture,
      present,
    ]);
    await store.savePlan(plan);
    input.refuse = true;
    await virtual.run(plan);
    expect(virtual.lastReceipt?['status'], 'blocked');
    expect(virtual.lastReceipt?['route'], 'emulator-virtual-microphone');
    input.refuse = false;
    device.events.add(AndroidTextStatus.mismatched);
    await virtual.run(plan);
    expect(virtual.lastReceipt?['status'], 'mismatch');
    expect(input.steps, [
      'emulator-5580/$target/46',
      'emulator-5580/$target/46',
    ]);
    expect(player.calls, isEmpty);
  });
  test('terminal requests bind the saved revision, nonce and device, and retain real step observations', () async {
    final plan = VoiceQaPlan(newVoiceId(), '테스트', 'TC-4', target, [
      const VoiceSilence(8),
      present,
    ]);
    await store.savePlan(plan);
    final terminal = await Directory('${root.path}/pty').create();
    final bridge = VoiceAgentRunBridge(vm);
    addTearDown(() => bridge.close());
    Future<void> write(String name, Map<String, dynamic> data) =>
        File('${terminal.path}/$name').writeAsString(jsonEncode(data));
    Future<Map<String, dynamic>> read(String name) async =>
        jsonDecode(await File('${terminal.path}/$name').readAsString());
    await write('voice-plan.json', plan.toJson());
    await bridge.poll();
    expect(await File('${terminal.path}/run-session.json').exists(), false);
    await bridge.enable(terminal.path, plan);
    final template = Map<String, dynamic>.from(
      (await read('run-session.json'))['requestTemplate'],
    );
    Future<void> request(Map<String, dynamic> change) async {
      await write('run-request.json', {...template, ...change});
      await bridge.poll();
    }

    await request({'device': 'other', 'nonce': 'wrong-device'});
    expect((await read('run-result.json'))['status'], 'blocked');
    expect(player.calls, isEmpty);
    await write('voice-plan.json', {
      ...plan.toJson(),
      'name': 'unreviewed edit',
    });
    await request({'nonce': 'unsaved'});
    expect((await read('run-result.json'))['status'], 'blocked');
    expect(player.calls, isEmpty);
    await write('voice-plan.json', plan.toJson());
    device.events.add(AndroidTextStatus.matched);
    await request({'nonce': 'one-real-run'});
    final result = await read('run-result.json');
    expect(result['nonce'], 'one-real-run');
    expect(result['status'], 'observed');
    expect(result['steps'], hasLength(2));
    expect(result['steps'][1]['observation'], 'matched');
    expect(result['steps'][1].containsKey('actual'), false);
    expect(await File('${root.path}/${result['receipt']}').exists(), true);
    await request({'nonce': 'one-real-run'});
    expect(player.calls, ['silence']);
    await bridge.disable();
    expect((await read('run-session.json'))['enabled'], false);
    await request({'nonce': 'disabled'});
    expect(player.calls, ['silence']);
    await bridge.enable(terminal.path, plan);
    await request({'nonce': 'stale-session'});
    expect((await read('run-result.json'))['status'], 'blocked');
    expect(player.calls, ['silence']);
    final revised = VoiceQaPlan(
      plan.id,
      'changed on disk',
      '',
      target,
      plan.steps,
    );
    await store.savePlan(revised, previous: plan);
    final fresh = (await read('run-session.json'))['requestTemplate'];
    await write('run-request.json', {...fresh, 'nonce': 'stale-plan'});
    await bridge.poll();
    expect((await read('run-result.json'))['status'], 'blocked');
    expect(player.calls, ['silence']);
  });
  test('terminal close cancels and joins in-flight product playback before removing the session', () async {
    final plan = VoiceQaPlan(newVoiceId(), '중지', '', target, [
      const VoiceSilence(8000),
      present,
    ]);
    await store.savePlan(plan);
    final dir = await Directory('${root.path}/active-pty').create();
    File file(String name) => File('${dir.path}/$name');
    await file('voice-plan.json').writeAsString(jsonEncode(plan.toJson()));
    final bridge = VoiceAgentRunBridge(vm);
    await bridge.enable(dir.path, plan);
    final request = jsonDecode(
      await file('run-session.json').readAsString(),
    )['requestTemplate'];
    player.waiting = Completer<void>();
    await file('run-request.json').writeAsString(jsonEncode(request));
    final busy = bridge.poll();
    await player.entered.future;
    expect(bridge.running, true);
    await bridge.close();
    await busy;
    expect(vm.running, false);
    expect(
      jsonDecode(await file('run-result.json').readAsString())['status'],
      'cancelled',
    );
    expect(
      jsonDecode(await file('run-session.json').readAsString())['enabled'],
      false,
    );
    bridge.dispose();
  });
  test('preserves project WAVs and compares step evidence including a previously observed disappearance', () async {
    final clip = await store.saveFixture(pcm(), '인사.wav');
    final plan = VoiceQaPlan(newVoiceId(), '질문 뒤 중단', 'TC 1-3', target, [
      present,
      clip,
      const VoiceSilence(1500),
      gone,
    ]);
    await store.savePlan(plan);
    final restored = await VoiceQaStore(root.path).readPlan(plan.id);
    expect(restored.canonical, plan.canonical);
    expect((await store.listPlans()).plans.single.tc, 'TC 1-3');
    device.events.addAll([
      AndroidTextStatus.matched,
      AndroidTextStatus.notFound,
    ]);
    await vm.run(restored);
    final receipt =
        jsonDecode(await File(vm.receiptPath).readAsString()) as Map;
    expect(receipt['status'], 'observed');
    expect(receipt['events'], hasLength(4));
    expect(receipt['plan']['tc'], 'TC 1-3');
    expect(receipt.containsKey('lastRun'), isFalse);
    expect(player.calls, ['speech', 'silence']);
    final stale = VoiceQaPlan(plan.id, '새 이름', 'TC 1-3', target, plan.steps);
    await store.savePlan(stale, previous: plan);
    await expectLater(
      store.savePlan(plan, previous: plan),
      throwsFormatException,
    );
    await expectLater(vm.run(plan), throwsFormatException);
  });
  test('tampered WAV, unknown app tree and mismatched text have independent outcomes', () async {
    final clip = await store.saveFixture(pcm(), '인사.wav');
    final plan = VoiceQaPlan(newVoiceId(), '확인', '', target, [clip, present]);
    await store.savePlan(plan);
    device.events.add(AndroidTextStatus.mismatched);
    await vm.run(plan);
    Future<String> status() async =>
        jsonDecode(await File(vm.receiptPath).readAsString())['status'];
    expect(await status(), 'mismatch');
    final absentPlan = VoiceQaPlan(plan.id, plan.name, plan.tc, target, [
      present,
      clip,
      gone,
    ]);
    await store.savePlan(absentPlan, previous: plan);
    device.ownsTree = false;
    device.events.addAll([
      AndroidTextStatus.matched,
      AndroidTextStatus.notFound,
    ]);
    await vm.run(absentPlan);
    expect(await status(), 'blocked');
    await File('${root.path}/audio-qa/fixtures/${clip.fixture}.wav')
        .writeAsBytes([0x30]);
    await vm.run(absentPlan);
    expect(await status(), 'blocked');
    expect(vm.result, contains('변경'));
    expect(player.calls, ['speech', 'speech']);
  });
  test(
    'cancel joins pending silence and stores a cancelled observation',
    () async {
      final plan = VoiceQaPlan(newVoiceId(), '무음', '', target, [
        const VoiceSilence(8000),
        present,
      ]);
      await store.savePlan(plan);
      player.waiting = Completer<void>();
      final run = vm.run(plan);
      await player.entered.future;
      expect(vm.running, isTrue);
      await vm.stop();
      await run;
      expect(
        jsonDecode(await File(vm.receiptPath).readAsString())['status'],
        'cancelled',
      );
      expect(vm.running, isFalse);
      expect(device.events, isEmpty);
    },
  );
  test('closing the voice dialog cancels a pending TTS preview before it can create a project fixture', () async {
    final model = VoiceQaViewModel(store, device, player);
    final generation = model.synthesize('안녕하세요');
    final cancelled = expectLater(
      generation,
      throwsA(isA<VoicePlaybackCancelled>()),
    );
    model.dispose();
    await cancelled;
    expect(await Directory('${root.path}/audio-qa/fixtures').exists(), false);
  });
  test('schema rejects missing evidence, unchecked absence, invalid digests, arbitrary paths and invalid delay', () {
    final valid = VoiceQaPlan(newVoiceId(), '이름', '', target, [
      const VoiceSilence(200),
      present,
    ]);
    for (final bad in [
      [const VoiceSilence(200)],
      [const VoiceSilence(200), gone],
      [const VoiceSilence(61000), present],
      [const VoiceSpeech('../escape', 'outside.wav'), present],
    ]) {
      expect(
        () => VoiceQaPlan.read({
          ...valid.toJson(),
          'steps': bad.map((s) => s.toJson()).toList(),
        }),
        throwsFormatException,
      );
    }
  });
}
