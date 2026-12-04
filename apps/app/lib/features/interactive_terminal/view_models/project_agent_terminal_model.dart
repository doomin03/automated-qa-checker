import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/workbench_terminal.dart';
import '../repositories/terminal_preferences_repository.dart';
import '../services/terminal_profile_service.dart';
import '../services/terminal_service.dart';

/// A real agent PTY for a project directory or an isolated voice-plan draft.
class ProjectAgentTerminalModel extends ChangeNotifier {
  ProjectAgentTerminalModel(
    this.plan,
    this.profiles,
    this.preferences, {
    this.projectRoot,
    TerminalService? service,
  }) : service = service ?? TerminalService() {
    this.service.onOutput = terminal.write;
    this.service.onState = (_) => _notify();
    terminal.onOutput = input;
    terminal.onResize = (w, h, _, _) => this.service.resize(w, h);
  }

  final Map<String, dynamic>? plan;
  final String? projectRoot;
  String? providerId;
  final TerminalProfileService profiles;
  final TerminalPreferencesRepository preferences;
  final TerminalService service;
  final terminal = WorkbenchTerminal();
  String? issue;
  String requestDraft = '';
  Directory? _workspace;
  String? _root;
  String? get directory => _workspace?.path;
  String get state => service.state;
  bool get running => state == 'running';
  bool get started => _workspace != null;
  bool busy = false;
  bool _closing = false, _disposed = false;
  Future<void>? _opening, _ending;
  Map<String, dynamic>? candidate;
  Map<String, dynamic>? _appliedPlan;
  static const guide = '''# 체커 음성 QA 작업
voice-plan.json은 체커에서 연 프로젝트의 음성 QA 계획 사본입니다.
담당자의 요청에 따라 현재 계획의 절차를 설명하거나 이 파일을 수정하고, 변경 내용을 같은 터미널에 간단히 답하세요.
id, schemaVersion, 실제 등록된 WAV의 fixture 해시를 보존하세요. steps에는 speech, silence, observe를 사용합니다.
silence의 durationMs는 밀리초입니다. observe의 selector/strategy, field, expected는 기획과 관측된 요소에 맞춰 설정하세요.
체커의 ‘변경 확인’과 ‘프로젝트에 적용’으로 계획을 저장하고, 음성 QA 화면의 실행으로 기기 응답을 대조합니다.
담당자가 체커에서 기기 실행을 연결하면 run-session.json에 해당 세션의 실행 요청 형식과 결과를 읽는 방법이 있습니다.
실기기 확인은 이 실행 요청을 통해 체커가 처리합니다. 직접 ADB를 호출하거나 기기 제어 스크립트를 만들지 마세요.
PC 재생 완료와 대상 앱의 녹음·인식·화면 검증 결과를 각각 구분하세요.
계정이나 비밀번호, 개인 화면·녹음 원본을 터미널 출력 또는 계획에 넣지 마세요.
''';

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start(String provider) async {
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
    final opening = _start(provider);
    _opening = opening;
    try {
      await opening;
    } catch (e) {
      issue = e.toString();
      if (service.pid == null && !service.cleanupUnknown) {
        await _removeWorkspace();
      }
    } finally {
      _opening = null;
      busy = false;
      _notify();
    }
  }

  Future<void> _start(String provider) async {
    final paths = await preferences.read();
    final profile = await profiles.inspect(
      provider,
      executable: paths[provider],
    );
    if (!profile.available) throw StateError('$provider · ${profile.detail}');
    if (_closing) return;
    providerId = provider;
    if (projectRoot case final path?) {
      final folder = Directory(path);
      if (!folder.isAbsolute ||
          await FileSystemEntity.type(path, followLinks: false) !=
              FileSystemEntityType.directory) {
        throw StateError('연결된 QA 프로젝트 폴더를 다시 확인하세요.');
      }
      _workspace = folder;
      await service.start(
        profile.executable,
        profile.arguments(folder.path),
        folder.path,
      );
      return;
    }
    if (_workspace case final existing?) {
      await service.start(
        profile.executable,
        profile.arguments(existing.path),
        existing.path,
      );
      return;
    }
    final folder = await Directory.systemTemp.createTemp('checker-voice-qa-');
    _workspace = folder;
    _root = await folder.resolveSymbolicLinks();
    await File('${folder.path}/voice-plan.json').writeAsString(
      const JsonEncoder.withIndent('  ').convert(plan),
      flush: true,
    );
    for (final entry in ['AGENTS.md', 'CLAUDE.md']) {
      await File('${folder.path}/$entry').writeAsString(guide, flush: true);
    }
    if (!_closing) {
      await service.start(profile.executable, [
        ...profile.arguments(folder.path),
        // Only the fresh scratch directory initialized above belongs to Checker.
        // Reopened scratch folders and user projects use the provider defaults.
        if (provider == 'codex') ...[
          '-c',
          'projects.${jsonEncode(folder.path)}.trust_level="trusted"',
        ],
      ], folder.path);
    }
  }

  void input(String value) {
    try {
      service.write(value);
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
    final message = text.trim();
    final pid = service.pid;
    if (!running || busy || _closing || pid == null || message.isEmpty) {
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
      service.write('\x1b[200~${message.replaceAll('\r\n', '\n')}\x1b[201~');
      // Interactive TUIs process a bracketed paste and submit as separate events.
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (_closing || !running || service.pid != pid) {
        issue = '전송 중 터미널이 종료되었습니다. 다시 시작한 뒤 요청을 확인하세요.';
        return false;
      }
      service.write('\r');
      if (requestDraft == text) requestDraft = '';
      return true;
    } catch (e) {
      issue = '$e';
      return false;
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<Map<String, dynamic>> readDraft() async {
    final folder = _workspace;
    if (folder == null || _root != await folder.resolveSymbolicLinks()) {
      throw StateError('작업 사본 폴더를 확인하세요.');
    }
    final file = File('${folder.path}/voice-plan.json');
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        File(await file.resolveSymbolicLinks()).parent.path != _root) {
      throw const FormatException('세션에 있는 voice-plan.json 원본 파일을 다시 확인하세요.');
    }
    final handle = await file.open();
    try {
      final bytes = await handle.read(256 * 1024 + 1);
      if (bytes.length > 256 * 1024) {
        throw const FormatException('음성 계획은 256 KiB까지 읽을 수 있습니다.');
      }
      final value = jsonDecode(utf8.decode(bytes));
      if (value is! Map<String, dynamic> ||
          value['id'] != plan?['id'] ||
          value['schemaVersion'] != plan?['schemaVersion']) {
        throw const FormatException('현재 음성 계획의 ID와 형식을 유지하세요.');
      }
      return value;
    } finally {
      await handle.close();
    }
  }

  Future<void> preview() async {
    if (busy || _closing) return;
    busy = true;
    candidate = null;
    issue = null;
    _notify();
    try {
      final value = await readDraft();
      if (jsonEncode(value) == jsonEncode(_appliedPlan ?? plan)) {
        issue = '에이전트가 저장한 변경이 아직 없습니다.';
      } else {
        candidate = value;
      }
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
      if (jsonEncode(reviewed) != jsonEncode(await readDraft())) {
        candidate = null;
        throw StateError('검토 중 작업 사본이 바뀌었습니다. 변경을 다시 확인하세요.');
      }
      await save(reviewed);
      _appliedPlan = reviewed;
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
    await _removeWorkspace();
  }

  Future<void> _removeWorkspace() async {
    if (projectRoot != null) return;
    final dir = _workspace;
    if (dir != null &&
        await FileSystemEntity.type(dir.path, followLinks: false) ==
            FileSystemEntityType.directory &&
        await dir.resolveSymbolicLinks() == _root &&
        dir.parent.absolute.path == Directory.systemTemp.absolute.path) {
      await dir.delete(recursive: true);
    }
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
