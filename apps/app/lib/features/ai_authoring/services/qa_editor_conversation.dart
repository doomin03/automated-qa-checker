import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

class QaEditorTurn {
  const QaEditorTurn(
    this.id,
    this.request,
    this.reply,
    this.status, {
    this.baseHash,
    this.scope,
    this.selected,
  });
  final String id, request, reply, status;
  final String? baseHash, scope, selected;

  QaEditorTurn finish(
    String text,
    String state, {
    String? base,
    String? area,
    String? node,
  }) => QaEditorTurn(
    id,
    request,
    text,
    state,
    baseHash: base ?? baseHash,
    scope: area ?? scope,
    selected: node ?? selected,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'request': request,
    'reply': reply,
    'status': status,
    'baseHash': baseHash,
    'scope': scope,
    'selected': selected,
  };
}

/// Local editor history is isolated from archives, storyboard conversations and other QAs.
class QaEditorConversation {
  QaEditorConversation(
    this.sessions,
    this.projectId,
    this.qaId,
    this.projectName,
    this.qaName,
    this.provider,
    this.model,
  );
  final Directory sessions;
  final String projectId, qaId, projectName, qaName, provider, model;
  String get id => sha256
      .convert(
        utf8.encode(
          jsonEncode(['qa-editor-v1', projectId, qaId, provider, model]),
        ),
      )
      .toString();
  Directory get directory => Directory('${sessions.path}/qa-editor-$id');
  static final _idPattern = RegExp(r'^[0-9]{16,20}-[a-f0-9]{16}$');

  QaEditorTurn start(String request) {
    final random = Random.secure();
    final suffix = List.generate(
      8,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return QaEditorTurn(
      '${DateTime.now().toUtc().microsecondsSinceEpoch}-$suffix',
      request,
      '',
      'pending',
    );
  }

  File _file(String id, String extension) {
    if (!_idPattern.hasMatch(id)) {
      throw const FormatException('QA 대화 항목을 확인하세요.');
    }
    return File('${directory.path}/$id.$extension');
  }

  Future<void> write(QaEditorTurn turn, {String? candidate}) async {
    await directory.create(recursive: true);
    if (candidate != null) {
      await _file(turn.id, 'xml').writeAsString(candidate, flush: true);
    }
    final target = _file(turn.id, 'json');
    // Every edit replaces one turn. Simultaneous messages in separate windows have distinct IDs.
    final scratch = await directory.createTemp('.turn-');
    try {
      final file = File('${scratch.path}/content');
      await file.writeAsString(jsonEncode(turn.toJson()), flush: true);
      await file.rename(target.path);
    } finally {
      await scratch.delete(recursive: true);
    }
  }

  Future<String> candidate(QaEditorTurn turn) =>
      _file(turn.id, 'xml').readAsString();

  Future<List<QaEditorTurn>> read() async {
    if (!await directory.exists()) return [];
    final files = await directory
        .list(followLinks: false)
        .where((entry) => entry is File)
        .cast<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList();
    files.sort((a, b) => a.path.compareTo(b.path));
    final turns = <QaEditorTurn>[];
    for (final file in files.skip(max(0, files.length - 80))) {
      final data = jsonDecode(await file.readAsString());
      if (data is! Map ||
          data['id'] is! String ||
          data['request'] is! String ||
          data['reply'] is! String ||
          data['status'] is! String ||
          !_idPattern.hasMatch(data['id']) ||
          file.uri.pathSegments.last != '${data['id']}.json') {
        throw const FormatException('저장된 QA 대화 항목을 읽을 수 없습니다.');
      }
      turns.add(
        QaEditorTurn(
          data['id'],
          data['request'],
          data['reply'],
          data['status'],
          baseHash: data['baseHash'],
          scope: data['scope'],
          selected: data['selected'],
        ),
      );
    }
    return turns;
  }
}
