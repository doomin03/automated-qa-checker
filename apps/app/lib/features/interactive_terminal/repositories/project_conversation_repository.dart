import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

final _uuid = RegExp(r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$');
bool isConversationUuid(String value) => _uuid.hasMatch(value);

String _formatUuid(List<int> bytes) {
  final h = bytes
      .take(16)
      .map((v) => v.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

String newTerminalUuid() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 0x40;
  bytes[8] = (bytes[8] & 63) | 0x80;
  return _formatUuid(bytes);
}

String _rootKey(String root) {
  final path = Directory(root).absolute.uri.normalizePath().toFilePath();
  return Platform.isWindows ? path.toLowerCase() : path;
}

bool sameTerminalProjectRoot(String first, String second) =>
    _rootKey(first) == _rootKey(second);

String primaryTerminalId(String project, String root) {
  final bytes = sha256
      .convert(utf8.encode(jsonEncode([project, _rootKey(root), 'primary'])))
      .bytes
      .toList();
  bytes[6] = (bytes[6] & 15) | 0x80;
  bytes[8] = (bytes[8] & 63) | 0x80;
  return _formatUuid(bytes);
}

/// The profile keeps only the provider's identifier. Requests and responses stay in its PTY.
class ProjectConversationRepository {
  ProjectConversationRepository(this.profile);
  final String profile;
  static final _active = <String>{};

  Future<ProjectConversationLease> open(
    String project,
    String root,
    String tab,
    String provider,
  ) async {
    if (!Directory(root).isAbsolute ||
        !isConversationUuid(tab) ||
        !{'codex', 'claude'}.contains(provider)) {
      throw const FormatException('프로젝트 에이전트 식별 정보를 확인하세요.');
    }
    final binding = sha256
        .convert(
          utf8.encode(jsonEncode([project, _rootKey(root), tab, provider])),
        )
        .toString();
    final folder = Directory('$profile/agent-conversations');
    final type = await FileSystemEntity.type(folder.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      await folder.create(recursive: true);
    }
    if (await FileSystemEntity.type(folder.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FormatException('프로젝트 대화 저장소가 일반 폴더가 아닙니다.');
    }
    final file = File('${folder.path}/$binding.json');
    final lockFile = File('${folder.path}/$binding.lock');
    await _regularOrMissing(lockFile);
    final key = '${_rootKey(profile)}:$binding';
    if (!_active.add(key)) throw StateError('이 프로젝트 대화가 이미 열려 있습니다.');
    RandomAccessFile? lock;
    try {
      lock = await lockFile.open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.exclusive);
      } on FileSystemException {
        throw StateError('이 프로젝트 대화가 다른 체커 창에서 열려 있습니다.');
      }
      final lease = ProjectConversationLease._(file, lock, binding, key);
      await lease._read();
      return lease;
    } catch (_) {
      try {
        await lock?.close();
      } finally {
        _active.remove(key);
      }
      rethrow;
    }
  }

  static Future<FileSystemEntityType> _regularOrMissing(File file) async {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type != FileSystemEntityType.file &&
        type != FileSystemEntityType.notFound) {
      throw const FormatException('프로젝트 대화 저장 파일을 확인하세요.');
    }
    return type;
  }
}

class ProjectConversationLease {
  ProjectConversationLease._(this._file, this._lock, this._binding, this._key);
  final File _file;
  final RandomAccessFile _lock;
  final String _binding;
  final String _key;
  String? id;
  Future<void> _pending = Future<void>.value();
  Future<void>? _release;

  Future<void> _read() async {
    if (await ProjectConversationRepository._regularOrMissing(_file) ==
        FileSystemEntityType.notFound) {
      return;
    }
    final handle = await _file.open();
    try {
      final bytes = await handle.read(2049);
      if (bytes.length > 2048) {
        throw const FormatException('저장된 프로젝트 대화 ID의 크기를 확인하세요.');
      }
      final m = jsonDecode(utf8.decode(bytes));
      if (m is! Map ||
          m['version'] != 1 ||
          m['binding'] != _binding ||
          m['conversation'] is! String ||
          !isConversationUuid(m['conversation'])) {
        throw const FormatException('저장된 프로젝트 대화 ID를 확인하세요.');
      }
      id = (m['conversation'] as String).toLowerCase();
    } finally {
      await handle.close();
    }
  }

  Future<void> remember(String value) {
    if (_release != null || !isConversationUuid(value)) {
      throw StateError('사용할 수 없는 에이전트 대화 ID입니다.');
    }
    final normalized = value.toLowerCase();
    if (id == normalized) return _pending;
    if (id != null) throw StateError('현재 터미널과 저장된 프로젝트 대화 ID가 다릅니다.');
    id = normalized;
    return _pending = _write(normalized);
  }

  Future<void> _write(String value) async {
    final stage = await _file.parent.createTemp('.binding-');
    final prepared = File('${stage.path}/binding.json');
    try {
      await prepared.writeAsString(
        jsonEncode({'version': 1, 'binding': _binding, 'conversation': value}),
        flush: true,
      );
      await ProjectConversationRepository._regularOrMissing(_file);
      await prepared.rename(_file.path);
    } catch (_) {
      id = null;
      rethrow;
    } finally {
      if (await prepared.exists()) await prepared.delete();
      await stage.delete();
    }
  }

  Future<void> close() => _release ??= _close();
  Future<void> _close() async {
    try {
      await _pending;
    } finally {
      try {
        await _lock.close();
      } finally {
        ProjectConversationRepository._active.remove(_key);
      }
    }
  }
}
