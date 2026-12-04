import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/features/interactive_terminal/services/terminal_service.dart';

// Controlled solely by scripts/check-terminal-ownership.ps1.
Future<void> main(List<String> args) async {
  final folder = args[0], node = args[1];
  final fixture = File('test/fixtures/pty_fixture.cjs').absolute.path;
  final tabs = <String, TerminalService>{};
  try {
    await for (final line
        in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
      final command = line.split(' ');
      if (command.first == 'shutdown') break;
      final name = command[1];
      switch (command.first) {
        case 'new':
          final tab = TerminalService();
          tabs[name] = tab;
          await tab.start(node, [fixture, 'tab-root', '$folder/$name'], folder);
        case 'close':
          await tabs[name]!.close();
        case 'exit':
          tabs[name]!.write('\x04');
        default:
          throw StateError('Unknown fixture command');
      }
    }
  } finally {
    await Future.wait(tabs.values.map((tab) => tab.close()));
    if (tabs.values.any((tab) => tab.active || tab.cleanupUnknown)) {
      throw StateError('Fixture still owns terminal sessions');
    }
  }
}
