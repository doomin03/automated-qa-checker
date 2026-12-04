import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/features/interactive_terminal/repositories/terminal_preferences_repository.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/services/terminal_profile_service.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/view_models/project_agent_terminal_model.dart';
import 'package:automated_qa_desktop/features/run_review/models/voice_qa_plan.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/voice_playback_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/voice_qa_store.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/voice_agent_run_bridge.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/voice_qa_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

const _package = 'org.example.fixture';
const _serial = 'synthetic-fixture';
const _expected = 'Synthetic observation complete';

class _FixtureDevice extends AndroidInspectorService {
  @override
  Future<String> foreground(String serial) async {
    expect(serial, _serial);
    return _package;
  }

  @override
  Future<AndroidTextObservation> checkCurrentText(
    String serial,
    String package,
    AndroidSelector selector,
    String expected, {
    AndroidTextField field = AndroidTextField.visibleText,
  }) async {
    expect(
      (serial, package, selector.value, expected),
      (_serial, _package, 'voice-result', _expected),
    );
    return AndroidTextObservation(
      AndroidTextStatus.matched,
      _expected,
      _package,
      actual: _expected,
    );
  }
}

void main() {
  test(
    'signed-in interactive Codex requests Checker execution and returns the observed receipt',
    () async {
      final project = await Directory.systemTemp.createTemp(
        'checker-synthetic-live-',
      );
      final store = VoiceQaStore(project.path);
      final plan = VoiceQaPlan(
        newVoiceId(),
        'Synthetic silence verification',
        'fixture',
        _package,
        [
          const VoiceSilence(150),
          const VoiceObserve(
            (
              strategy: AndroidSelectorStrategy.accessibilityId,
              value: 'voice-result',
            ),
            AndroidTextField.accessibilityLabel,
            _expected,
          ),
        ],
      );
      final model = ProjectAgentTerminalModel(
        plan.toJson(),
        TerminalProfileService(),
        TerminalPreferencesRepository(project.path),
      );
      final voice = VoiceQaViewModel(
        store,
        _FixtureDevice(),
        VoicePlaybackService(),
        serial: _serial,
      );
      final bridge = VoiceAgentRunBridge(voice);
      final proof = <String, dynamic>{
        'provider': 'codex',
        'profile': 'product-default',
        'syntheticObservation': true,
        'physicalDevice': false,
      };
      final timer = Stopwatch()..start();
      String? workdir;
      Future<void> checkpoint() async {
        final dest = Platform.environment['QA_VOICE_TERMINAL_PROOF'];
        if (dest == null || dest.isEmpty) return;
        final screen = model.terminal.buffer.getText().toLowerCase();
        proof['tuiSignals'] = [
          for (final signal in const [
            'ask codex',
            'codex (v',
            'press enter',
            'update available',
            'skip until',
            'trust',
            'folder access',
            'sign in',
            'sandbox',
            'would you like',
            'reconnecting',
            'working',
            'interrupt',
            'usage limit',
            'error',
            'failed',
            'pasted',
            '›',
            'received.json',
            'run-request.json',
          ])
            if (screen.contains(signal)) signal,
        ];
        proof['terminalCharacters'] = screen.trim().length;
        proof['elapsedSeconds'] = timer.elapsed.inSeconds;
        final file = File(dest);
        await file.parent.create(recursive: true);
        await file.writeAsString(
          const JsonEncoder.withIndent('  ').convert(proof),
          flush: true,
        );
      }

      Future<bool> waitFor(Future<bool> Function() ready, int seconds) async {
        final end = DateTime.now().add(Duration(seconds: seconds));
        var last = DateTime.now();
        while (model.running && DateTime.now().isBefore(end)) {
          if (await ready()) return true;
          await Future<void>.delayed(const Duration(milliseconds: 400));
          if (DateTime.now().difference(last).inSeconds >= 3) {
            await checkpoint();
            last = DateTime.now();
          }
        }
        return ready();
      }

      try {
        await store.savePlan(plan);
        model.terminal.resize(110, 32);
        await model.start('codex');
        expect(model.running, true, reason: model.issue);
        proof['ptyPid'] = model.service.pid;
        workdir = model.directory!;
        File sessionFile(String name) => File('$workdir/$name');
        await bridge.enable(workdir, plan);
        await waitFor(() async {
          final screen = model.terminal.buffer.getText();
          return screen.contains('›') ||
              screen.contains('Trust and continue') ||
              screen.contains('Skip for now') ||
              screen.contains('Skip until');
        }, 22);
        var text = model.terminal.buffer.getText();
        if (text.contains('Update available') ||
            text.contains('Skip for now') ||
            text.contains('Skip until')) {
          model.input('\x1b');
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        text = model.terminal.buffer.getText();
        expect(
          text.contains('Trust and continue') || text.contains('Folder access'),
          false,
          reason:
              'The session-local synthetic trust setting did not take effect.',
        );
        await checkpoint();
        await model.sendRequest(
          '현재 작업 폴더에 received.json 파일을 만들고 {"received":true}를 저장해 주세요.',
        );
        final received = await waitFor(sessionFile('received.json').exists, 55);
        proof['interactiveAck'] = received;
        await checkpoint();
        expect(
          received,
          true,
          reason: 'First conversation did not create a receipt. $proof',
        );
        await model.sendRequest(
          '체커에서 저장한 음성 QA를 실행해 주세요. 현재 폴더의 run-session.json을 읽고 requestTemplate의 nonce만 새 값으로 바꾸어 run-request.json으로 저장하세요. 같은 nonce의 run-result.json이 생기면 읽고 여기 agent-receipt.json에 nonce, status, stepCount(steps 개수)를 저장해 주세요. 기기 접근과 실행은 체커가 담당합니다.',
        );
        final ack = sessionFile('agent-receipt.json');
        await waitFor(ack.exists, 100);
        final terminal = model.terminal.buffer.getText().toLowerCase();
        proof['sessionStarted'] = true;
        proof['agentRequestWritten'] = await sessionFile('run-request.json')
            .exists();
        proof['checkerResultWritten'] = await sessionFile('run-result.json')
            .exists();
        proof['agentAckWritten'] = await ack.exists();
        proof['approvalPromptVisible'] =
            terminal.contains('would you like to') &&
            terminal.contains('command');
        proof['providerErrorVisible'] = RegExp(
          'authentication|unauthorized|error connecting|exceeded your current quota',
        ).hasMatch(terminal);
        expect(
          await ack.exists(),
          true,
          reason: 'Agent acknowledgement missing. $proof',
        );
        final request = jsonDecode(
          await sessionFile('run-request.json').readAsString(),
        );
        final result = jsonDecode(
          await sessionFile('run-result.json').readAsString(),
        );
        final agent = jsonDecode(await ack.readAsString());
        expect(agent['nonce'], result['nonce']);
        expect(agent['nonce'], request['nonce']);
        expect(agent['status'], 'observed');
        expect(agent['stepCount'], 2);
        expect(result['steps'][1]['observation'], 'matched');
        expect(
          (await File('${project.path}/${result['receipt']}').exists()),
          true,
        );
        proof.addAll({
          'ackMatched': true,
          'status': agent['status'],
          'stepCount': agent['stepCount'],
          'matchedObservation': true,
        });
      } finally {
        try {
          await bridge.close();
        } finally {
          await model.close();
          proof['cleanClose'] =
              !model.service.cleanupUnknown && model.service.pid == null;
          proof['ptyFolderRemoved'] =
              workdir == null || !await Directory(workdir).exists();
          await checkpoint();
          bridge.dispose();
          voice.dispose();
          model.dispose();
        }
        await project.delete(recursive: true);
      }
      expect(proof['cleanClose'], true);
      expect(proof['ptyFolderRemoved'], true);
    },
    skip:
        !Platform.isWindows ||
        Platform.environment['QA_VOICE_TERMINAL_LIVE'] != '1',
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
