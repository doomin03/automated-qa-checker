import 'dart:convert';
import 'dart:io';

import '../repositories/project_conversation_repository.dart'
    show newTerminalUuid;

/// A file handoff for one reviewed plan. Its lifetime is independent of the PTY.
class VoicePlanDraft {
  VoicePlanDraft._(this.directory, this._root, this._owner, this.plan);
  final Directory directory;
  final String _root, _owner;
  final _ownership = newTerminalUuid();
  File get _marker => File('${directory.path}/.checker-voice-owner');
  final Map<String, dynamic> plan;
  Map<String, dynamic>? _applied;
  String get relativePath =>
      'runtime/${directory.uri.pathSegments.where((s) => s.isNotEmpty).last}/voice-plan.json';

  static String _path(String value) =>
      Platform.isWindows ? value.replaceAll('/', '\\').toLowerCase() : value;

  static Future<String> _normalDirectory(Directory dir) async {
    if (!dir.isAbsolute ||
        await FileSystemEntity.type(dir.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        _path(await dir.resolveSymbolicLinks()) != _path(dir.absolute.path)) {
      throw const FormatException('음성 계획 작업 폴더의 원래 위치를 확인하세요.');
    }
    return await dir.resolveSymbolicLinks();
  }

  static Future<VoicePlanDraft> create(
    Map<String, dynamic> plan, {
    String? projectRoot,
  }) async {
    Directory parent;
    if (projectRoot == null) {
      parent = Directory(await Directory.systemTemp.resolveSymbolicLinks());
    } else {
      final root = await _normalDirectory(Directory(projectRoot));
      parent = Directory('$root/runtime');
      await parent.create();
    }
    final owner = await _normalDirectory(parent);
    final dir = await Directory(owner).createTemp('checker-voice-qa-');
    final draft = VoicePlanDraft._(
      dir,
      await _normalDirectory(dir),
      owner,
      plan,
    );
    await draft._marker.create(exclusive: true);
    await draft._marker.writeAsString(draft._ownership, flush: true);
    try {
      await File('${dir.path}/voice-plan.json').writeAsString(
        const JsonEncoder.withIndent('  ').convert(plan),
        flush: true,
      );
      for (final name in ['AGENTS.md', 'CLAUDE.md']) {
        await File('${dir.path}/$name').writeAsString(guide, flush: true);
      }
      return draft;
    } catch (_) {
      await draft.close();
      rethrow;
    }
  }

  Future<void> _check() async {
    if (_path(await _normalDirectory(directory)) != _path(_root) ||
        _path(await _normalDirectory(directory.parent)) != _path(_owner) ||
        await FileSystemEntity.type(_marker.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await _marker.length() != _ownership.length ||
        await _marker.readAsString() != _ownership) {
      throw const FormatException('음성 계획 작업 폴더의 원래 위치를 확인하세요.');
    }
  }

  Future<Map<String, dynamic>> read() async {
    await _check();
    final file = File('${directory.path}/voice-plan.json');
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        _path(await file.resolveSymbolicLinks()) != _path(file.absolute.path)) {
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
          value['id'] != plan['id'] ||
          value['schemaVersion'] != plan['schemaVersion']) {
        throw const FormatException('현재 음성 계획의 ID와 형식을 유지하세요.');
      }
      return value;
    } finally {
      await handle.close();
    }
  }

  Future<Map<String, dynamic>> preview() async {
    final value = await read();
    if (jsonEncode(value) == jsonEncode(_applied ?? plan)) {
      throw const FormatException('에이전트가 저장한 변경이 아직 없습니다.');
    }
    return value;
  }

  Future<void> apply(
    Map<String, dynamic> reviewed,
    Future<void> Function(Map<String, dynamic>) save,
  ) async {
    if (jsonEncode(reviewed) != jsonEncode(await read())) {
      throw const FormatException('검토 중 작업 사본이 바뀌었습니다. 변경을 다시 확인하세요.');
    }
    await save(reviewed);
    _applied = reviewed;
  }

  Future<void> close() async {
    if (await FileSystemEntity.type(directory.path, followLinks: false) ==
        FileSystemEntityType.notFound) {
      return;
    }
    await _check();
    await directory.delete(recursive: true);
  }

  static const guide = '''# 체커 음성 QA 작업
voice-plan.json은 체커에서 연 프로젝트 음성 QA 계획의 작업 사본입니다.
같은 폴더의 voice-plan.json을 수정하고 변경 내용을 대화에 요약하세요. 사용자가 체커에서 변경 확인과 프로젝트에 적용을 선택하면 저장됩니다.
id, schemaVersion, 등록된 WAV fixture 해시를 보존하세요. steps에는 speech, silence, observe를 사용합니다.
silence의 durationMs는 밀리초입니다. observe의 selector/strategy, field, expected는 기획과 관측된 요소에 맞춰 설정하세요.
사용자가 체커에서 기기 실행을 연결하면 이 폴더의 run-session.json에 해당 세션의 실행 요청 형식과 결과 읽기 방법이 있습니다.
실기기 확인은 이 실행 요청을 통해 체커가 처리합니다. 직접 ADB를 호출하거나 기기 제어 스크립트를 만들지 마세요.
PC 재생 완료와 대상 앱의 녹음·인식·화면 검증 결과를 각각 구분하세요.
계정이나 비밀번호, 개인 화면·녹음 원본을 대화, 출력 또는 계획에 넣지 마세요.
''';
}
