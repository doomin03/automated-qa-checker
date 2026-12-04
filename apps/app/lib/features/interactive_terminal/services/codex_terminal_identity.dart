import 'package:xterm2/core.dart' show Terminal;

import '../repositories/project_conversation_repository.dart'
    show isConversationUuid;

/// The startup stream and the rendered Codex footer share a single binding.
class CodexTerminalIdentity {
  static final _line = RegExp(
    r'(?:\r?\n {1,4}|\x1b\[[0-9]+;3H)([0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12})(?= {2,}|\x1b\[K|\r?\n)',
  );
  static final _style = RegExp(r'\x1b\[[0-9;:]*m');
  String _tail = '';
  bool accepting = true;

  /// ConPTY can redraw the footer with cursor moves, or render it after the
  /// first turn. In that case inspect the final cells of the current screen.
  /// The cursor must be on the active composer, above the dedicated footer.
  /// Never use a UUID from the transcript, a selection menu or a pasted row.
  String? footer(Terminal terminal) {
    final buffer = terminal.buffer;
    final cursor = buffer.absoluteCursorY;
    final statusRow = cursor + 2;
    if (cursor < buffer.scrollBack || statusRow >= buffer.height) return null;
    final composer = buffer.lines[cursor].getText();
    if (buffer.cursorX != 2 ||
        !composer.startsWith('›') ||
        RegExp(r'^›\s*\d+[.)]\s').hasMatch(composer)) {
      return null;
    }
    // The status item starts at column 2, two rows below the composer.
    // Codex can paint a separator or help/usage rows around that item.
    final line = buffer.lines[statusRow];
    final rendered = line.getText().trimRight();
    if (!rendered.startsWith('  ')) {
      return null;
    }
    final id = rendered.substring(2);
    return isConversationUuid(id) ? id.toLowerCase() : null;
  }

  String? read(String output) {
    if (!accepting) return null;
    final text = (_tail + output).replaceAll(_style, '');
    final matches = _line
        .allMatches(text)
        .map((m) => m[1]!.toLowerCase())
        .toSet();
    _tail = text.substring(text.length > 128 ? text.length - 128 : 0);
    if (matches.length != 1) return null;
    accepting = false;
    return matches.single;
  }
}
