import 'dart:async';
import 'dart:io';

import 'dart_runtime.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:automated_qa_desktop/features/ai_authoring/models/ai_request.dart';
import 'package:automated_qa_desktop/features/ai_authoring/services/ai_cli_service.dart';

class _HeldOutputProcess extends Fake implements Process {
  _HeldOutputProcess(this.child, this.stdout);
  final Process child;
  @override
  final Stream<List<int>> stdout;
  @override
  IOSink get stdin => child.stdin;
  @override
  Stream<List<int>> get stderr => child.stderr;
  @override
  int get pid => child.pid;
  @override
  Future<int> get exitCode => child.exitCode;
  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) =>
      child.kill(signal);
}

void main() {
  test('desktop provider cannot submit a headless authoring turn', () async {
    final AiCliService desktop = DesktopCliDiagnostics();
    addTearDown(desktop.dispose);
    expect(desktop, isNot(isA<StructuredAiCliService>()));
    await expectLater(
      desktop.generate(
        const AiSettings(),
        Directory.systemTemp,
        'review',
        (_) {},
      ),
      throwsA(
        isA<StateError>().having((e) => e.message, 'action', contains('터미널')),
      ),
    );
  });
  final dart = testDartExecutable();
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('qa-ai-transport-');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });
  test('diagnosis checks supported CLI, missing provider/path and auth failure without exposing credentials', () async {
    for (final authenticated in [true, false]) {
      final service = LocalAiCliService(
        startProcess: (exe, args, cwd) => Process.start(dart, [
          'test/fixtures/ai_cli_fixture.dart',
          args.singleOrNull == '--version'
              ? 'diagnose'
              : authenticated
              ? 'auth-ok'
              : 'auth-fail',
          cwd.path,
        ]),
      );
      if (authenticated) {
        expect(
          await service.diagnose(AiSettings(executable: dart)),
          contains('기존 CLI 로그인 확인'),
        );
      } else {
        await expectLater(
          service.diagnose(AiSettings(executable: dart)),
          throwsA(isA<AiFailure>()),
        );
      }
      await expectLater(
        service.diagnose(AiSettings(provider: 'claude', executable: dart)),
        throwsA(isA<AiFailure>()),
      );
      await expectLater(
        service.diagnose(const AiSettings(executable: 'missing.exe')),
        throwsA(isA<AiFailure>()),
      );
      service.dispose();
    }
  });
  test('immediate cancel starts no process and fixed arguments do not embed prompt', () async {
    var spawned = 0;
    final service = LocalAiCliService(
      startProcess: (exe, args, cwd) {
        spawned++;
        return Process.start(dart, [
          'test/fixtures/ai_cli_fixture.dart',
          'success',
          cwd.path,
        ]);
      },
    );
    final future = service.generate(
      AiSettings(executable: dart),
      dir,
      'user request',
      (_) {},
    );
    final assertion = expectLater(future, throwsA(isA<AiFailure>()));
    await service.cancel();
    await assertion;
    expect(spawned, 0);
    final args = LocalAiCliService.arguments(dir);
    expect(args.take(3), ['-a', 'never', 'exec']);
    expect(
      args,
      containsAll([
        '--ignore-user-config',
        '--ignore-rules',
        '--ephemeral',
        'read-only',
        'shell_tool',
        'apps',
        'hooks',
        'multi_agent',
        'remote_plugin',
      ]),
    );
    service.dispose();
  });
  test('actual child structured response, failure, tool, malformed and capped output', () async {
    for (final mode in ['success', 'failure', 'tool', 'invalid', 'overflow']) {
      final service = LocalAiCliService(
        maxStdout: 12000,
        startProcess: (exe, args, cwd) => Process.start(dart, [
          'test/fixtures/ai_cli_fixture.dart',
          mode,
          cwd.path,
        ]),
      );
      final request = service.generate(
        AiSettings(executable: dart),
        dir,
        'no commands',
        (_) {},
      );
      if (mode == 'success') {
        final answer = await request;
        expect(answer.xml, '<blueprint />');
        expect(
          File('${answer.sessionDirectory}/candidate.xml').existsSync(),
          isTrue,
        );
      } else {
        await expectLater(request, throwsA(isA<AiFailure>()));
      }
      service.dispose();
    }
  });
  test('a held output pipe cannot keep a canceled turn waiting for the generation deadline', () async {
    final held = StreamController<List<int>>();
    addTearDown(held.close);
    final started = Completer<Process>();
    final service = LocalAiCliService(
      deadline: const Duration(minutes: 2),
      closeBudget: const Duration(milliseconds: 150),
      startProcess: (_, _, cwd) async {
        final child = await Process.start(dart, [
          'test/fixtures/ai_cli_fixture.dart',
          'hang',
          cwd.path,
        ]);
        unawaited(child.stdout.drain<void>());
        started.complete(child);
        return _HeldOutputProcess(child, held.stream);
      },
    );
    addTearDown(service.dispose);
    final result = expectLater(
      service.generate(AiSettings(executable: dart), dir, 'request', (_) {}),
      throwsA(
        isA<AiFailure>()
            .having((e) => e.cleanupUnknown, 'pipe cleanup unconfirmed', isTrue)
            .having((e) => e.message, 'cancel reason', contains('취소')),
      ),
    );
    final child = await started.future;
    await service.cancel();
    await result.timeout(const Duration(seconds: 8));
    await child.exitCode.timeout(const Duration(seconds: 3));
  });
  for (final provider in ['codex', 'claude']) {
    test(
      '$provider readiness and generation have independent timeouts and a timed-out resume can retry',
      () async {
        const nativeId = '0199e08e-46c7-7001-98e1-2ae107d5cdfc';
        final settings = AiSettings(provider: provider, executable: dart);
        final calls = <List<String>>[];
        LocalAiCliService transport(Duration deadline) {
          final cli = LocalAiCliService(
            deadline: deadline,
            readinessDeadline: const Duration(milliseconds: 80),
            startProcess: (_, args, cwd) {
              calls.add(args);
              final output = provider == 'codex'
                  ? args[args.indexOf('--output-last-message') + 1]
                  : '';
              return Process.start(dart, [
                'test/fixtures/ai_conversation_fixture.dart',
                provider,
                nativeId,
                output,
              ]);
            },
          );
          addTearDown(cli.dispose);
          return cli;
        }

        final cli = transport(const Duration(seconds: 10));
        const schema = {'type': 'object'};
        await expectLater(
          cli.generateObject(
            settings.forAuthoringSession(
              'a',
              create: true,
              readinessProbe: true,
            ),
            dir,
            'WAIT',
            schema,
          ),
          throwsA(
            isA<AiFailure>().having(
              (e) => e.message,
              'reason',
              contains('AI 세션 연결 요청이 80밀리초'),
            ),
          ),
        );
        // A failed handshake has no confirmed provider binding. Creating a
        // conversation with an authoring turn still gets the generation budget.
        expect(
          await cli.generateObject(
            settings.forAuthoringSession('a', create: true),
            dir,
            'prepare',
            schema,
          ),
          {'ready': true},
        );
        final resumed = settings.forAuthoringSession('a');
        await expectLater(
          transport(const Duration(milliseconds: 90))
              .generateObject(resumed, dir, 'WAIT', schema),
          throwsA(
            isA<AiFailure>().having(
              (e) => e.message,
              'reason',
              contains('AI 생성 요청이 90밀리초'),
            ),
          ),
        );
        expect(calls, hasLength(3));
        expect(
          (await cli.generate(resumed, dir, 'XML', (_) {})).xml,
          '<blueprint />',
        );
        expect(calls, hasLength(4));
        for (final args in calls.skip(2)) {
          expect(
            args,
            containsAllInOrder([
              provider == 'codex' ? 'resume' : '--resume',
              nativeId,
            ]),
          );
        }
      },
    );
  }
  test(
    'timeout and explicit cancellation stop owned child within finite budget',
    () async {
      for (final explicit in [true, false]) {
        Process? process;
        final started = Completer<void>();
        final service = LocalAiCliService(
          deadline: const Duration(milliseconds: 700),
          closeBudget: const Duration(seconds: 2),
          startProcess: (exe, args, cwd) async {
            process = await Process.start(dart, [
              'test/fixtures/ai_cli_fixture.dart',
              'hang',
              cwd.path,
            ]);
            started.complete();
            return process!;
          },
        );
        final watch = Stopwatch()..start();
        final future = service.generate(
          AiSettings(executable: dart),
          dir,
          'request',
          (_) {},
        );
        final assertion = expectLater(future, throwsA(isA<AiFailure>()));
        await started.future;
        if (explicit) await service.cancel();
        await assertion;
        await process!.exitCode.timeout(const Duration(seconds: 3));
        expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
        service.dispose();
      }
    },
  );
}
