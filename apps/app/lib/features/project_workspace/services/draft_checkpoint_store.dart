import 'dart:convert';
import 'dart:io';

import '../models/storyboard.dart';

/// Local, immutable results of validated storyboard requests for one input set.
/// The caller fingerprints the complete input and validates restored results
/// against the source snapshots before using them.
class DraftCheckpointStore {
  DraftCheckpointStore(this.sessionRoot, this.fingerprint) {
    if (fingerprint.length != 64 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(fingerprint)) {
      throw ArgumentError.value(fingerprint, 'fingerprint', 'SHA-256가 필요합니다.');
    }
  }

  final Directory sessionRoot;
  final String fingerprint;
  static const selection = -1;
  static const _version = 1;
  // The CLI permits a 2 MiB final JSON body. Allow its checkpoint envelope too.
  static const _maxBytes = 2 * 1024 * 1024 + 4096;
  static final _writes = <String, Future<void>>{};

  String _slot(int index) {
    if (index < selection) throw RangeError.value(index, 'index');
    return index == selection ? 'selection' : 'batch-$index';
  }

  Future<Directory?> _directory({required bool create}) async {
    if (create) await sessionRoot.create(recursive: true);
    if (!await sessionRoot.exists()) return null;
    var directory = Directory(await sessionRoot.resolveSymbolicLinks());
    for (final name in ['draft-checkpoints-v$_version', fingerprint]) {
      directory = Directory('${directory.path}/$name');
      if (create) await directory.create();
      final type = await FileSystemEntity.type(
        directory.path,
        followLinks: false,
      );
      if (type == FileSystemEntityType.notFound) return null;
      if (type != FileSystemEntityType.directory) {
        throw FileSystemException('체크포인트 저장 경로를 확인하세요.', directory.path);
      }
    }
    return directory;
  }

  Future<Map<String, dynamic>?> read(int index) async {
    final slot = _slot(index);
    final directory = await _directory(create: false);
    if (directory == null) return null;
    return _read(File('${directory.path}/$slot.json'), index);
  }

  Future<Map<String, dynamic>?> _read(File file, int index) async {
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }
    final handle = await file.open();
    try {
      final bytes = await handle.read(_maxBytes + 1);
      if (bytes.length > _maxBytes) return null;
      final value = jsonDecode(utf8.decode(bytes));
      if (value is Map<String, dynamic> &&
          value['version'] == _version &&
          value['fingerprint'] == fingerprint &&
          value['index'] == index &&
          value['result'] is Map<String, dynamic>) {
        final result = value['result'] as Map<String, dynamic>;
        if (value['digest'] == storyDigest(result)) return result;
      }
      return null;
    } on FormatException {
      return null;
    } finally {
      await handle.close();
    }
  }

  Future<void> save(int index, Map<String, dynamic> validated) async {
    final slot = _slot(index);
    final directory = (await _directory(create: true))!;
    final file = File('${directory.path}/$slot.json');
    final key = Platform.isWindows ? file.path.toLowerCase() : file.path;
    final current = _writes[key];
    if (current != null) return current;
    final pending = _publish(file, index, validated);
    _writes[key] = pending;
    try {
      await pending;
    } finally {
      _writes.remove(key);
    }
  }

  Future<void> _publish(
    File file,
    int index,
    Map<String, dynamic> validated,
  ) async {
    final lockFile = File('${file.path}.lock');
    final lockType = await FileSystemEntity.type(
      lockFile.path,
      followLinks: false,
    );
    if (lockType != FileSystemEntityType.notFound &&
        lockType != FileSystemEntityType.file) {
      throw FileSystemException('체크포인트 잠금 파일을 확인하세요.', lockFile.path);
    }
    final lock = await lockFile.open(mode: FileMode.append);
    Directory? stage;
    try {
      await lock.lock(FileLock.blockingExclusive);
      final type = await FileSystemEntity.type(file.path, followLinks: false);
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        throw FileSystemException('체크포인트 파일을 확인하세요.', file.path);
      }
      if (await _read(file, index) != null) return;
      final bytes = utf8.encode(
        jsonEncode({
          'version': _version,
          'fingerprint': fingerprint,
          'index': index,
          'digest': storyDigest(validated),
          'result': validated,
        }),
      );
      if (bytes.length > _maxBytes) {
        throw const FormatException('AI 체크포인트 크기 제한을 초과했습니다.');
      }
      stage = await file.parent.createTemp('.writing-');
      final ready = File('${stage.path}/result.json');
      await ready.writeAsBytes(bytes, flush: true);
      await ready.rename(file.path);
    } finally {
      try {
        if (stage != null) await stage.delete(recursive: true);
      } finally {
        await lock.close();
      }
    }
  }
}
