import 'dart:async';
import 'dart:io';

import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/ai_authoring/services/ai_cli_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart_runtime.dart';

void main() {
  const first = '0199e08e-46c7-7001-98e1-2ae107d5cdfc';
  const second = '6830425a-e630-4bbe-81f6-d82549015b4a';
  const schema = {'type': 'object'};
  final dart = testDartExecutable();
  for (final provider in ['codex', 'claude']) {
    test(
      '$provider opens a native conversation, resumes only its own ID after restart and rejects mismatched IDs',
      () async {
        final root = await Directory.systemTemp.createTemp('qa-conversations-');
        addTearDown(() => root.delete(recursive: true));
        final settings = AiSettings(
          provider: provider,
          executable: dart,
          model: 'session-fixture',
        );
        var currentId = first;
        final calls = <List<String>>[];
        final locations = <String>[];
        LocalAiCliService service({Completer<void>? spawned}) {
          final cli = LocalAiCliService(
            startProcess: (_, arguments, cwd) {
              calls.add(arguments);
              locations.add(cwd.path);
              spawned?.complete();
              final output = provider == 'codex'
                  ? arguments[arguments.indexOf('--output-last-message') + 1]
                  : '';
              return Process.start(dart, [
                'test/fixtures/ai_conversation_fixture.dart',
                provider,
                currentId,
                output,
              ]);
            },
          );
          addTearDown(cli.dispose);
          return cli;
        }

        final a = settings.forAuthoringSession('local-a');
        final b = settings.forAuthoringSession('local-b');
        await expectLater(
          service().generateObject(a, root, 'draft', schema),
          throwsA(
            isA<AiFailure>().having(
              (e) => e.message,
              'message',
              contains('대화 ID'),
            ),
          ),
        );
        expect(calls, isEmpty);
        expect(
          await service().generateObject(
            settings.forAuthoringSession('local-a', create: true),
            root,
            'prepare',
            schema,
          ),
          {'ready': true},
        );
        expect(
          calls.last,
          isNot(
            contains(
              provider == 'codex' ? '--ephemeral' : '--no-session-persistence',
            ),
          ),
        );
        final resume = provider == 'codex' ? 'resume' : '--resume';
        expect(calls.last, isNot(contains(resume)));
        if (provider == 'codex') {
          expect(calls.last, contains('project_doc_max_bytes=0'));
        }
        expect(
          calls.last[calls.last.indexOf('--model') + 1],
          'session-fixture',
        );
        currentId = second;
        expect(
          await service().generateObject(
            settings.forAuthoringSession('local-b', create: true),
            root,
            'prepare',
            schema,
          ),
          {'ready': true},
        );
        expect(calls.last, isNot(contains(resume)));
        expect(locations.last, isNot(locations.first));
        await service().generateObject(b, root, 'draft', schema);
        expect(calls.last, containsAll([resume, second]));
        // A bad resume must not replace the trusted native binding.
        await expectLater(
          service().generateObject(a, root, 'draft', schema),
          throwsA(isA<AiFailure>()),
        );
        expect(calls.last, containsAll([resume, first]));
        currentId = first;
        final spawned = Completer<void>();
        final waiting = service(spawned: spawned);
        final stopped = expectLater(
          waiting.generateObject(a, root, 'WAIT', schema),
          throwsA(isA<AiFailure>()),
        );
        await spawned.future;
        final before = calls.length;
        await expectLater(
          service().generateObject(a, root, 'overlap', schema),
          throwsA(
            isA<AiFailure>().having(
              (e) => e.message,
              'message',
              contains('작성 중'),
            ),
          ),
        );
        expect(calls.length, before);
        await waiting.cancel();
        await stopped;
        final answer = await service().generate(a, root, 'XML', (_) {});
        expect(answer.xml, '<blueprint />');
        expect(calls.last, containsAll([resume, first]));
        expect(locations.last, locations.first);
        expect(
          await File('${answer.sessionDirectory}/candidate.xml').exists(),
          isTrue,
        );
        currentId = 'invalid-id';
        await expectLater(
          service().generateObject(
            settings.forAuthoringSession('invalid', create: true),
            root,
            'prepare',
            schema,
          ),
          throwsA(isA<AiFailure>()),
        );
      },
    );
  }
}
