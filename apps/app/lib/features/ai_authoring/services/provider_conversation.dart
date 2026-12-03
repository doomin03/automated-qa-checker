import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../models/ai_request.dart';

/// An explicit provider conversation for one local QA session on this machine.
/// The native ID is only accepted from the CLI and never from a project import.
class ProviderConversation {
  ProviderConversation._(this.directory, this.provider, this.previousId);

  final Directory directory;
  final String provider;
  final String? previousId;

  static final _active = <String>{};
  static final _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  static bool validId(Object? value) =>
      value is String && _uuid.hasMatch(value);

  static Future<T> withSession<T>(
    AiSettings settings,
    Directory root,
    Future<T> Function(ProviderConversation?) operation,
  ) async {
    final id = settings.sessionId;
    if (id == null) return operation(null);
    if (id.trim().isEmpty || id.length > 256) {
      throw const AiFailure('QA 작성 세션 ID를 확인하세요.');
    }
    final digest = sha256.convert(utf8.encode(id));
    final directory = Directory('${root.path}/authoring-$digest');
    await directory.create(recursive: true);
    final key = await directory.resolveSymbolicLinks();
    if (!_active.add(key)) throw const AiFailure('이 세션에서 AI가 작성 중입니다.');
    RandomAccessFile? lock;
    try {
      lock = await File('${directory.path}/conversation.lock')
          .open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.exclusive);
      } on FileSystemException {
        throw const AiFailure('다른 앱 창에서 이 세션을 사용 중입니다.');
      }
      final file = File('${directory.path}/conversation.json');
      String? previousId;
      if (await file.exists()) {
        final value = jsonDecode(await file.readAsString());
        if (value is! Map ||
            value['provider'] != settings.provider ||
            !validId(value['id'])) {
          throw const AiFailure('저장된 에이전트 대화 정보를 확인하세요.');
        }
        previousId = value['id'] as String;
      } else if (!settings.createSession) {
        throw const AiFailure(
          '이 PC에서 기존 에이전트 대화 ID를 찾을 수 없습니다. 세션을 만든 PC에서 이어서 작성하거나 새 QA 세션을 만드세요.',
        );
      }
      return await operation(
        ProviderConversation._(directory, settings.provider, previousId),
      );
    } finally {
      try {
        await lock?.close();
      } finally {
        _active.remove(key);
      }
    }
  }

  Future<void> confirm(Object? id, Directory request) async {
    if (!validId(id) || previousId != null && previousId != id) {
      throw const AiFailure('선택한 에이전트의 대화 ID를 확인하지 못했습니다.');
    }
    if (previousId != null) return;
    final pending = File('${request.path}/new-conversation.json');
    await pending.writeAsString(
      jsonEncode({'provider': provider, 'id': id}),
      flush: true,
    );
    await pending.rename('${directory.path}/conversation.json');
  }
}
