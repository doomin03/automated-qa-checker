import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/workbench_terminal.dart';
import '../repositories/project_conversation_repository.dart';
import '../repositories/terminal_preferences_repository.dart';
import '../services/codex_terminal_identity.dart';
import '../services/terminal_profile_service.dart';
import '../services/terminal_service.dart';
import 'voice_plan_draft.dart';

/// A real agent PTY for a project directory or an isolated voice-plan draft.
class ProjectAgentTerminalModel extends ChangeNotifier {
  ProjectAgentTerminalModel(
    this.plan,
    this.profiles,
    this.preferences, {
    this.projectRoot,
    this.projectId,
    this.tabId,
    this.tabNumber = 1,
    this.conversations,
    TerminalService? service,
  }) : service = service ?? TerminalService() {
    this.service.onOutput = _output;
    this.service.onState = (value) {
      if (value == 'closed' && !this.service.cleanupUnknown) {
        unawaited(_releaseConversation());
      }
      _notify();
    };
    terminal.onOutput = input;
    terminal.onResize = (w, h, _, _) => this.service.resize(w, h);
  }

  final Map<String, dynamic>? plan;
  final String? projectRoot;
  final String? projectId, tabId;
  final int tabNumber;
  final ProjectConversationRepository? conversations;
  ProjectConversationLease? _lease;
  CodexTerminalIdentity? _codexIdentity;
  Future<void>? _released;
  String? _conversationId;
  String? _manualLead;
  bool _submitted = false;
  bool _insertingRequest = false;
  String? get conversationId => _conversationId;
  String? activeModel;
  String? providerId;
  final TerminalProfileService profiles;
  final TerminalPreferencesRepository preferences;
  final TerminalService service;
  final terminal = WorkbenchTerminal();
  String? issue;
  String requestDraft = '';
  Directory? _workspace;
  VoicePlanDraft? _voiceDraft;
  String? get directory => _workspace?.path;
  String get state => service.state;
  bool get running => state == 'running';
  bool get started => _workspace != null;
  bool busy = false;
  bool _closing = false, _disposed = false;
  Future<void>? _opening, _ending;
  Map<String, dynamic>? candidate;
  static const guide = VoicePlanDraft.guide;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start(String provider, {String? model}) async {
    if (_closing ||
        busy ||
        service.active ||
        service.cleanupUnknown ||
        !{'claude', 'codex'}.contains(provider)) {
      return;
    }
    busy = true;
    issue = null;
    _notify();
    final opening = _start(provider, model?.trim());
    _opening = opening;
    try {
      await opening;
    } catch (e) {
      issue = e.toString();
      if (service.pid == null && !service.cleanupUnknown) {
        await _releaseConversation();
        await _removeWorkspace();
      }
    } finally {
      _opening = null;
      busy = false;
      _notify();
    }
  }

  Future<void> _start(String provider, String? model) async {
    if (model != null &&
        (model.startsWith('-') || RegExp(r'[\x00-\x1f\x7f]').hasMatch(model))) {
      throw const FormatException('에이전트 모델 이름을 확인하세요.');
    }
    final paths = await preferences.read();
    final profile = await profiles.inspect(
      provider,
      executable: paths[provider],
    );
    if (!profile.available) throw StateError('$provider · ${profile.detail}');
    if (_closing) return;
    providerId = provider;
    activeModel = model == null || model.isEmpty ? null : model;
    final modelArgs = <String>[
      if (activeModel != null) ...[
        provider == 'claude' ? '--model' : '-m',
        activeModel!,
      ],
    ];
    if (projectRoot case final path?) {
      final folder = Directory(path);
      if (!folder.isAbsolute ||
          await FileSystemEntity.type(path, followLinks: false) !=
              FileSystemEntityType.directory) {
        throw StateError('연결된 QA 프로젝트 폴더를 다시 확인하세요.');
      }
      _workspace = folder;
      await _released;
      final lease = projectId != null && tabId != null
          ? await conversations?.open(projectId!, path, tabId!, provider)
          : null;
      _lease = lease;
      _manualLead = null;
      _submitted = false;
      _conversationId = provider == 'codex' ? null : lease?.id;
      _codexIdentity = lease != null && provider == 'codex'
          ? CodexTerminalIdentity()
          : null;
      if (_codexIdentity != null) {
        // This is a new child. Keep scrollback but do not recognize the old
        // child's visible footer as proof of the new child's identity.
        terminal.write('\x1b[2J\x1b[H');
      }
      if (_closing) {
        await _releaseConversation();
        return;
      }
      final prior = lease?.id;
      final desired = lease != null && provider == 'claude' && prior == null
          ? newTerminalUuid()
          : null;
      await service.start(profile.executable, [
        ...profile.arguments(folder.path),
        ...modelArgs,
        if (lease != null && provider == 'codex') ...[
          '-c',
          'tui.status_line=["thread-id"]',
          if (prior != null) ...['resume', prior],
        ],
        if (provider == 'claude' && prior != null) ...['--resume', prior],
        if (desired != null) ...['--session-id', desired],
      ], folder.path);
      if (desired != null && identical(_lease, lease) && running) {
        _conversationId = desired;
      }
      return;
    }
    if (_workspace case final existing?) {
      await service.start(profile.executable, [
        ...profile.arguments(existing.path),
        ...modelArgs,
      ], existing.path);
      return;
    }
    final draft = await VoicePlanDraft.create(plan!);
    _voiceDraft = draft;
    final folder = _workspace = draft.directory;
    if (!_closing) {
      await service.start(profile.executable, [
        ...profile.arguments(folder.path),
        ...modelArgs,
        // Only the fresh scratch directory initialized above belongs to Checker.
        // Reopened scratch folders and user projects use the provider defaults.
        if (provider == 'codex') ...[
          '-c',
          'projects.${jsonEncode(folder.path)}.trust_level="trusted"',
        ],
      ], folder.path);
    }
  }

  void _output(String text) {
    terminal.write(text);
    final lease = _lease;
    final parser = _codexIdentity;
    if (lease == null ||
        parser == null ||
        _manualLead != null ||
        _insertingRequest) {
      return;
    }
    final id = parser.footer(terminal) ?? parser.read(text);
    if (id == null) return;
    if (lease.id != null && lease.id != id) {
      issue = '터미널이 다른 대화 ID를 보고했습니다. 저장한 프로젝트 대화를 확인하세요.';
    } else {
      _codexIdentity = null;
      issue = null;
      _conversationId = id;
      if (_submitted) unawaited(_rememberSubmitted());
    }
    _notify();
  }

  Future<void> _rememberSubmitted() async {
    final lease = _lease;
    final id = _conversationId;
    if (lease == null || id == null) return;
    try {
      await lease.remember(id);
    } catch (error) {
      if (identical(_lease, lease)) issue = '프로젝트 대화 복원 정보를 확인하세요. $error';
    }
    _notify();
  }

  Future<void> _submittedTurn() {
    _submitted = true;
    _codexIdentity?.accepting = false;
    return _rememberSubmitted();
  }

  Future<void> _releaseConversation() {
    final lease = _lease;
    if (lease == null) return _released ?? Future.value();
    _lease = null;
    return _released = lease.close().catchError((Object error) {
      issue = '프로젝트 대화 ID 저장을 마치지 못했습니다. $error';
      _notify();
    });
  }

  void input(String value) {
    try {
      service.write(value);
      if (_lease == null) return;
      final paste =
          value.startsWith('\x1b[200~') && value.endsWith('\x1b[201~');
      if (value.startsWith('\x1b') && !paste) return;
      final plain = (paste ? value.substring(6, value.length - 6) : value)
          .trim();
      if (plain.isNotEmpty) {
        _manualLead ??= plain[0];
        if (paste || _hasCodexInputPrompt()) _codexIdentity?.accepting = false;
      }
      if (!paste && (value.contains('\r') || value.contains('\n'))) {
        final sent =
            _manualLead != null &&
            _manualLead != '/' &&
            (providerId != 'codex' ||
                _conversationId != null ||
                _hasCodexInputPrompt());
        _manualLead = null;
        if (sent) {
          unawaited(_submittedTurn());
        }
      }
    } catch (e) {
      issue = '$e';
      _notify();
    }
  }

  bool _hasCodexInputPrompt() {
    final buffer = terminal.buffer;
    var found = false;
    for (int i = buffer.scrollBack; i < buffer.height; i++) {
      final row = buffer.lines[i].getText().trimLeft();
      if (!row.startsWith('›')) continue;
      final prompt = row.substring(1).trimLeft();
      // The same marker highlights a numbered option on trust/login screens.
      if (RegExp(r'^\d+[.)]\s').hasMatch(prompt)) return false;
      found = true;
    }
    return found;
  }

  Future<bool> _waitForInput(int pid) async {
    if (providerId != 'codex') return true;
    var promptFrames = 0;
    for (var attempt = 0; attempt < 40; attempt++) {
      if (_closing || !running || service.pid != pid) return false;
      promptFrames = _hasCodexInputPrompt() ? promptFrames + 1 : 0;
      // ConPTY can paint the welcome screen before the TUI begins reading.
      if (promptFrames >= 4) return true;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return false;
  }

  Future<bool> sendRequest(String text) async {
    final message = text.replaceAll('\r\n', '\n');
    final pid = service.pid;
    if (!running || busy || _closing || pid == null || message.trim().isEmpty) {
      return false;
    }
    if (utf8.encode(message).length > 16000 ||
        RegExp(r'[\x00-\x08\x0b-\x1f\x7f]')
            .hasMatch(message.replaceAll('\r\n', '\n'))) {
      issue = '요청을 일반 텍스트 16 KiB 이내로 입력하세요.';
      _notify();
      return false;
    }
    busy = true;
    issue = null;
    _notify();
    try {
      if (!await _waitForInput(pid)) {
        issue = '요청을 보내지 못했습니다. 터미널의 로그인·폴더 신뢰 및 대화 입력 화면을 확인한 뒤 다시 보내세요.';
        return false;
      }
      _codexIdentity?.accepting = false;
      _insertingRequest = true;
      service.write('\x1b[200~${message.replaceAll('\r\n', '\n')}\x1b[201~');
      // Interactive TUIs process a bracketed paste and submit as separate events.
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (_closing || !running || service.pid != pid) {
        issue = '전송 중 터미널이 종료되었습니다. 다시 시작한 뒤 요청을 확인하세요.';
        return false;
      }
      service.write('\r');
      if (!message.trimLeft().startsWith('/')) await _submittedTurn();
      if (requestDraft == text) requestDraft = '';
      return true;
    } catch (e) {
      issue = '$e';
      return false;
    } finally {
      _insertingRequest = false;
      busy = false;
      _notify();
    }
  }

  Future<Map<String, dynamic>> readDraft() =>
      _voiceDraft?.read() ?? Future.error(StateError('음성 계획 작업 사본을 먼저 여세요.'));

  Future<void> preview() async {
    if (busy || _closing) return;
    busy = true;
    candidate = null;
    issue = null;
    _notify();
    try {
      final draft = _voiceDraft;
      if (draft == null) throw StateError('음성 계획 작업 사본을 먼저 여세요.');
      candidate = await draft.preview();
    } catch (e) {
      issue = '$e';
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<bool> apply(Future<void> Function(Map<String, dynamic>) save) async {
    final reviewed = candidate;
    if (reviewed == null || busy || _closing) return false;
    busy = true;
    issue = null;
    _notify();
    try {
      final draft = _voiceDraft;
      if (draft == null) throw StateError('음성 계획 작업 사본을 먼저 여세요.');
      candidate = null;
      await draft.apply(reviewed, save);
      return true;
    } catch (e) {
      issue = '$e';
      return false;
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> close() =>
      _ending ??= _close().whenComplete(() => _ending = null);
  Future<void> _close() async {
    _closing = true;
    try {
      await _opening;
    } catch (_) {
      /* startup already reported its error */
    }
    await service.close();
    if (service.cleanupUnknown) {
      issue = '터미널 종료를 확인할 수 없어 작업 사본을 보존했습니다.';
      _notify();
      return;
    }
    await _releaseConversation();
    await _removeWorkspace();
  }

  Future<void> _removeWorkspace() async {
    if (projectRoot != null) return;
    await _voiceDraft?.close();
    _voiceDraft = null;
    _workspace = null;
  }

  @override
  void dispose() {
    _disposed = true;
    service.onOutput = null;
    service.onState = null;
    unawaited(close().catchError((Object _) {}));
    super.dispose();
  }
}
