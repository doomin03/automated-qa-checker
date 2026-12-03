import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final provider = args[0], id = args[1], output = args[2];
  final prompt = await stdin.transform(utf8.decoder).join();
  if (prompt == 'WAIT') {
    await Future<void>.delayed(const Duration(minutes: 1));
  }
  final value = prompt == 'XML'
      ? {'summary': 'fixture', 'xml': '<blueprint />'}
      : {'ready': true};
  if (provider == 'claude') {
    stdout.writeln(
      jsonEncode({
        'type': 'result',
        'subtype': 'success',
        'session_id': id,
        'structured_output': value,
      }),
    );
  } else {
    stdout.writeln(jsonEncode({'type': 'thread.started', 'thread_id': id}));
    stdout.writeln(
      jsonEncode({
        'type': 'item.completed',
        'item': {
          'type': 'error',
          'message': 'Model metadata for `session-fixture` not found. Defaulting to fallback metadata; this can degrade performance and cause issues.',
        },
      }),
    );
    await File(output).writeAsString(jsonEncode(value));
    stdout.writeln(jsonEncode({'type': 'turn.completed'}));
  }
}
