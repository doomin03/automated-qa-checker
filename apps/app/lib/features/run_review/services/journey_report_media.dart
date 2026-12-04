import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';

import '../../project_workspace/models/workspace.dart';

class ReportMediaFile {
  const ReportMediaFile(this.path, this.type, this.size, this.hash);
  final String path, type, hash;
  final int size;
  bool get video => type == 'video/mp4' || type == 'video/webm';
}

class JourneyReportMedia {
  JourneyReportMedia._(this.run, this.directory, this.files);
  final LastRun run;
  final String directory;
  final List<ReportMediaFile> files;
  static String _normalized(String path) =>
      Platform.isWindows ? path.replaceAll('/', '\\').toLowerCase() : path;

  static Future<String> directoryPath(String value) async {
    final dir = Directory(value);
    if (!dir.isAbsolute ||
        await FileSystemEntity.type(dir.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        _normalized(await dir.resolveSymbolicLinks()) !=
            _normalized(dir.path)) {
      throw const FormatException('보관 폴더의 원래 위치를 확인하세요.');
    }
    return dir.path;
  }

  static Future<File> _file(String root, String name) async {
    final parts = name.split(RegExp(r'[/\\]'));
    if (name.contains(':') ||
        name.contains('\x00') ||
        parts.any((p) => p.isEmpty || p == '.' || p == '..')) {
      throw const FormatException('보고서의 상대 파일 경로가 올바르지 않습니다.');
    }
    await directoryPath(root);
    final file = File('$root/$name');
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        _normalized(await file.resolveSymbolicLinks()) !=
            _normalized(file.path)) {
      throw const FormatException('증거 파일이 이동했거나 경로가 변경되었습니다.');
    }
    return file;
  }

  static Future<JourneyReportMedia> read(LastRun run) async {
    final root = await directoryPath(run.reportDirectory);
    final file = await _file(root, 'result.json');
    final reader = await file.open();
    late final Uint8List bytes;
    try {
      bytes = await reader.read(4 * 1024 * 1024 + 1);
      if (bytes.length > 4 * 1024 * 1024) {
        throw const FormatException('보고서 크기 제한을 초과했습니다.');
      }
    } finally {
      await reader.close();
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map ||
        data['schemaVersion'] != 'qa.result/v1' ||
        data['runId'] != run.runId ||
        data['outcome'] != run.outcome ||
        data['executed'] is! Map ||
        data['executed']['blueprintSnapshotHash'] != run.snapshotHash ||
        data['artifacts'] is! List) {
      throw const FormatException('이 QA·실행에 해당하는 원래 보고서를 확인하세요.');
    }
    final files = <ReportMediaFile>[];
    for (final a in data['artifacts']) {
      if (a is! Map) throw const FormatException('실행 보고서의 증거 목록을 확인하세요.');
      final type = a['contentType'];
      if (type != 'image/png' && type != 'video/mp4' && type != 'video/webm') {
        continue;
      }
      final path = a['path'], size = a['size'], digest = a['sha256'];
      if (path is! String ||
          size is! int ||
          size < 1 ||
          digest is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
        throw const FormatException('실행 증거 파일 정보가 올바르지 않습니다.');
      }
      final ext = switch (type) {
        'image/png' => '.png',
        'video/mp4' => '.mp4',
        _ => '.webm',
      };
      if (!path.toLowerCase().endsWith(ext)) {
        throw const FormatException('증거 파일 확장자와 형식이 다릅니다.');
      }
      files.add(ReportMediaFile(path, type, size, digest));
    }
    return JourneyReportMedia._(run, root, List.unmodifiable(files));
  }

  Future<String> verifiedPath(ReportMediaFile media) async {
    if (!files.contains(media)) {
      throw const FormatException('이 실행의 증거 파일을 선택하세요.');
    }
    final file = await _file(directory, media.path);
    if (await file.length() != media.size ||
        media.size > (media.video ? 1024 * 1024 * 1024 : 64 * 1024 * 1024) ||
        (await sha256.bind(file.openRead()).first).toString() != media.hash) {
      throw const FormatException('증거 파일이 원래 보고서와 다릅니다.');
    }
    return file.path;
  }

  Future<Uint8List> png(ReportMediaFile media) async {
    if (media.video || !files.contains(media)) {
      throw const FormatException('이 실행의 PNG를 선택하세요.');
    }
    final file = await _file(directory, media.path);
    if (media.size > 64 * 1024 * 1024 || await file.length() != media.size) {
      throw const FormatException('이미지 크기가 원본과 다릅니다.');
    }
    final handle = await file.open();
    try {
      final bytes = await handle.read(media.size + 1);
      if (bytes.length != media.size ||
          sha256.convert(bytes).toString() != media.hash) {
        throw const FormatException('이미지 해시가 원본과 다릅니다.');
      }
      return bytes;
    } finally {
      await handle.close();
    }
  }
}

typedef _OpenNative = IntPtr Function(
  IntPtr,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Int32,
);
typedef _OpenDart = int Function(
  int,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Pointer<Utf16>,
  int,
);

Future<void> openJourneyLocation(String path, {bool video = false}) async {
  if (video) {
    if (!File(path).isAbsolute ||
        !RegExp(r'\.(mp4|webm)$', caseSensitive: false).hasMatch(path) ||
        await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file) {
      throw const FormatException('확인된 영상 파일을 선택하세요.');
    }
  } else {
    await JourneyReportMedia.directoryPath(path);
  }
  if (Platform.isWindows) {
    final open = DynamicLibrary.open('shell32.dll')
        .lookupFunction<_OpenNative, _OpenDart>('ShellExecuteW');
    final nativePath = path.toNativeUtf16();
    try {
      if (open(0, nullptr, nativePath, nullptr, nullptr, 1) <= 32) {
        throw const FormatException('파일을 열 프로그램을 확인하세요.');
      }
    } finally {
      calloc.free(nativePath);
    }
  } else if (Platform.isMacOS || Platform.isLinux) {
    final result = await Process.run(Platform.isMacOS ? 'open' : 'xdg-open', [
      path,
    ]);
    if (result.exitCode != 0) throw const FormatException('파일을 열 프로그램을 확인하세요.');
  } else {
    throw const FormatException('이 환경에서 기본 프로그램을 열 수 없습니다.');
  }
}
