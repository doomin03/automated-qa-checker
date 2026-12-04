import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/ai_request.dart';
import 'provider_conversation.dart';

abstract interface class AiCliService {
  Future<String> diagnose(AiSettings settings);
  Future<AiAnswer> generate(
    AiSettings settings,
    Directory sessionRoot,
    String prompt,
    void Function(String) onProgress,
  );
  Future<void> cancel();
  void dispose();
}

abstract interface class StructuredAiCliService {
  Future<Map<String, dynamic>> generateObject(
    AiSettings settings,
    Directory sessions,
    String prompt,
    Map<String, dynamic> schema,
  );
}

/// Desktop screens can inspect installation and login. Authoring uses the
/// project's interactive PTY, including its existing provider conversation.
class DesktopCliDiagnostics implements AiCliService {
  final _diagnostics = LocalAiCliService();

  @override
  Future<String> diagnose(AiSettings settings) =>
      _diagnostics.diagnose(settings);

  @override
  Future<AiAnswer> generate(
    AiSettings settings,
    Directory sessionRoot,
    String prompt,
    void Function(String) onProgress,
  ) async {
    throw StateError('프로젝트 에이전트 터미널에서 요청을 입력하세요.');
  }

  @override
  Future<void> cancel() => _diagnostics.cancel();

  @override
  void dispose() => _diagnostics.dispose();
}

/// Runs only a fixed definition-authoring adapter. No user shell command text.
class LocalAiCliService implements AiCliService, StructuredAiCliService {
  LocalAiCliService({
    this.deadline = const Duration(minutes: 30),
    this.readinessDeadline = const Duration(minutes: 3),
    this.closeBudget = const Duration(seconds: 7),
    this.maxStdout = 4 * 1024 * 1024,
    this.maxStderr = 1024 * 1024,
    this.startProcess,
  });
  final Duration deadline, readinessDeadline, closeBudget;
  final int maxStdout, maxStderr;
  final Future<Process> Function(
    String executable,
    List<String> arguments,
    Directory cwd,
  )?
  startProcess;
  Process? _process;
  bool _busy = false, _cancelled = false, _disposed = false;
  bool _operationBusy = false, _cleanupUnknown = false;
  int _epoch = 0;
  Future<void>? _stopping;
  Completer<void>? _abortCommand;
  static const schema = {
    'type': 'object',
    'properties': {
      'summary': {'type': 'string'},
      'xml': {'type': 'string'},
    },
    'required': ['summary', 'xml'],
    'additionalProperties': false,
  };
  static List<String> arguments(
    Directory session, {
    String model = '',
    bool persistent = false,
    String? resumeId,
  }) => [
    '-a',
    'never',
    'exec',
    '--sandbox',
    'read-only',
    '--color',
    'never',
    if (resumeId != null) 'resume',
    if (model.isNotEmpty) ...['--model', model],
    '--ignore-user-config',
    '--ignore-rules',
    if (!persistent) '--ephemeral',
    '--skip-git-repo-check',
    '--disable',
    'shell_tool',
    '--disable',
    'apps',
    '--disable',
    'hooks',
    '--disable',
    'multi_agent',
    '--disable',
    'remote_plugin',
    '-c',
    'agents.enabled=false',
    if (persistent) ...['-c', 'project_doc_max_bytes=0'],
    '-c',
    'web_search="disabled"',
    '--json',
    '--output-schema',
    '${session.path}${Platform.pathSeparator}schema.json',
    '--output-last-message',
    '${session.path}${Platform.pathSeparator}answer.json',
    ?resumeId,
    '-',
  ];
  Future<void> _check(AiSettings settings) async {
    if (_disposed) throw const AiFailure('AI 연결이 종료되었습니다.');
    if (!const ['codex', 'claude'].contains(settings.provider)) {
      throw const AiFailure('지원하지 않는 AI 작성 도구입니다.');
    }
    if (!File(settings.executable).isAbsolute ||
        !await File(settings.executable).exists()) {
      throw AiFailure('설치된 ${settings.provider} 실행 파일의 절대 경로를 지정하세요.');
    }
  }

  Future<T> _operation<T>(Future<T> Function(int) action) async {
    if (_operationBusy || _disposed || _cleanupUnknown) {
      throw const AiFailure('AI 작업 중이거나 이전 프로세스 정리가 확인되지 않았습니다. 연결을 다시 확인하세요.');
    }
    _operationBusy = true;
    _cancelled = false;
    _stopping = null;
    final token = ++_epoch;
    try {
      return await action(token);
    } finally {
      _operationBusy = false;
    }
  }

  void _guard(int token) {
    if (_disposed || _cancelled || token != _epoch) {
      throw const AiFailure('AI 생성이 취소되었습니다.');
    }
  }

  @override
  Future<String> diagnose(AiSettings settings) => _operation((token) async {
    await _check(settings);
    _guard(token);
    final version = await _command(
      settings,
      ['--version'],
      Directory.systemTemp,
      '',
      (_) {},
      structured: false,
      budget: const Duration(seconds: 15),
      operation: 'CLI 버전 확인',
    );
    _guard(token);
    if (settings.provider == 'claude') {
      if (!version.contains('Claude Code')) {
        throw const AiFailure('선택한 실행 파일이 Claude Code인지 확인하세요.');
      }
      final auth = await _command(
        settings,
        ['auth', 'status', '--json'],
        Directory.systemTemp,
        '',
        (_) {},
        structured: false,
        includeStderr: false,
        budget: const Duration(seconds: 15),
        operation: 'Claude 로그인 확인',
      );
      _guard(token);
      try {
        final status = jsonDecode(auth);
        if (status is Map && status['loggedIn'] == true) {
          return '${version.trim()} · 기존 CLI 로그인 확인';
        }
      } on FormatException {
        throw const AiFailure('Claude 로그인 응답을 확인할 수 없습니다.');
      }
      throw const AiFailure('Claude Code에서 로그인한 뒤 다시 시도하세요.');
    }
    if (!version.trim().startsWith('codex-cli ')) {
      throw const AiFailure('지원되는 Codex CLI가 아닙니다.');
    }
    final auth = await _command(
      settings,
      ['login', 'status'],
      Directory.systemTemp,
      '',
      (_) {},
      structured: false,
      budget: const Duration(seconds: 15),
      operation: 'Codex 로그인 확인',
    );
    _guard(token);
    return '${version.trim()} · ${auth.toLowerCase().contains('logged in') ? '기존 CLI 로그인 확인' : '로그인 상태는 CLI에서 확인하세요'}';
  });
  @override
  Future<AiAnswer> generate(
    AiSettings settings,
    Directory sessionRoot,
    String prompt,
    void Function(String) onProgress,
  ) => _operation((token) async {
    final (session, value) = await _response(
      settings,
      sessionRoot,
      prompt,
      onProgress,
      token,
      schema,
    );
    if (value['xml'] == '' &&
        value['summary'] is String &&
        (value['summary'] as String).trim().isNotEmpty) {
      if (settings.allowConversationReply && value.length == 2) {
        return AiAnswer(value['summary'], '', session.path);
      }
      throw AiFailure('실행 가능한 QA를 만들 근거가 부족합니다. ${value['summary']}');
    }
    if (value.length != 2 ||
        value['summary'] is! String ||
        value['xml'] is! String ||
        utf8.encode(value['xml']).length > 1024 * 1024 ||
        !value['xml'].trimLeft().startsWith('<')) {
      throw const AiFailure('AI 응답은 summary와 1 MiB 이하의 전체 XML이어야 합니다.');
    }
    final candidate = File(
      '${session.path}${Platform.pathSeparator}candidate.xml',
    );
    await candidate.create(exclusive: true);
    _guard(token);
    await candidate.writeAsString(value['xml'], flush: true);
    _guard(token);
    return AiAnswer(value['summary'], value['xml'], session.path);
  });

  @override
  Future<Map<String, dynamic>> generateObject(
    AiSettings settings,
    Directory sessions,
    String prompt,
    Map<String, dynamic> schema,
  ) => _operation((token) async {
    final result = await _response(
      settings,
      sessions,
      prompt,
      (_) {},
      token,
      schema,
    );
    return result.$2;
  });

  Future<(Directory, Map<String, dynamic>)> _response(
    AiSettings settings,
    Directory sessionRoot,
    String prompt,
    void Function(String) onProgress,
    int token,
    Map<String, dynamic> schema,
  ) async {
    await _check(settings);
    _guard(token);
    final model = settings.profile.model;
    if (utf8.encode(prompt).length > 2 * 1024 * 1024) {
      throw const AiFailure('AI 요청이 2 MiB 제한을 초과했습니다.');
    }
    return ProviderConversation.withSession(
      settings,
      sessionRoot,
      (conversation) => _runTurn(
        settings,
        sessionRoot,
        prompt,
        onProgress,
        token,
        schema,
        model,
        conversation,
      ),
    );
  }

  Future<(Directory, Map<String, dynamic>)> _runTurn(
    AiSettings settings,
    Directory sessionRoot,
    String prompt,
    void Function(String) onProgress,
    int token,
    Map<String, dynamic> schema,
    String model,
    ProviderConversation? conversation,
  ) async {
    sessionRoot = conversation?.directory ?? sessionRoot;
    await sessionRoot.create(recursive: true);
    _guard(token);
    final session = await sessionRoot.createTemp('request-');
    _guard(token);
    await File('${session.path}${Platform.pathSeparator}schema.json')
        .writeAsString(jsonEncode(schema), flush: true);
    _guard(token);
    final answer = File('${session.path}${Platform.pathSeparator}answer.json');
    Object? nativeId;
    final workingDirectory = conversation?.directory ?? session;
    if (settings.provider == 'claude') {
      final raw = await _command(
        settings,
        [
          '-p',
          if (model.isNotEmpty) ...['--model', model],
          '--safe-mode',
          '--restricted',
          '--strict-mcp-config',
          '--disable-slash-commands',
          if (conversation == null) '--no-session-persistence',
          if (conversation?.previousId case final id?) ...['--resume', id],
          '--tools',
          '',
          '--output-format',
          'json',
          '--json-schema',
          jsonEncode(schema),
        ],
        workingDirectory,
        prompt,
        onProgress,
        structured: false,
        includeStderr: false,
      );
      _guard(token);
      dynamic result;
      try {
        result = jsonDecode(raw);
      } on FormatException {
        throw const AiFailure('Claude 응답을 읽을 수 없습니다.');
      }
      if (result is! Map ||
          result['type'] != 'result' ||
          result['subtype'] != 'success' ||
          result['is_error'] == true ||
          result['structured_output'] is! Map<String, dynamic>) {
        throw const AiFailure('Claude가 완성된 구조화 응답을 반환하지 않았습니다.');
      }
      nativeId = result['session_id'];
      await answer.create(exclusive: true);
      await answer.writeAsString(
        jsonEncode(result['structured_output']),
        flush: true,
      );
    } else {
      await _command(
        settings,
        arguments(
          session,
          model: model,
          persistent: conversation != null,
          resumeId: conversation?.previousId,
        ),
        workingDirectory,
        prompt,
        onProgress,
        onThreadStarted: conversation == null
            ? null
            : (id) {
                if (!ProviderConversation.validId(id) ||
                    nativeId != null && nativeId != id) {
                  throw const FormatException('AI 세션 ID가 일치하지 않습니다.');
                }
                nativeId = id;
              },
      );
    }
    _guard(token);
    if (await FileSystemEntity.type(answer.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw const AiFailure('AI 최종 응답 파일이 없습니다.');
    }
    _guard(token);
    final handle = await answer.open();
    late List<int> bytes;
    try {
      bytes = await handle.read(2 * 1024 * 1024 + 1);
    } finally {
      await handle.close();
    }
    _guard(token);
    if (bytes.length > 2 * 1024 * 1024) throw const AiFailure('AI 응답이 너무 큽니다.');
    dynamic value;
    try {
      value = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const AiFailure('AI가 올바른 구조 응답을 반환하지 않았습니다.');
    }
    if (value is! Map<String, dynamic>) {
      throw const AiFailure('AI 응답에 JSON 객체가 필요합니다.');
    }
    await conversation?.confirm(nativeId, session);
    _guard(token);
    return (session, value);
  }

  Future<String> _command(
    AiSettings settings,
    List<String> args,
    Directory cwd,
    String input,
    void Function(String) progress, {
    bool structured = true,
    bool includeStderr = true,
    void Function(Object?)? onThreadStarted,
    Duration? budget,
    String? operation,
  }) async {
    if (_busy || _disposed) throw const AiFailure('다른 AI 요청이 진행 중입니다.');
    _busy = true;
    Process? child;
    StreamSubscription<List<int>>? out, err;
    Timer? timer;
    String? failure;
    final output = <int>[], errors = <int>[];
    final doneOut = Completer<void>(),
        doneErr = Completer<void>(),
        aborted = Completer<void>();
    _abortCommand = aborted;
    final lines = StringBuffer();
    var total = 0, errorTotal = 0, terminal = false;
    void stop(String reason) {
      failure ??= reason;
      unawaited(cancel());
    }

    void eventLine(String line) {
      if (line.trim().isEmpty) return;
      try {
        final event = jsonDecode(line);
        final type = event['type'];
        if (type == 'thread.started') onThreadStarted?.call(event['thread_id']);
        if (type == 'turn.failed' || type == 'error') {
          stop('AI 요청이 실패했습니다. CLI 인증/모델 가용성을 확인하세요.');
          return;
        }
        final item = event['item'];
        // An uncatalogued custom model may complete successfully using fallback metadata.
        // Codex reports that diagnostic as an "error" item before the turn starts.
        if (type == 'item.completed' &&
            item is Map &&
            item['type'] == 'error') {
          final message = item['message'];
          if (message is String &&
              message.startsWith('Model metadata for `') &&
              message.contains(
                '` not found. Defaulting to fallback metadata',
              )) {
            return;
          }
          stop('AI CLI에서 작성 오류를 보고했습니다. 모델 설정과 CLI 상태를 확인하세요.');
          return;
        }
        if (item is Map &&
            !['agent_message', 'reasoning'].contains(item['type'])) {
          stop('정의 생성 중 도구 이벤트가 발생하여 후보를 거절했습니다.');
          return;
        }
        if (type == 'turn.completed') terminal = true;
        if ([
          'thread.started',
          'turn.started',
          'item.started',
          'item.completed',
          'turn.completed',
        ].contains(type)) {
          progress(type.toString());
        }
      } catch (_) {
        stop('AI 진행 응답이 올바른 JSONL이 아닙니다.');
      }
    }

    // Chunk boundaries may split UTF-8; JSONL decoding happens on full lines below.
    final pending = <int>[];
    try {
      child = await (startProcess != null
          ? startProcess!(settings.executable, args, cwd)
          : Process.start(
              settings.executable,
              args,
              workingDirectory: cwd.path,
              runInShell: false,
              mode: ProcessStartMode.normal,
            ));
      _process = child;
      if (_cancelled || _disposed) {
        _stopping = null;
        stop('AI 생성이 취소되었습니다.');
      }
      out = child.stdout.listen(
        (bytes) {
          total += bytes.length;
          if (total > maxStdout) {
            stop('AI 표준 출력 제한을 초과했습니다.');
            return;
          }
          if (structured) {
            pending.addAll(bytes);
            int newline;
            while ((newline = pending.indexOf(10)) >= 0) {
              final line = pending.sublist(0, newline);
              pending.removeRange(0, newline + 1);
              try {
                eventLine(utf8.decode(line));
              } catch (_) {
                stop('AI 출력 인코딩 오류');
              }
            }
          } else {
            output.addAll(bytes);
          }
        },
        onError: (_) {
          stop('AI 출력 읽기 실패');
          if (!doneOut.isCompleted) doneOut.complete();
        },
        onDone: () {
          if (!doneOut.isCompleted) doneOut.complete();
        },
      );
      err = child.stderr.listen(
        (bytes) {
          errorTotal += bytes.length;
          if (errorTotal > maxStderr) {
            stop('AI 진단 출력 제한을 초과했습니다.');
            return;
          }
          if (!structured && includeStderr) errors.addAll(bytes);
        },
        onError: (_) {
          if (!doneErr.isCompleted) doneErr.complete();
        },
        onDone: () {
          if (!doneErr.isCompleted) doneErr.complete();
        },
      );
      final limit =
          budget ??
          (settings.sessionReadinessProbe ? readinessDeadline : deadline);
      final task =
          operation ?? (settings.sessionReadinessProbe ? 'AI 세션 연결' : 'AI 생성');
      timer = Timer(limit, () {
        final duration = limit.inSeconds < 1
            ? '${limit.inMilliseconds}밀리초'
            : limit.inSeconds % 60 == 0
            ? '${limit.inMinutes}분'
            : '${limit.inSeconds}초';
        stop('$task 요청이 $duration 안에 완료되지 않아 이번 요청을 중단했습니다.');
      });
      child.stdin.add(utf8.encode(input));
      unawaited(child.stdin.close().catchError((_) {}));
      final exit = child.exitCode;
      final complete = Future.wait([exit, doneOut.future, doneErr.future]);
      await Future.any([complete, aborted.future]);
      timer.cancel();
      if (failure != null || _cancelled || _disposed) {
        await cancel();
        try {
          await complete.timeout(closeBudget);
        } on TimeoutException {
          _cleanupUnknown = true;
          failure =
              '${failure ?? 'AI 생성이 취소되었습니다.'} 프로세스/출력 파이프 정리 미확인: 앱을 다시 열기 전에 소유 CLI 작업을 확인하세요.';
        }
      } else {
        await complete;
      }
      if (failure != null) {
        throw AiFailure(failure!, cleanupUnknown: _cleanupUnknown);
      }
      if (_cancelled || _disposed) throw const AiFailure('AI 생성이 취소되었습니다.');
      if (await exit != 0) {
        throw const AiFailure('AI CLI가 실패했습니다. 외부 CLI 로그인·모델·지원 옵션을 확인하세요.');
      }
      if (structured) {
        if (pending.isNotEmpty) eventLine(utf8.decode(pending));
        if (failure != null || !terminal) {
          throw const AiFailure('AI 요청의 정상 완료가 확인되지 않았습니다.');
        }
      }
      lines.write(utf8.decode(output));
      lines.write(utf8.decode(errors));
      return lines.toString();
    } on ProcessException {
      throw const AiFailure('AI CLI를 시작할 수 없습니다. 실행 경로를 확인하세요.');
    } finally {
      timer?.cancel();
      _abortCommand = null;
      await out?.cancel();
      await err?.cancel();
      _process = null;
      _busy = false;
    }
  }

  @override
  Future<void> cancel() {
    _epoch++;
    _cancelled = true;
    final signal = _abortCommand;
    if (signal != null && !signal.isCompleted) signal.complete();
    return _stopping ??= _terminate();
  }

  Future<void> _terminate() async {
    final child = _process;
    if (child == null) return;
    // Codex exec has no public stdin cancellation protocol. Stop only our tree.
    if (Platform.isWindows) {
      Process? killer;
      try {
        killer = await Process.start(
          '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\System32\\taskkill.exe',
          ['/PID', '${child.pid}', '/T', '/F'],
          runInShell: false,
        );
        unawaited(killer.stdout.drain<void>());
        unawaited(killer.stderr.drain<void>());
        await killer.exitCode.timeout(const Duration(seconds: 5));
      } catch (_) {
        killer?.kill();
        child.kill();
      }
    } else {
      child.kill();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(cancel());
  }
}
