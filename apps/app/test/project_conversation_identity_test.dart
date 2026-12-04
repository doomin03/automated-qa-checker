import 'dart:io';

import 'package:automated_qa_desktop/features/interactive_terminal/models/terminal_profile.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/repositories/project_conversation_repository.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/repositories/terminal_preferences_repository.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/services/codex_terminal_identity.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/services/terminal_profile_service.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/services/terminal_service.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/view_models/project_agent_sessions.dart';
import 'package:automated_qa_desktop/features/interactive_terminal/view_models/project_agent_terminal_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm2/core.dart' show Terminal;

const sample = 'e70f8c49-d8d4-423d-995f-12c9af799610';

class _Profiles extends TerminalProfileService {
  @override
  Future<TerminalProfile> inspect(String id, {String? executable}) async =>
      TerminalProfile(id, id, 'local-fixture', readiness: 'available');
}

class _Terminal extends TerminalService {
  _Terminal({this.delayedFooter = false});
  final bool delayedFooter;
  final calls = <List<String>>[], writes = <String>[];
  @override
  int? get pid => state == 'running' ? 31323 : null;
  @override
  bool get active => pid != null;
  @override
  Future<void> start(String exe, List<String> args, String directory) async {
    calls.add(List.of(args));
    state = 'running';
    onState?.call(state);
    if (args.contains('tui.status_line=["thread-id"]')) {
      onOutput?.call(delayedFooter ? '› ' : '\r\n  $sample      \r\n› ');
    }
  }

  @override
  void write(String text) => writes.add(text);
  @override
  Future<void> close() async {
    state = 'closed';
    onState?.call(state);
  }
}

void main() {
  test('the native status cell remains identifiable with adjacent help or divider rows', () {
    // Zero-based cursor locations recorded on the Windows Codex TUI.
    for (final (width, height, cursor) in [
      (80, 24, 8),
      (114, 18, 7),
      (140, 40, 8),
    ]) {
      final term = Terminal()..resize(width, height);
      final identity = CodexTerminalIdentity()..accepting = false;
      String at(int y, int x) => '\x1b[${y + 1};${x + 1}H';
      // A transcript UUID and a help-pane UUID outside the reserved slot
      // do not identify the conversation.
      term.write(
        '${at(cursor - 2, 2)}$sample${at(cursor, 0)}› Try a command'
        '${at(cursor + 1, 0)}────────${at(cursor + 3, 0)}? shortcuts'
        '${at(cursor + 4, 2)}$sample${at(cursor, 2)}',
      );
      expect(identity.footer(term), isNull);
      term.write('${at(cursor + 2, 2)}$sample${at(cursor, 2)}');
      expect(identity.footer(term), sample, reason: '${width}x$height');
      term.write('${at(cursor + 2, 38)} extra${at(cursor, 2)}');
      expect(identity.footer(term), isNull);
      term.dispose();
    }
  });
  test(
    'Codex startup status accepts a split UUID and rejects inline output',
    () {
      final parser = CodexTerminalIdentity();
      expect(parser.read('A proposed answer contains $sample  '), isNull);
      expect(parser.read('\r\n  ${sample.substring(0, 9)}'), isNull);
      expect(parser.read('${sample.substring(9)}   \r\n'), sample);
      expect(parser.read('\r\n  ${newTerminalUuid()}   '), isNull);
      final closed = CodexTerminalIdentity()..accepting = false;
      expect(closed.read('\r\n  $sample   '), isNull);
    },
  );
  test(
    'project and provider bindings are isolated, scoped and locked',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'qa-terminal-bindings-',
      );
      addTearDown(() => folder.delete(recursive: true));
      final root = Directory('${folder.path}/project').path;
      final tab = primaryTerminalId('one', root);
      final repo = ProjectConversationRepository(folder.path);
      final original = await repo.open('one', root, tab, 'codex');
      await expectLater(repo.open('one', root, tab, 'codex'), throwsStateError);
      await original.remember(sample);
      await original.close();
      final restored = await ProjectConversationRepository(folder.path)
          .open('one', root, tab, 'codex');
      expect(restored.id, sample);
      expect(() => restored.remember(newTerminalUuid()), throwsStateError);
      await restored.close();
      for (final key in [
        ('two', root, tab, 'codex'),
        ('one', root, newTerminalUuid(), 'codex'),
        ('one', root, tab, 'claude'),
        ('one', '${root}2', tab, 'codex'),
      ]) {
        final other = await repo.open(key.$1, key.$2, key.$3, key.$4);
        expect(other.id, isNull);
        await other.close();
      }
    },
  );
  test('a late, cursor-addressed Codex footer binds a previously submitted turn only to its own tab', () async {
    final dir = await Directory.systemTemp.createTemp('qa-late-footer-');
    addTearDown(() => dir.delete(recursive: true));
    final tab = primaryTerminalId('one', dir.path);
    final repo = ProjectConversationRepository(dir.path);
    final pty = _Terminal(delayedFooter: true);
    final model = ProjectAgentTerminalModel(
      null,
      _Profiles(),
      TerminalPreferencesRepository(dir.path),
      projectRoot: dir.path,
      projectId: 'one',
      tabId: tab,
      conversations: repo,
      service: pty,
    );
    try {
      await model.start('codex');
      model.input('QA fixture');
      model.input('\r');
      expect(model.conversationId, isNull);
      final other = newTerminalUuid();
      // A provider response, a numbered selection menu, and a UUID pasted
      // at the cursor cannot masquerade as the status-line item.
      pty.onOutput!('\x1b[2J\x1b[H  $other\r\n\r\n› ');
      expect(model.conversationId, isNull);
      pty.onOutput!('\x1b[2J\x1b[H› 1. Example\x1b[3;3H$other\x1b[1;3H');
      expect(model.conversationId, isNull);
      pty.onOutput!('\x1b[2J\x1b[H› $other');
      expect(model.conversationId, isNull);
      // Windows can split one status field across several ANSI repaint
      // operations. The final cursor returns to the active input prompt.
      pty.onOutput!('\x1b[2J\x1b[H› \x1b[3;3H${sample.substring(0, 9)}');
      expect(model.conversationId, isNull);
      pty.onOutput!('\x1b[3;12H${sample.substring(9)}\x1b[1;3H');
      expect(model.conversationId, sample);
      await model.close();
      final restored = await repo.open('one', dir.path, tab, 'codex');
      try {
        expect(restored.id, sample);
      } finally {
        await restored.close();
      }
    } finally {
      await model.close();
      model.dispose();
    }
  });
  test(
    'explicit tab selection and default project entry keep distinct identities',
    () async {
      final dir = await Directory.systemTemp.createTemp('qa-primary-tab-');
      try {
        final registry = ProjectAgentSessions(
          _Profiles(),
          TerminalPreferencesRepository(dir.path),
        );
        final primary = registry.primaryForProject('one', dir.path);
        final extra = registry.addTab('one', dir.path);
        expect(registry.forProject('one', dir.path), same(extra));
        expect(registry.openPrimary('one', dir.path), same(primary));
        expect(registry.forProject('one', dir.path), same(primary));
        expect(primary.tabId, isNot(extra.tabId));
        await registry.closeTab('one', dir.path, primary);
        final reopened = registry.openPrimary('one', dir.path);
        expect(reopened.tabId, primary.tabId);
        expect(reopened, isNot(same(extra)));
        await registry.closeAll();
        registry.dispose();
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
  for (final provider in ['codex', 'claude']) {
    test(
      '$provider restores only a submitted conversation and forwards the user text as typed',
      () async {
        final dir = await Directory.systemTemp.createTemp('qa-native-id-');
        addTearDown(() => dir.delete(recursive: true));
        final tab = primaryTerminalId('one', dir.path);
        ProjectAgentTerminalModel attach(_Terminal t) =>
            ProjectAgentTerminalModel(
              null,
              _Profiles(),
              TerminalPreferencesRepository(dir.path),
              projectRoot: dir.path,
              projectId: 'one',
              tabId: tab,
              conversations: ProjectConversationRepository(dir.path),
              service: t,
            );
        final first = _Terminal(), idle = attach(first);
        await idle.start(provider, model: 'demo-model');
        expect(first.writes, isEmpty);
        expect(first.calls.single, contains('demo-model'));
        expect(isConversationUuid(idle.conversationId!), isTrue);
        await idle.close();
        idle.dispose();
        final second = _Terminal(), session = attach(second);
        await session.start(provider);
        expect(second.calls.single, isNot(contains('resume')));
        expect(second.calls.single, isNot(contains('--resume')));
        final uuid = session.conversationId;
        expect(await session.sendRequest('  QA를 실행해 주세요  '), isTrue);
        expect(second.writes, ['\x1b[200~  QA를 실행해 주세요  \x1b[201~', '\r']);
        await session.close();
        session.dispose();
        final third = _Terminal(), restored = attach(third);
        await restored.start(provider);
        expect(
          third.calls.single,
          containsAllInOrder([
            provider == 'codex' ? 'resume' : '--resume',
            uuid,
          ]),
        );
        expect(restored.conversationId, uuid);
        expect(third.writes, isEmpty);
        await restored.close();
        restored.dispose();
      },
    );
  }
}
