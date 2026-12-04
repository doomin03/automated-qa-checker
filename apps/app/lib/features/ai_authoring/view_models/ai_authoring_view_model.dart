import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';

import '../models/ai_request.dart';
import '../repositories/ai_repository.dart';
import '../services/qa_editor_conversation.dart';
import '../../run_review/models/engine_execution.dart';
import '../../run_review/repositories/engine_repository.dart';

class AiProposal {
  AiProposal({
    required this.answer,
    required PreparedScenario? original,
    required this.candidate,
    required this.source,
    required this.stamp,
    this.sourceIssue,
  }) : originalValidation = original;
  final AiAnswer answer;
  final PreparedScenario? originalValidation;
  final PreparedScenario candidate;
  final String? sourceIssue;
  PreparedScenario get original =>
      originalValidation ?? (throw StateError('원본 시나리오가 검증되지 않았습니다.'));
  final String source;
  final AiStamp stamp;
  List<String> get changes {
    if (originalValidation == null) {
      return [
        '원본 검증 오류 · ${sourceIssue ?? '유효하지 않은 QA'}',
        '제안 XML이 엔진 검증을 통과했습니다. 현재 원문과 제안 XML을 확인하세요.',
      ];
    }
    final before = original.plan['blueprint'] as Map,
        after = candidate.plan['blueprint'] as Map;
    final messages = <String>[];
    final left = {for (final n in before['flow']['nodes']) n['id']: n};
    final right = {for (final n in after['flow']['nodes']) n['id']: n};
    for (final id in {...left.keys, ...right.keys}) {
      if (!left.containsKey(id)) {
        messages.add('노드 추가: $id');
      } else if (!right.containsKey(id)) {
        messages.add('노드 삭제: $id');
      } else if (!_same(left[id], right[id])) {
        messages.add('노드 변경: $id');
      }
    }
    for (final edge in before['flow']['edges']) {
      if (!(after['flow']['edges'] as List).any((e) => _same(e, edge))) {
        messages.add('연결 제거: ${jsonEncode(edge)}');
      }
    }
    for (final edge in after['flow']['edges']) {
      if (!(before['flow']['edges'] as List).any((e) => _same(e, edge))) {
        messages.add('연결 추가: ${jsonEncode(edge)}');
      }
    }
    for (final key in {
      ...before.keys,
      ...after.keys,
    }.where((k) => k != 'flow')) {
      if (!_same(before[key], after[key])) messages.add('$key 변경');
    }
    for (final key in {
      ...(before['flow'] as Map).keys,
      ...(after['flow'] as Map).keys,
    }.where((k) => k != 'nodes' && k != 'edges')) {
      if (!_same(before['flow'][key], after['flow'][key])) {
        messages.add('flow.$key 변경');
      }
    }
    return messages.isEmpty ? ['실행 의미 변경 없음 (원문 차이는 XML에서 확인)'] : messages;
  }

  static bool _same(dynamic a, dynamic b) =>
      jsonEncode(_sorted(a)) == jsonEncode(_sorted(b));
  static dynamic _sorted(dynamic v) => v is Map
      ? {
          for (final k in (v.keys.cast<String>().toList()..sort()))
            k: _sorted(v[k]),
        }
      : v is List
      ? v.map(_sorted).toList()
      : v;
}

class AiAuthoringViewModel extends ChangeNotifier {
  AiAuthoringViewModel(this.repository, this.engine);
  final AiRepository repository;
  final EngineRepository engine;
  AiSettings settings = const AiSettings();
  int settingsRevision = 0, generation = 0;
  String status = 'idle', diagnosis = '', request = '';
  String? error;
  AiScope scope = AiScope.whole;
  AiProposal? proposal;
  final List<String> progress = [];
  bool _disposed = false;
  bool get busy =>
      ['diagnosing', 'generating', 'validating', 'cancelling'].contains(status);
  QaEditorConversation? conversation;
  List<QaEditorTurn> turns = [];
  QaEditorTurn? reviewTurn;
  bool loadingConversation = false;
  bool sendingMessage = false;
  String? conversationError;
  ({
    QaEditorConversation thread,
    QaEditorTurn turn,
    QaEditorTurn? restore,
    AiSettings author,
    List<QaEditorTurn> history,
  })?
  _submission;
  String _reply = '', _baseHash = '';
  Future<void> openConversation(QaEditorConversation thread) async {
    if (_disposed ||
        (conversation?.id == thread.id &&
            conversation?.sessions.path == thread.sessions.path)) {
      return;
    }
    conversation = thread;
    turns = [];
    reviewTurn = null;
    conversationError = null;
    loadingConversation = true;
    _notify();
    try {
      final result = await thread.read();
      if (identical(conversation, thread)) turns = result;
    } catch (e) {
      if (identical(conversation, thread)) {
        conversationError = '대화를 열 수 없습니다. $e';
      }
    } finally {
      if (identical(conversation, thread)) loadingConversation = false;
      _notify();
    }
  }

  Future<void> sendMessage(
    String text,
    Future<void> Function() dispatch, {
    QaEditorTurn? restore,
    Future<AiSettings> Function(String, String)? resolveSettings,
  }) async {
    final thread = conversation;
    final message = text.trim();
    if (_disposed ||
        thread == null ||
        busy ||
        sendingMessage ||
        loadingConversation ||
        message.isEmpty) {
      return;
    }
    final turn = restore ?? thread.start(message);
    sendingMessage = true;
    conversationError = null;
    final previous = [...turns];
    void replace(QaEditorTurn value) {
      if (!identical(conversation, thread)) return;
      turns = [...turns.where((other) => other.id != value.id), value]
        ..sort((a, b) => a.id.compareTo(b.id));
      _notify();
    }

    _notify();
    try {
      if (restore == null) {
        await thread.write(turn);
        replace(turn);
      }
      final author = resolveSettings == null
          ? settings
          : await resolveSettings(thread.provider, thread.model);
      if (_disposed || !identical(conversation, thread)) {
        if (restore == null) {
          await thread.write(turn.finish('전송 전에 선택한 QA가 변경됐습니다.', 'stale'));
        }
        return;
      }
      if (author.provider != thread.provider ||
          author.profile.model != thread.model) {
        throw const AiFailure('선택한 QA의 에이전트 설정이 변경됐습니다.');
      }
      editRequest(message);
      _submission = (
        thread: thread,
        turn: turn,
        restore: restore,
        history: previous,
        author: author,
      );
      reviewTurn = null;
      _reply = '';
      _baseHash = '';
      final beforeTicket = generation;
      await dispatch();
      final candidate = proposal;
      late QaEditorTurn result;
      if (generation == beforeTicket) {
        result = turn.finish('현재 QA 편집기에서 요청을 시작할 수 없습니다.', 'failed');
      } else if (status == 'review' &&
          candidate != null &&
          candidate.stamp.projectId == thread.projectId &&
          candidate.stamp.qaId == thread.qaId) {
        result = turn.finish(
          candidate.answer.summary,
          'proposal',
          base: _baseHash,
          area: scope.name,
          node: _selectedForChat,
        );
        if (identical(conversation, thread)) reviewTurn = result;
      } else if (status == 'answered') {
        result = turn.finish(_reply, 'answered');
      } else {
        final stopped = status == 'cancelled' || status == 'cancelling';
        result = turn.finish(
          stopped
              ? '요청을 중단했습니다.'
              : status == 'stale'
              ? '작성 중 QA 또는 선택이 변경됐습니다. 새 요청으로 현재 내용을 확인하세요.'
              : error ?? '응답을 마치지 못했습니다.',
          stopped
              ? 'cancelled'
              : status == 'stale'
              ? 'stale'
              : 'failed',
        );
      }
      if (restore != null && result.status != 'proposal') {
        if (identical(conversation, thread)) conversationError = result.reply;
      } else {
        await thread.write(
          result,
          candidate: result.status == 'proposal' && restore == null
              ? candidate!.answer.xml
              : null,
        );
        replace(result);
      }
    } catch (e) {
      if (identical(conversation, thread)) conversationError = '$e';
      if (restore == null) {
        final failed = turn.finish('$e', 'failed');
        replace(failed);
        try {
          await thread.write(failed);
        } on FileSystemException {
          /* The in-memory failure remains visible if storage is unavailable. */
        }
      }
    } finally {
      _submission = null;
      sendingMessage = false;
      _notify();
    }
  }

  String? _selectedForChat;
  Future<void> resolveMessageProposal(
    bool Function() apply, {
    required bool accept,
    required String expectedTurn,
  }) async {
    final turn = reviewTurn, thread = conversation;
    if (turn == null ||
        turn.id != expectedTurn ||
        thread == null ||
        busy ||
        sendingMessage) {
      return;
    }
    if (accept && !apply()) {
      conversationError = '현재 편집본이 바뀌었거나 다른 편집 작업이 진행 중입니다. 변경 사항을 다시 확인하세요.';
      _notify();
      return;
    }
    conversationError = null;
    if (!accept) dismiss();
    reviewTurn = null;
    final updated = turn.finish(turn.reply, accept ? 'applied' : 'dismissed');
    turns = [
      for (final item in turns)
        if (item.id == turn.id) updated else item,
    ];
    _notify();
    try {
      await thread.write(updated);
    } catch (e) {
      if (identical(conversation, thread)) {
        conversationError = '검토 기록을 저장할 수 없습니다. $e';
      }
      _notify();
    }
  }

  Future<void> undoMessage(QaEditorTurn turn, VoidCallback undo) async {
    final thread = conversation;
    if (thread == null || busy || sendingMessage || turn.status != 'applied') {
      return;
    }
    undo();
    final updated = turn.finish(turn.reply, 'undone');
    turns = [
      for (final item in turns)
        if (item.id == turn.id) updated else item,
    ];
    _notify();
    try {
      await thread.write(updated);
    } catch (e) {
      if (identical(conversation, thread)) {
        conversationError = '되돌리기 기록을 저장할 수 없습니다. $e';
      }
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void configure(AiSettings value) {
    if (busy || _disposed) return;
    if (value.provider == settings.provider &&
        value.executable == settings.executable &&
        value.model == settings.model) {
      return;
    }
    settings = value;
    settingsRevision++;
    diagnosis = '';
    invalidate();
  }

  void setScope(AiScope value) {
    if (value == scope) return;
    scope = value;
    settingsRevision++;
    invalidate();
  }

  void editRequest(String value) {
    if (request == value) return;
    request = value;
    settingsRevision++;
    invalidate();
  }

  void invalidate() {
    if (proposal != null) status = 'stale';
    _notify();
  }

  Future<void> diagnose() async {
    if (busy || _disposed) return;
    final ticket = ++generation;
    status = 'diagnosing';
    error = null;
    _notify();
    try {
      final value = await repository.diagnose(settings);
      if (!_disposed && ticket == generation) {
        diagnosis = value;
        status = 'idle';
      }
    } catch (e) {
      if (!_disposed && e is AiFailure && e.cleanupUnknown) {
        error = '$e';
        status = 'cleanup_unknown';
      } else if (!_disposed && ticket == generation) {
        error = '$e';
        status = 'failed';
      }
    }
    _notify();
  }

  Future<void> generate({
    required AiStamp stamp,
    required bool Function(AiStamp) isCurrent,
    required EngineSettings engineSettings,
    required Directory sessions,
    required String source,
    required String instructions,
    Future<Map<String, String>> Function()? loadGuides,
    required String qaPrompt,
    required String? selectedNode,
    required Map<String, dynamic> contract,
  }) async {
    if (busy || _disposed) return;
    final ticket = ++generation;
    final chat = _submission;
    if (chat != null &&
        (chat.thread.projectId != stamp.projectId ||
            chat.thread.qaId != stamp.qaId)) {
      status = 'stale';
      _notify();
      return;
    }
    proposal = null;
    error = null;
    progress.clear();
    status = 'validating';
    _notify();
    bool current() =>
        !_disposed &&
        ticket == generation &&
        isCurrent(stamp) &&
        (chat == null || identical(conversation, chat.thread));
    try {
      PreparedScenario? original;
      String? sourceIssue;
      try {
        original = await engine.validate(engineSettings, source);
      } on EngineException catch (e) {
        if (chat == null) rethrow;
        sourceIssue = e.message;
      }
      if (!current()) {
        if (!_disposed && ticket == generation) status = 'stale';
        return;
      }
      final xml = original == null
          ? null
          : await engine.exportXml(engineSettings, source);
      if (!current()) {
        if (!_disposed && ticket == generation) status = 'stale';
        return;
      }
      final blueprint = original?.plan['blueprint'];
      if (scope != AiScope.whole &&
          (blueprint == null ||
              !(blueprint['flow']['nodes'] as List).any(
                (n) => n['id'] == selectedNode,
              ))) {
        throw const AiFailure('현재 검증된 문서에서 블록을 선택하세요.');
      }
      final guides = await loadGuides?.call();
      if (!current()) {
        if (!_disposed && ticket == generation) status = 'stale';
        return;
      }
      final payload = {
        'task': chat == null
            ? 'Return summary and ONE complete qa.blueprint/v1 XML document only. Do not execute QA, commands, tools or edit files. Preserve unrelated nodes, edges, target, selectors, variables and metadata. Respect graph edges, not array order. No markdown fences. All changes are a proposal for human review.'
            : 'Respond in the user language in summary. For a question, explanation or clarification return an empty xml. Only when the user asks for an edit, return a complete qa.blueprint/v1 XML proposal, preserving unrelated nodes and graph edges. The current source is authoritative. Never execute QA, commands, tools or modify files. Never claim a proposal was applied or tested.',
        if (chat != null)
          'editorContext': {
            'projectId': stamp.projectId,
            'project': chat.thread.projectName,
            'qaId': stamp.qaId,
            'qa': chat.thread.qaName,
          },
        if (chat != null)
          'recentConversation': [
            for (final turn
                in chat.history.reversed
                    .where(
                      (t) => ![
                        'pending',
                        'failed',
                        'cancelled',
                        'stale',
                      ].contains(t.status),
                    )
                    .take(6)
                    .toList()
                    .reversed)
              {
                'user': _excerpt(turn.request),
                'agent': _excerpt(turn.reply),
                'outcome': turn.status,
              },
          ],
        'scope': scope.name,
        'selectedNodeId': selectedNode,
        'projectInstructions': instructions,
        if (guides != null && guides.isNotEmpty) 'projectGuideFiles': guides,
        'qaPrompt': qaPrompt,
        'request': request,
        if (xml != null) 'originalXml': xml else 'originalSource': source,
        if (sourceIssue != null)
          'originalValidationError': _excerpt(sourceIssue),
        'publicExecutionSchema': contract['schema'],
      };
      status = 'generating';
      _notify();
      final baseHash = sha256
          .convert(
            utf8.encode(
              jsonEncode([
                source,
                instructions,
                qaPrompt,
                if (guides != null)
                  {
                    for (final key in (guides.keys.toList()..sort()))
                      key: guides[key],
                  },
                scope.name,
                selectedNode,
              ]),
            ),
          )
          .toString();
      if (chat != null) {
        _baseHash = baseHash;
        _selectedForChat = selectedNode;
      }
      final restore = chat?.restore;
      if (restore != null && restore.baseHash != baseHash) {
        throw const AiFailure('QA 원문·지침·선택 범위가 바뀌었습니다. 최신 내용으로 다시 요청하세요.');
      }
      if (chat != null && restore == null) {
        final pending = chat.history.reversed
            .where((t) => t.status == 'proposal' && t.baseHash == baseHash)
            .firstOrNull;
        if (pending != null) {
          try {
            final previous = await chat.thread.candidate(pending);
            final contextBytes = utf8.encode(jsonEncode(payload)).length;
            if (contextBytes + utf8.encode(jsonEncode(previous)).length <
                1900 * 1024) {
              payload['previousUnappliedCandidateXml'] = previous;
            }
          } on FileSystemException {
            // The visible transcript retains the proposal summary when a local candidate file was removed.
          }
        }
      }
      if (!current()) {
        if (!_disposed && ticket == generation) status = 'stale';
        return;
      }
      final answer = restore != null
          ? AiAnswer(restore.reply, await chat!.thread.candidate(restore), '')
          : await repository.generate(
              chat == null
                  ? settings
                  : chat.author.forAuthoringSession(
                      chat.thread.id,
                      create: true,
                      allowReply: true,
                    ),
              sessions,
              jsonEncode(payload),
              (event) {
                if (!current()) return;
                if (progress.length == 100) progress.removeAt(0);
                progress.add(event);
                _notify();
              },
            );
      if (!current()) {
        if (!_disposed && ticket == generation) status = 'stale';
        return;
      }
      if (chat != null && answer.xml.trim().isEmpty) {
        if (answer.summary.trim().isEmpty) {
          throw const AiFailure('에이전트 응답이 비어 있습니다.');
        }
        _reply = answer.summary;
        status = 'answered';
        return;
      }
      status = 'validating';
      _notify();
      final candidate = await engine.validate(engineSettings, answer.xml);
      if (!current()) {
        if (!_disposed && ticket == generation) status = 'stale';
        return;
      }
      proposal = AiProposal(
        answer: answer,
        original: original,
        candidate: candidate,
        sourceIssue: sourceIssue,
        source: source,
        stamp: stamp,
      );
      status = 'review';
    } catch (e) {
      if (!_disposed && e is AiFailure && e.cleanupUnknown) {
        error = '$e';
        status = 'cleanup_unknown';
      } else if (!_disposed && ticket == generation) {
        error = '$e';
        status = isCurrent(stamp) ? 'failed' : 'stale';
      }
    } finally {
      _notify();
    }
  }

  Future<void> cancel() async {
    final token = ++generation;
    status = 'cancelling';
    proposal = null;
    _notify();
    try {
      await repository.cancel();
      if (!_disposed && token == generation) status = 'cancelled';
    } catch (e) {
      if (!_disposed && token == generation) {
        error = '$e';
        status = 'cleanup_unknown';
      }
    }
    _notify();
  }

  static String _excerpt(String value) =>
      value.length > 1600 ? value.substring(0, 1600) : value;

  void dismiss() {
    proposal = null;
    status = 'idle';
    _notify();
  }

  /// A one-off edit request belongs to the selected QA, not the provider scope.
  void resetContext() {
    if (busy || _disposed) return;
    request = '';
    scope = AiScope.whole;
    settingsRevision++;
    proposal = null;
    progress.clear();
    if (status != 'cleanup_unknown') {
      status = 'idle';
      error = null;
    }
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    generation++;
    super.dispose();
  }
}
