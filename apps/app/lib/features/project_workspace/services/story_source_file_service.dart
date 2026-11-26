import 'dart:convert';

import 'package:file_selector/file_selector.dart';

class StorySourceFileService {
  Future<(String, String)?> pick() async {
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(
          label: '텍스트 자료',
          extensions: ['txt', 'md', 'json', 'html', 'vue', 'xml', 'csv', 'svg'],
        ),
      ],
    );
    if (file == null) return null;
    final bytes = <int>[];
    await for (final chunk in file.openRead()) {
      if (bytes.length + chunk.length > 262144) {
        throw const FormatException('256 KiB 이하의 파일 또는 필요한 부분의 발췌를 사용하세요.');
      }
      bytes.addAll(chunk);
    }
    return (file.path, utf8.decode(bytes));
  }
}
