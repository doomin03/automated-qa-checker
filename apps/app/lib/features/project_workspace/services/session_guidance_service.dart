import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';

import 'project_folder_service.dart';
import 'project_story_sources.dart';

class SessionGuidanceService {
  static const _extensions = ['md', 'txt', 'docx', 'pptx', 'html'];
  static const _maxBytes = 256 * 1024;

  Future<(String, String)?> readInternal({
    required String? projectPath,
    required String instructions,
  }) async {
    if (instructions.trim().isNotEmpty) {
      return ('프로젝트에 저장한 지침', _content(instructions));
    }
    if (projectPath == null || projectPath.trim().isEmpty) return null;
    final text = await ProjectFolderService.readProjectGuideAt(projectPath);
    if (text == null || text.trim().isEmpty) return null;
    return ('docs/PROJECT.md', _content(text));
  }

  Future<(String, String)?> pickExternal() async {
    final selected = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(label: 'QA 작성 지침서', extensions: _extensions),
      ],
    );
    return selected == null ? null : readExternal(selected.path);
  }

  Future<(String, String)> readExternal(String path) async {
    final name = File(path).uri.pathSegments.last;
    final extension = name.toLowerCase().split('.').last;
    if (!_extensions.contains(extension)) {
      throw const FormatException('MD, TXT, DOCX, PPTX 또는 HTML 지침서를 선택하세요.');
    }
    final sources = await ProjectStorySources.collect(files: {path: 'plan'});
    final documents = sources.documents.values.toList();
    if (extension == 'pptx') {
      int slide(String ref) => int.parse(
        ref.substring(ref.lastIndexOf('#slide') + 6, ref.length - 4),
      );
      documents.sort(
        (a, b) => slide(a.reference).compareTo(slide(b.reference)),
      );
    }
    return (name, _content(documents.map((d) => d.content).join('\n\n')));
  }

  String _content(String text) {
    if (text.trim().isEmpty) {
      throw const FormatException('지침서에 읽을 수 있는 본문이 없습니다.');
    }
    if (utf8.encode(text).length > _maxBytes) {
      throw const FormatException(
        '지침서의 텍스트가 256 KiB를 넘습니다. 적용할 부분을 별도 파일로 선택하세요.',
      );
    }
    return text;
  }
}
