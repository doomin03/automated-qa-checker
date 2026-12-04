import 'dart:io';

import 'package:automated_qa_desktop/features/interactive_terminal/repositories/terminal_preferences_repository.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/services/terminal_profile_service.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/view_models/project_agent_sessions.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/views/voice_plan_terminal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm2/xterm.dart';

void main() {
  testWidgets(
    'project tabs keep PTY buffers and controllers, handle keyboard selection and overflow',
    (tester) async {
      const project = 'demo', root = 'fixture-project';
      final pool = ProjectAgentSessions(
        TerminalProfileService(),
        TerminalPreferencesRepository(root),
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(960, 690);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(pool.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showProjectTerminalTabs(
                  context,
                  sessions: pool,
                  projectId: project,
                  projectRoot: root,
                  title: '테스트 프로젝트',
                  actions: (_) => const SizedBox.shrink(),
                ),
                child: const Text('터미널 열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('터미널 열기'));
      await tester.pumpAndSettle();
      final first = pool.forProject(project, root),
          firstView = tester.widget<TerminalView>(
            find.byKey(const Key('project-agent-pty')),
          );
      first.terminal.write('first output\r\n');
      await tester.tap(find.byKey(const Key('project-terminal-add')));
      await tester.pumpAndSettle();
      final second = pool.forProject(project, root);
      expect(second, isNot(same(first)));
      second.terminal.write('second output\r\n');
      await tester.tap(find.byKey(const ValueKey('project-tab-1')));
      await tester.pump();
      expect(pool.forProject(project, root), same(first));
      expect(
        tester
            .widget<TerminalView>(find.byKey(const Key('project-agent-pty')))
            .controller,
        same(firstView.controller),
      );
      expect(first.terminal.buffer.getText(), contains('first output'));
      expect(first.terminal.buffer.getText(), isNot(contains('second output')));
      final tabButton = tester.widget<TextButton>(
        find.byKey(const ValueKey('project-tab-1')),
      );
      tabButton.focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(pool.forProject(project, root), same(second));
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pump();
      expect(pool.forProject(project, root), same(first));
      await tester.tap(find.byKey(const Key('project-terminal-add')));
      await tester.pumpAndSettle();
      final third = pool.forProject(project, root);
      tester.view.physicalSize = const Size(320, 450);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('열린 터미널 목록'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, '터미널 2'));
      await tester.pumpAndSettle();
      expect(pool.forProject(project, root), same(second));
      await tester.tap(find.byKey(const ValueKey('project-tab-close-2')));
      await tester.pumpAndSettle();
      expect(pool.tabsForProject(project, root), [first, third]);
      expect(pool.forProject(project, root), same(third));
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      expect(pool.tabsForProject(project, root), [first, third]);
      await tester.tap(find.text('터미널 열기'));
      await tester.pumpAndSettle();
      expect(pool.forProject(project, root), same(third));
      expect(find.byKey(const ValueKey('project-tab-3')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('project-tab-close-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('project-tab-close-3')));
      await tester.pumpAndSettle();
      expect(pool.tabsForProject(project, root), isEmpty);
      expect(pool.selectedForProject(project, root), isNull);
      expect(find.byType(TerminalView), findsNothing);
      await tester.tap(find.byKey(const Key('project-terminal-add')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('project-tab-1')), findsOneWidget);
      expect(pool.tabsForProject(project, root).single.tabId, first.tabId);
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      await pool.closeAll();
    },
  );
  testWidgets('clicking a project tab sends Enter to the actual Windows PTY', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('qa-project-tab-input-');
    final sessions = ProjectAgentSessions(
      TerminalProfileService(),
      TerminalPreferencesRepository(temp.path),
    );
    final first = sessions.forProject('test', temp.path);
    final second = sessions.addTab('test', temp.path);
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showProjectTerminalTabs(
                  context,
                  sessions: sessions,
                  projectId: 'test',
                  projectRoot: temp.path,
                  title: '실제 PTY',
                  actions: (_) => const SizedBox(),
                ),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final node = (await Process.run('where.exe', [
          'node.exe',
        ])).stdout.toString().trim().split('\r\n').first;
        await first.service.start(node, [
          File('test/fixtures/pty_fixture.cjs').absolute.path,
          'echo',
          '${temp.path}/receipt.json',
        ], temp.path);
        await _until(() => first.terminal.buffer.getText().contains('READY'));
      });
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('project-tab-1')));
      await tester.pumpAndSettle();
      final view = tester.widget<TerminalView>(
        find.byKey(const Key('project-agent-pty')),
      );
      expect(view.focusNode!.hasFocus, isTrue);
      final prefix =
          tester.testTextInput.editingState?['text'] as String? ?? '';
      tester.testTextInput.enterText('$prefix한글');
      await tester.pump();
      await tester.runAsync(
        () => _until(
          () => first.terminal.buffer.getText().contains('INPUT:ed959ceab880'),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.runAsync(
        () =>
            _until(() => first.terminal.buffer.getText().contains('INPUT:0d')),
      );
      expect(second.terminal.buffer.getText(), isNot(contains('INPUT:0d')));
      expect(first.service.pid, isNotNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(sessions.closeAll);
      sessions.dispose();
      temp.deleteSync(recursive: true);
    }
  }, skip: !Platform.isWindows);
}

Future<void> _until(bool Function() condition) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!condition() && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  expect(condition(), isTrue);
}
