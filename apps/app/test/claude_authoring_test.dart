import 'dart:io';

import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/ai_authoring/services/ai_cli_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart_runtime.dart';

void main() {
  test('Claude supports structured answers, ignores diagnostic output and rejects free text', () async {
    final workspace = await Directory.systemTemp.createTemp('checker-claude-');
    addTearDown(() => workspace.delete(recursive: true));
    final dart = testDartExecutable();
    var mode = 'claude-ok';
    final service = LocalAiCliService(
      startProcess: (exe, args, cwd) {
        expect(
          args,
          containsAll([
            '--restricted',
            '--safe-mode',
            '--strict-mcp-config',
            '--no-session-persistence',
            '--json-schema',
          ]),
        );
        expect(args[args.indexOf('--tools') + 1], isEmpty);
        expect(args, isNot(contains('private source text')));
        return Process.start(dart, [
          'test/fixtures/ai_cli_fixture.dart',
          mode,
          cwd.path,
        ]);
      },
    );
    addTearDown(service.dispose);
    Future<Map<String, dynamic>> generate() => service.generateObject(
      AiSettings(provider: 'claude', executable: dart),
      workspace,
      'private source text',
      {'type': 'object'},
    );
    expect(await generate(), {'accepted': true});
    mode = 'claude-free-text';
    await expectLater(generate(), throwsA(isA<AiFailure>()));
  });
}
