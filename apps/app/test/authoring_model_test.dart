import 'dart:io';

import 'package:automated_qa_desktop/core/authoring_profile.dart';
import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/ai_authoring/services/ai_cli_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart_runtime.dart';

void main() {
  for (final provider in ['codex', 'claude']) {
    test(
      '$provider forwards an explicit model as one argument and omits the CLI default',
      () async {
        final dir = await Directory.systemTemp.createTemp('author-model-');
        addTearDown(() => dir.delete(recursive: true));
        final dart = testDartExecutable();
        for (final model in ['', 'fixture-v1:0[1m]']) {
          final service = LocalAiCliService(
            startProcess: (exe, args, cwd) {
              if (model.isEmpty) {
                expect(args, isNot(contains('--model')));
              } else {
                expect(args.where((a) => a == '--model'), hasLength(1));
                expect(args[args.indexOf('--model') + 1], model);
              }
              return Process.start(dart, [
                'test/fixtures/ai_cli_fixture.dart',
                provider == 'claude' ? 'claude-ok' : 'success',
                cwd.path,
              ]);
            },
          );
          addTearDown(service.dispose);
          await service.generateObject(
            AiSettings(provider: provider, executable: dart, model: model),
            dir,
            'request',
            {'type': 'object'},
          );
        }
      },
    );
  }
  test('invalid model IDs are rejected before authoring, provider and model round trip without local paths', () {
    expect(
      AuthoringProfile.read({'provider': 'codex', 'model': ''}).model,
      isEmpty,
    );
    expect(
      const AiSettings(
        provider: 'claude',
        executable: 'C:/machine/private.exe',
        model: ' demo/1 ',
      ).profile.toJson(),
      {'provider': 'claude', 'model': 'demo/1'},
    );
    for (final id in ['--help', 'foo bar', 'a\nb', 'x' * 257]) {
      expect(() => AuthoringProfile.normalizeModel(id), throwsFormatException);
    }
    expect(
      () => AuthoringProfile.read({'provider': 'unknown', 'model': ''}),
      throwsFormatException,
    );
  });
}
