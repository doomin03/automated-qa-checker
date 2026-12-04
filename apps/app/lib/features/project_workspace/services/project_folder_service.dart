import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../models/workspace.dart';
import 'project_authoring_guides.dart';

class ProjectFolderService {
  ProjectFolderService(this.workspace, this.defaultParent);
  final Directory workspace, defaultParent;
  final _locations = <String, String>{};

  static const xmlGuide = qaAuthoringGuide;

  String _hash(String text) => sha256.convert(utf8.encode(text)).toString();
  String _safeId(String id) =>
      RegExp(r'^[a-f0-9]{32}$').hasMatch(id) ? id : _hash(id);
  Directory get _bindings => Directory('${workspace.path}/project-locations');
  File _binding(String id) => File('${_bindings.path}/${_safeId(id)}.json');
  String? location(String id) => _locations[id];

  Future<Directory> _draftFolder(String projectId) async {
    final path = location(projectId);
    if (path == null) throw const FormatException('프로젝트 폴더를 연결하세요.');
    await _directory(Directory(path));
    final folder = Directory('$path/drafts');
    await _directory(folder, create: true);
    return folder;
  }

  Future<void> prepareAgentDrafts(
    String id,
    Map<String, dynamic>? contract,
  ) async {
    final drafts = await _draftFolder(id);
    if (contract == null) return;
    final runtime = Directory('${drafts.parent.path}/runtime');
    await _directory(runtime, create: true);
    final data = jsonEncode(contract);
    final file = File('${runtime.path}/engine-contract-${_hash(data)}.json');
    await _seed(file, data);
    if (_hash(await _read(file, utf8.encode(data).length)) != _hash(data)) {
      throw const FormatException('프로젝트의 엔진 계약 사본이 변경되었습니다.');
    }
  }

  Future<List<String>> agentDraftNames(String id) async {
    final folder = await _draftFolder(id);
    final names = <String>[];
    final pending = [(folder, '')];
    while (pending.isNotEmpty) {
      final (directory, prefix) = pending.removeLast();
      if (!await _plainDirectory(directory)) continue;
      await for (final item in directory.list(followLinks: false)) {
        final part = item.uri.pathSegments.lastWhere((p) => p.isNotEmpty);
        if (!_validDraftPart(part)) continue;
        final name = '$prefix$part';
        if (item is Directory) {
          pending.add((item, '$name/'));
        } else if (item is File && _draftExtension.hasMatch(part)) {
          names.add(name);
        }
      }
    }
    return names..sort();
  }

  Future<String> writeAuthoringContext(
    String id,
    Map<String, dynamic> context,
  ) async {
    final text = jsonEncode(context);
    final size = utf8.encode(text).length;
    if (size > 4 * 1024 * 1024) {
      throw const FormatException('선택한 작성 자료가 4 MiB를 초과합니다.');
    }
    final root = (await _draftFolder(id)).parent;
    final runtime = Directory('${root.path}/runtime');
    await _directory(runtime, create: true);
    final name = 'authoring-context-${_hash(text)}.json';
    final file = File('${runtime.path}/$name');
    await _seed(file, text);
    if (await _read(file, size) != text) {
      throw const FormatException('작성 자료 사본이 변경되었습니다.');
    }
    return 'runtime/$name';
  }

  static final _draftExtension = RegExp(r'\.(xml|json)$', caseSensitive: false);
  static bool _validDraftPart(String part) =>
      part.isNotEmpty &&
      !part.startsWith('.') &&
      !part.contains(RegExp(r'[\\/:\x00]')) &&
      !(Platform.isWindows && (part.endsWith('.') || part.endsWith(' ')));

  Future<String> agentDraftSource(String id, String name) async {
    final parts = name.split('/');
    if (parts.any((part) => !_validDraftPart(part)) ||
        !_draftExtension.hasMatch(parts.last)) {
      throw const FormatException('QA 초안 파일명을 확인하세요.');
    }
    var folder = await _draftFolder(id);
    for (final part in parts.take(parts.length - 1)) {
      folder = Directory('${folder.path}/$part');
      await _directory(folder);
    }
    final file = File('${folder.path}/${parts.last}');
    final source = await _read(file, 1024 * 1024);
    await _directory(folder);
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        !_samePath(await file.resolveSymbolicLinks(), file.absolute.path)) {
      throw const FormatException('일반 QA 초안 파일을 확인하세요.');
    }
    return source;
  }

  String sourcePath(String root, QaDocument qa) {
    final ext = qa.source.trimLeft().startsWith('<') ? 'xml' : 'json';
    return File('$root/qa/${_safeId(qa.id)}/${_hash(qa.source)}/scenario.$ext')
        .absolute
        .uri
        .toFilePath();
  }

  static bool _samePath(String first, String second) {
    String normalize(String path) =>
        Platform.isWindows ? path.replaceAll('/', '\\').toLowerCase() : path;
    return normalize(first) == normalize(second);
  }

  static Future<bool> _plainDirectory(Directory dir) async =>
      await FileSystemEntity.type(dir.path, followLinks: false) ==
          FileSystemEntityType.directory &&
      _samePath(await dir.resolveSymbolicLinks(), dir.absolute.path);

  static Future<void> _directory(Directory dir, {bool create = false}) async {
    if (create &&
        await FileSystemEntity.type(dir.path, followLinks: false) ==
            FileSystemEntityType.notFound) {
      await dir.create();
    }
    if (!await _plainDirectory(dir)) {
      throw FormatException('일반 폴더를 확인하세요. ${dir.path}');
    }
  }

  static Future<String> _read(File file, int limit) async {
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw FormatException('일반 파일을 확인하세요. ${file.path}');
    }
    final handle = await file.open();
    try {
      final bytes = await handle.read(limit + 1);
      if (bytes.length > limit) {
        throw FormatException('파일 크기 제한 초과. ${file.path}');
      }
      return utf8.decode(bytes);
    } finally {
      await handle.close();
    }
  }

  Future<void> loadLocations(Iterable<QaProject> projects) async {
    final locations = <String, String>{};
    if (!await _bindings.exists()) {
      _locations.clear();
      return;
    }
    await _directory(_bindings);
    for (final project in projects) {
      final file = _binding(project.id);
      if (await FileSystemEntity.type(file.path, followLinks: false) ==
          FileSystemEntityType.notFound) {
        continue;
      }
      final data = jsonDecode(await _read(file, 16384));
      if (data is! Map ||
          data['id'] != project.id ||
          data['path'] is! String ||
          !Directory(data['path'] as String).isAbsolute) {
        throw FormatException('프로젝트 경로 연결 파일을 확인하세요. ${file.path}');
      }
      locations[project.id] = data['path'] as String;
      // Removable/offline project folders must not block other projects at
      // startup. Retry and surface errors when this project's guides are used.
      try {
        if (await Directory(locations[project.id]!).exists()) {
          await _ensureAgentKit(
            locations[project.id]!,
            project.id,
            name: project.name,
          );
        }
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      }
    }
    _locations
      ..clear()
      ..addAll(locations);
  }

  Future<void> _seed(File file, String text) async {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.file) return;
    if (type != FileSystemEntityType.notFound) {
      throw FormatException('지침 파일 경로를 확인하세요. ${file.path}');
    }
    final stage = await file.parent.createTemp('.guide-');
    try {
      final ready = File('${stage.path}/guide.md');
      await ready.writeAsString(text, flush: true);
      final current = await FileSystemEntity.type(
        file.path,
        followLinks: false,
      );
      if (current == FileSystemEntityType.file) return;
      if (current != FileSystemEntityType.notFound) {
        throw FormatException('지침 파일 경로를 확인하세요. ${file.path}');
      }
      await ready.rename(file.path);
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Future<void> _ensureAgentKit(
    String root,
    String projectId, {
    String? name,
  }) async {
    final directory = Directory(root);
    final components = directory.uri.pathSegments
        .where((s) => s.isNotEmpty)
        .toList();
    String localName(String name) =>
        Platform.isWindows ? name.toLowerCase() : name;
    if (components.length < 2 ||
        localName(components[components.length - 2]) !=
            localName('AutomatedQA') ||
        !localName(components.last).endsWith('-${_safeId(projectId)}')) {
      throw const FormatException('Checker에서 연결한 프로젝트 폴더를 다시 확인하세요.');
    }
    await _directory(directory);
    final docs = Directory('$root/docs');
    await _directory(docs, create: true);
    final projectName =
        name ??
        components.last.substring(
          0,
          components.last.length - _safeId(projectId).length - 1,
        );
    await _seed(File('${docs.path}/PROJECT.md'), projectGuide(projectName));
    await _seed(File('${docs.path}/QA-XML.md'), xmlGuide);
    await _seed(File('${docs.path}/QA-METHODS.md'), qaMethodsGuide);
    await _directory(Directory('$root/drafts'), create: true);
    for (final (entry, provider) in [
      ('AGENTS.md', '.agents'),
      ('CLAUDE.md', '.claude'),
    ]) {
      var parent = directory;
      for (final part in [provider, 'skills', 'qa-project']) {
        parent = Directory('${parent.path}/$part');
        await _directory(parent, create: true);
      }
      await _seed(File('${parent.path}/SKILL.md'), projectQaSkill);
      await _seed(File('$root/$entry'), projectAgentInstructions(provider));
    }
  }

  Future<void> ensureAgentKit(String id) async {
    final root = location(id);
    if (root != null) await _ensureAgentKit(root, id);
  }

  Future<String?> agentSkill(String id, String provider) async {
    if (!{'codex', 'claude'}.contains(provider)) return null;
    final root = location(id);
    if (root == null) return null;
    await _ensureAgentKit(root, id);
    final directory = provider == 'codex' ? '.agents' : '.claude';
    return _read(File('$root/$directory/skills/qa-project/SKILL.md'), 32768);
  }

  Future<String> connect(QaProject project, String parent) async {
    final selected = Directory(parent.trim());
    if (!selected.isAbsolute) {
      throw const FormatException('프로젝트의 절대 폴더 경로를 입력하세요.');
    }
    final isDefault = selected.absolute.path == defaultParent.absolute.path;
    if (isDefault) await selected.create(recursive: true);
    if (!await selected.exists()) {
      throw const FormatException('앱 프로젝트 폴더를 찾을 수 없습니다.');
    }
    final canonical = await selected.resolveSymbolicLinks();
    final group = Directory('$canonical/AutomatedQA');
    await _directory(group, create: true);
    final label = project.name.replaceAll(
      RegExp(r'[^\p{L}\p{N}-]+', unicode: true),
      '-',
    );
    final short = String.fromCharCodes(label.runes.take(24));
    final root = Directory('${group.path}/$short-${_safeId(project.id)}');
    await _directory(root, create: true);
    await _ensureAgentKit(root.path, project.id, name: project.name);
    for (final qa in project.documents) {
      await saveSource(root.path, qa);
    }
    await _directory(_bindings, create: true);
    final file = _binding(project.id);
    final rootPath = await root.resolveSymbolicLinks();
    final record = jsonEncode({'id': project.id, 'path': rootPath});
    if (await file.exists()) {
      if (await _read(file, 16384) != record) {
        throw const FormatException('이 프로젝트는 이미 다른 폴더에 연결되었습니다.');
      }
    } else {
      final stage = await _bindings.createTemp('.bind-');
      try {
        final saved = File('${stage.path}/location.json');
        await saved.writeAsString(record, flush: true);
        await saved.rename(file.path);
      } finally {
        await stage.delete(recursive: true);
      }
    }
    _locations[project.id] = rootPath;
    return rootPath;
  }

  Future<void> saveSource(String root, QaDocument qa) async {
    await _directory(Directory(root));
    final sources = Directory('$root/qa');
    await _directory(sources, create: true);
    final owner = Directory('${sources.path}/${_safeId(qa.id)}');
    await _directory(owner, create: true);
    final file = File(sourcePath(root, qa));
    if (await FileSystemEntity.type(file.parent.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      await _directory(file.parent);
      if (await _read(file, 1024 * 1024) != qa.source) {
        throw FormatException('외부에서 수정한 버전입니다. 수정본을 별도로 가져오세요. ${file.path}');
      }
      return;
    }
    final stage = await owner.createTemp('.version-');
    try {
      await File('${stage.path}/${file.uri.pathSegments.last}')
          .writeAsString(qa.source, flush: true);
      await stage.rename(file.parent.path);
    } finally {
      if (await stage.exists()) await stage.delete(recursive: true);
    }
  }

  static Future<String?> readProjectGuideAt(String root) async {
    final file = File('$root/docs/PROJECT.md');
    if (await FileSystemEntity.type(file.path, followLinks: false) ==
        FileSystemEntityType.notFound) {
      return null;
    }
    await _directory(Directory(root));
    await _directory(file.parent);
    return _read(file, 256 * 1024);
  }

  Future<Map<String, String>> guides(String id) async {
    final root = location(id);
    if (root == null) return {};
    await _ensureAgentKit(root, id);
    final docs = Directory('$root/docs');
    await _directory(docs);
    return {
      for (final name in ['PROJECT.md', 'QA-XML.md', 'QA-METHODS.md'])
        name: await _read(File('${docs.path}/$name'), 65536),
    };
  }

  String _androidConfig(String serial, {required bool coldStart}) =>
      jsonEncode({
        'endpoint': 'http://127.0.0.1:4723',
        if (coldStart) 'requestTimeoutMs': 120000,
        'capabilities': {
          'platformName': 'Android',
          'appium:automationName': 'UiAutomator2',
          'appium:udid': serial,
          'appium:deviceName': serial,
          'appium:noReset': true,
          if (coldStart) 'appium:uiautomator2ServerInstallTimeout': 120000,
          if (coldStart) 'appium:adbExecTimeout': 120000,
        },
      });

  Future<String> refreshAndroidConfig(String path) async {
    final file = File(path);
    final dir = Directory('${workspace.path}/android-devices');
    if (file.parent.absolute.path != dir.absolute.path ||
        !await file.exists()) {
      return path;
    }
    final data = await _read(file, 16384);
    final value = jsonDecode(data);
    final caps = value is Map ? value['capabilities'] : null;
    final serial = caps is Map ? caps['appium:udid'] : null;
    if (serial is! String ||
        data != _androidConfig(serial, coldStart: false) ||
        file.uri.pathSegments.last != '${_hash(data)}.json') {
      return path;
    }
    return saveAndroidConfig(serial);
  }

  Future<String> saveAndroidConfig(String serial) async {
    final data = _androidConfig(serial, coldStart: true);
    final dir = Directory('${workspace.path}/android-devices');
    await _directory(dir, create: true);
    final file = File('${dir.path}/${_hash(data)}.json');
    await _seed(file, data);
    if (await _read(file, 16384) != data) {
      throw const FormatException('로컬 Appium 설정 내용이 변경되었습니다.');
    }
    return file.absolute.path;
  }

  Future<String> saveAndroidEvidence(
    String projectId,
    List<int> png,
    Map<String, Object> observation, {
    List<int>? diff,
  }) async {
    final root = location(projectId);
    if (root == null) throw const FormatException('프로젝트 폴더를 연결하세요.');
    await _directory(Directory(root));
    final dir = Directory('$root/android-inspections');
    await _directory(dir, create: true);
    final stage = await dir.createTemp('.pending-');
    try {
      await File('${stage.path}/screen.png').writeAsBytes(png, flush: true);
      if (diff != null) {
        await File('${stage.path}/diff.png').writeAsBytes(diff, flush: true);
      }
      await File('${stage.path}/inspection.json').writeAsString(
        jsonEncode({
          ...observation,
          'image': 'screen.png',
          'sha256': sha256.convert(png).toString(),
          if (diff != null) 'diffSha256': sha256.convert(diff).toString(),
        }),
        flush: true,
      );
      final suffix = stage.uri.pathSegments
          .where((s) => s.isNotEmpty)
          .last
          .substring('.pending-'.length);
      final result = await stage.rename(
        '${dir.path}/${DateTime.now().toUtc().microsecondsSinceEpoch}-$suffix',
      );
      return result.absolute.path;
    } finally {
      if (await stage.exists()) await stage.delete(recursive: true);
    }
  }

  Future<List<({String id, String name})>> androidGoldens(
    String projectId,
    String package,
  ) async {
    final root = location(projectId);
    if (root == null) throw const FormatException('프로젝트 폴더를 연결하세요.');
    final dir = Directory('$root/android-inspections');
    if (!await dir.exists()) return [];
    await _directory(dir);
    final rows = <({String id, String name})>[];
    await for (final entry in dir.list(followLinks: false)) {
      final id = entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (entry is! Directory || !_inspectionId.hasMatch(id)) continue;
      await _directory(entry);
      final record = jsonDecode(
        await _read(File('${entry.path}/inspection.json'), 65536),
      );
      if (record['kind'] == 'android-golden' &&
          record['package'] == package &&
          record['name'] is String) {
        rows.add((id: id, name: '${record['name']} · ${record['capturedAt']}'));
      }
    }
    return rows..sort((a, b) => b.id.compareTo(a.id));
  }

  static final _inspectionId = RegExp(r'^[0-9]+-[a-zA-Z0-9_-]+$');
  Future<({List<int> png, Map<String, dynamic> data})> readAndroidGolden(
    String projectId,
    String id,
  ) async {
    final root = location(projectId);
    if (root == null || !_inspectionId.hasMatch(id)) {
      throw const FormatException('기준 화면을 선택하세요.');
    }
    final dir = Directory('$root/android-inspections/$id');
    await _directory(dir);
    final data = jsonDecode(
      await _read(File('${dir.path}/inspection.json'), 65536),
    );
    if (data is! Map<String, dynamic> || data['kind'] != 'android-golden') {
      throw const FormatException('승인된 기준 기록을 찾을 수 없습니다.');
    }
    final image = File('${dir.path}/screen.png');
    if (await FileSystemEntity.type(image.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await image.length() > 32 * 1024 * 1024) {
      throw const FormatException('기준 이미지 파일을 확인하세요.');
    }
    final bytes = await image.readAsBytes();
    if (sha256.convert(bytes).toString() != data['sha256']) {
      throw const FormatException('기준 이미지가 승인 후 변경되었습니다.');
    }
    return (png: bytes, data: data);
  }
}
