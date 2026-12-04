import 'dart:io';

import 'package:automated_qa_desktop/features/run_review/models/voice_qa_plan.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/voice_playback_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/voice_qa_store.dart';
import 'package:automated_qa_desktop/features/run_review/services/voice_recording_guard.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/voice_qa_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final serial = env['CHECKER_VOICE_TEST_AVD'];
  test(
    'selected AVD receives the saved project fixture through the Checker voice runner',
    () async {
      final root = Directory(env['CHECKER_VOICE_TEST_PROJECT']!);
      expect(VoiceRecordingGuard.isDedicatedEmulator(serial!), isTrue);
      final store = VoiceQaStore(root.path);
      final VoiceQaPlan plan;
      final id = env['CHECKER_VOICE_TEST_PLAN'];
      if (id != null) {
        plan = await store.readPlan(id);
      } else {
        final relative = env['CHECKER_VOICE_TEST_FIXTURE']!;
        expect(relative.split(RegExp(r'[/\\]')), isNot(contains('..')));
        expect(File(relative).isAbsolute, isFalse);
        final file = File('${root.path}/$relative');
        final canonical = await file.resolveSymbolicLinks();
        final project = await root.resolveSymbolicLinks();
        expect(
          canonical.toLowerCase(),
          startsWith('${project.toLowerCase()}${Platform.pathSeparator}'),
        );
        final fixture = await store.importFixture(file);
        expect(fixture.fixture, env['CHECKER_VOICE_TEST_SHA256']);
        final expected = env['CHECKER_VOICE_TEST_EXPECTED']!;
        plan = VoiceQaPlan(
          newVoiceId(),
          env['CHECKER_VOICE_TEST_TITLE']!,
          env['CHECKER_VOICE_TEST_TC']!,
          env['CHECKER_VOICE_TEST_PACKAGE']!,
          [
            if (env['CHECKER_VOICE_TEST_CURRENT_LINE'] case final String line)
              VoiceObserve(
                (
                  strategy: AndroidSelectorStrategy.accessibilityId,
                  value: line,
                ),
                AndroidTextField.accessibilityLabel,
                line,
              ),
            fixture,
            VoiceObserve(
              (
                strategy: AndroidSelectorStrategy.accessibilityId,
                value: env['CHECKER_VOICE_TEST_SELECTOR'] ?? expected,
              ),
              AndroidTextField.accessibilityLabel,
              expected,
            ),
          ],
        );
        await store.savePlan(plan);
      }
      final vm = VoiceQaViewModel(
        store,
        AndroidInspectorService(),
        VoicePlaybackService(),
        serial: serial,
      );
      addTearDown(vm.dispose);
      var last = '';
      vm.addListener(() {
        if (last != vm.progress && vm.progress.isNotEmpty) {
          last = vm.progress;
          stdout.writeln('Checker voice progress $last');
        }
      });
      await vm.run(plan);
      final receipt = vm.lastReceipt!;
      stdout.writeln(
        'Checker voice outcome ${receipt['status']} · ${vm.result} · ${vm.receiptPath}',
      );
      expect(receipt['route'], 'emulator-virtual-microphone');
      final events = receipt['events']! as List;
      expect(
        events.whereType<Map>().where((entry) => entry['phase'] == 'delivered'),
        isNotEmpty,
        reason: 'The AVD must acknowledge the full input stream.',
      );
      expect(
        receipt['status'],
        'observed',
        reason: 'Check delivery and the subsequent app observation separately.',
      );
    },
    skip: serial == null,
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
