import 'package:automated_qa_desktop/features/interactive_terminal/repositories/terminal_preferences_repository.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/services/terminal_profile_service.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/services/terminal_service.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/view_models/project_agent_terminal_model.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/views/voice_plan_terminal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _RequestTerminal extends TerminalService {
  final writes = <String>[];
  @override
  int get pid => 45;
  @override
  void write(String text) => writes.add(text);
}

void main() {
  testWidgets(
    'a pending onboarding dialog keeps the typed request across panel reopen',
    (tester) async {
      final service = _RequestTerminal()..state = 'running';
      final model = ProjectAgentTerminalModel(
        null,
        TerminalProfileService(),
        TerminalPreferencesRepository('unused'),
        service: service,
      )..providerId = 'codex';
      addTearDown(model.dispose);
      model.terminal.write('› 1. Trust and continue');
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showAgentTerminalPanel(context, model, title: 'QA'),
              child: const Text('열기'),
            ),
          ),
        ),
      );
      Future<void> openPanel() async {
        await tester.tap(find.text('열기'));
        await tester.pumpAndSettle();
      }

      await openPanel();
      final input = find.byKey(const Key('project-agent-request'));
      const message = '테스트 실행 조건을 확인해 주세요.';
      await tester.enterText(input, message);
      await tester.tap(find.byTooltip('요청 보내기'));
      await tester.pump(const Duration(seconds: 7));
      expect(service.writes, isEmpty);
      expect(model.issue, contains('다시 보내세요'));
      expect(model.requestDraft, message);
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      await openPanel();
      expect(tester.widget<TextField>(input).controller!.text, message);

      // Keyboard input can still answer the CLI's own prompt.
      model.input('\r');
      expect(service.writes, ['\r']);
      model.terminal.write('\x1b[2J\x1b[H› Ask Codex to do anything');
      await tester.tap(find.byTooltip('요청 보내기'));
      await tester.pump(const Duration(seconds: 1));
      expect(service.writes, ['\r', '\x1b[200~$message\x1b[201~', '\r']);
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(model.issue, isNull);
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('Claude uses its native submission without a Codex prompt', (
    tester,
  ) async {
    final service = _RequestTerminal()..state = 'running';
    final model = ProjectAgentTerminalModel(
      null,
      TerminalProfileService(),
      TerminalPreferencesRepository('unused'),
      service: service,
    )..providerId = 'claude';
    addTearDown(model.dispose);
    final result = model.sendRequest('안녕하세요');
    await tester.pump(const Duration(seconds: 1));
    expect(await result, true);
    expect(service.writes, ['\x1b[200~안녕하세요\x1b[201~', '\r']);
  });
}
