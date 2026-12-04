import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/features/interactive_terminal/repositories/terminal_preferences_repository.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/services/terminal_profile_service.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/view_models/project_agent_sessions.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/view_models/voice_plan_draft.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/views/voice_plan_terminal.dart';
import 'package:automated_qa_desktop/features/run_review/models/voice_qa_plan.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/voice_playback_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/voice_qa_store.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/voice_qa_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:xterm2/xterm.dart';

void main() {
  final plan = VoiceQaPlan(newVoiceId(), '공유 계획', 'SYNTH', 'org.example.app', [
    const VoiceSilence(150),
    const VoiceObserve(
      (
        strategy: AndroidSelectorStrategy.accessibilityId,
        value: 'voice-result',
      ),
      AndroidTextField.accessibilityLabel,
      'Synthetic observation',
    ),
  ]);

  test('voice drafts stay inside their project and recheck the reviewed bytes before saving', () async {
    final root = await Directory.systemTemp.createTemp('checker-voice-scope-');
    addTearDown(() => root.delete(recursive: true));
    final first = await VoicePlanDraft.create(
      plan.toJson(),
      projectRoot: root.path,
    );
    final other = await VoicePlanDraft.create(
      plan.toJson(),
      projectRoot: root.path,
    );
    expect(first.relativePath, startsWith('runtime/checker-voice-qa-'));
    expect(first.relativePath, isNot(other.relativePath));
    final file = File('${root.path}/${first.relativePath}');
    await expectLater(first.preview(), throwsFormatException);
    await file.writeAsString(jsonEncode({...plan.toJson(), 'name': '변경 A'}));
    final reviewed = await first.preview();
    await file.writeAsString(jsonEncode({...plan.toJson(), 'name': '변경 B'}));
    var saved = 0;
    Future<void> save(Map<String, dynamic> value) async => saved++;
    await expectLater(first.apply(reviewed, save), throwsFormatException);
    expect(saved, 0);
    await first.apply(await first.preview(), save);
    expect(saved, 1);
    await expectLater(first.preview(), throwsFormatException);
    final marker = File('${first.directory.path}/.checker-voice-owner');
    final proof = await marker.readAsString();
    await marker.writeAsString('different folder');
    await expectLater(first.close(), throwsFormatException);
    expect(await file.exists(), true);
    await marker.writeAsString(proof);
    await first.close();
    expect(await first.directory.exists(), false);
    expect(await other.read(), plan.toJson());
    await other.close();
  });

  testWidgets(
    'voice entry uses the same project primary terminal and leaves it open after draft cleanup',
    (tester) async {
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('checker-voice-tabs-'),
      ))!;
      addTearDown(() => root.delete(recursive: true));
      final pool = ProjectAgentSessions(
        TerminalProfileService(),
        TerminalPreferencesRepository(root.path),
      );
      final primary = pool.primaryForProject('project', root.path);
      primary.terminal.write('earlier project conversation');
      final secondary = pool.addTab('project', root.path);
      final voice = VoiceQaViewModel(
        VoiceQaStore(root.path),
        AndroidInspectorService(),
        VoicePlaybackService(),
      );
      addTearDown(voice.dispose);
      addTearDown(pool.dispose);
      Future<void>? opened;
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: pool,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () {
                    opened = showVoicePlanTerminal(
                      context,
                      projectId: 'project',
                      plan: plan.toJson(),
                      voice: voice,
                      apply: (_) async {},
                    );
                  },
                  child: const Text('음성 열기'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('음성 열기'));
        final limit = DateTime.now().add(const Duration(seconds: 5));
        while (pool.selectedForProject('project', root.path) != primary &&
            DateTime.now().isBefore(limit)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await tester.pumpAndSettle();
      expect(pool.selectedForProject('project', root.path), same(primary));
      expect(
        tester
            .widget<TerminalView>(find.byKey(const Key('project-agent-pty')))
            .terminal,
        same(primary.terminal),
      );
      expect(
        primary.terminal.buffer.getText(),
        contains('earlier project conversation'),
      );
      expect(find.byKey(const Key('project-agent-request')), findsNothing);
      expect(find.textContaining('음성 계획 작업 사본'), findsOneWidget);
      expect(find.text('변경 확인'), findsOneWidget);
      expect(primary.service.pid, isNull);
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await opened;
      });
      expect(pool.tabsForProject('project', root.path), [primary, secondary]);
      expect(
        primary.terminal.buffer.getText(),
        contains('earlier project conversation'),
      );
      expect(
        await tester.runAsync(
          () => Directory('${root.path}/runtime').list().isEmpty,
        ),
        true,
      );
    },
  );
}
