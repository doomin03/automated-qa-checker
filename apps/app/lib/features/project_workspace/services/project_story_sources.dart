import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:file_selector/file_selector.dart';
import 'package:xml/xml.dart';

import '../models/storyboard.dart';

class ProjectStorySources {
  ProjectStorySources(this.folder, this.documents, this.skipped);
  final String folder;
  final Map<String, StorySource> documents;
  final List<String> skipped;

  static Future<ProjectStorySources?> pick() async {
    final path = await getDirectoryPath();
    return path == null ? null : scan(path);
  }

  static Future<ProjectStorySources> scan(String path) =>
      Isolate.run(() => _scan(Directory(path)));

  static Future<ProjectStorySources> _scan(Directory directory) async {
    final root = await directory.resolveSymbolicLinks();
    final files = <String, StorySource>{};
    final skipped = <String>[];
    var total = 0;
    void add(String ref, String content) {
      if (content.trim().isEmpty) {
        skipped.add('$ref · 텍스트 없음');
        return;
      }
      final size = utf8.encode(content).length;
      if (size > 262144) {
        skipped.add('$ref · 256 KiB 초과');
        return;
      }
      total += size;
      if (files.length >= 1800 || total > 16 * 1024 * 1024) {
        throw StateError('분석할 문서가 많습니다. 기능별 하위 폴더를 선택하세요.');
      }
      if (files.containsKey(ref)) throw StateError('자료 경로 중복: $ref');
      files[ref] = StorySource('document', ref, content);
    }

    Future<void> walk(Directory parent) async {
      final entries = await parent.list(followLinks: false).toList();
      entries.sort((a, b) => a.path.compareTo(b.path));
      for (final entry in entries) {
        final relative = entry.path
            .substring(
              root.endsWith(Platform.pathSeparator)
                  ? root.length
                  : root.length + 1,
            )
            .replaceAll('\\', '/');
        final name = relative.split('/').last.toLowerCase();
        if (name.startsWith('.') || name.startsWith(r'~$') || entry is Link) {
          continue;
        }
        if (entry is Directory) {
          if (!{
            'node_modules',
            'build',
            'dist',
            'vendor',
            '_archive',
          }.contains(name)) {
            await walk(entry);
          }
          continue;
        }
        if (entry is! File || {'agents.md', 'claude.md'}.contains(name)) {
          continue;
        }
        final ext = name.split('.').last;
        if (!{
          'txt',
          'md',
          'html',
          'vue',
          'csv',
          'pptx',
          'docx',
        }.contains(ext)) {
          skipped.add('$relative · 미지원 형식');
          continue;
        }
        final office = ext == 'pptx' || ext == 'docx';
        if (await entry.length() > (office ? 32 * 1024 * 1024 : 262144)) {
          skipped.add('$relative · 파일 크기 초과');
          continue;
        }
        try {
          final bytes = await entry.readAsBytes();
          if (!office) {
            add(relative, utf8.decode(bytes));
            continue;
          }
          final zip = ZipDecoder().decodeBytes(bytes);
          final parts = zip.files.where(
            (f) => ext == 'docx'
                ? f.name == 'word/document.xml'
                : RegExp(r'^ppt/slides/slide\d+\.xml$').hasMatch(f.name),
          );
          if (parts.isEmpty) skipped.add('$relative · 본문 없음');
          for (final part in parts) {
            final ref = '$relative#${part.name.split('/').last}';
            if (part.size > 2 * 1024 * 1024) {
              skipped.add('$ref · 본문 크기 초과');
              continue;
            }
            final xml = XmlDocument.parse(utf8.decode(part.content));
            final paragraphs = xml.descendantElements.where(
              (e) => e.name.local == 'p',
            );
            add(
              ref,
              paragraphs
                  .map(
                    (p) => p.descendantElements
                        .where((e) => e.name.local == 't')
                        .map((e) => e.innerText)
                        .join(),
                  )
                  .where((s) => s.trim().isNotEmpty)
                  .join('\n'),
            );
          }
        } on FormatException {
          skipped.add('$relative · 텍스트를 읽을 수 없음');
        } on XmlException {
          skipped.add('$relative · 읽을 수 없는 문서 구조');
        }
      }
    }

    await walk(Directory(root));
    if (files.isEmpty) {
      throw const FormatException('읽을 수 있는 기획 또는 화면 문서가 없습니다.');
    }
    return ProjectStorySources(root, files, skipped);
  }

  List<Map<String, String>> get inventory => documents.values.map((s) {
    final codes = RegExp(r'\b[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)+\b')
        .allMatches(s.content)
        .take(8)
        .map((m) => m[0]!)
        .toSet();
    return {
      'reference': s.reference,
      'preview': String.fromCharCodes(
        s.content.replaceAll(RegExp(r'\s+'), ' ').runes.take(140),
      ),
      'codes': codes.join(' '),
      'bytes': utf8.encode(s.content).length.toString(),
    };
  }).toList();
}
