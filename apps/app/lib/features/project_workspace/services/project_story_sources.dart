import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:file_selector/file_selector.dart';
import 'package:xml/xml.dart';

import '../models/storyboard.dart';
import 'journey_workbook.dart';

const _explicitTcFormats = ['json', 'xml', 'yaml', 'yml', 'feature'];
const _tcExtensions = [
  'md',
  'txt',
  'csv',
  'tsv',
  'xlsx',
  'docx',
  'pptx',
  ..._explicitTcFormats,
];
const _codeExtensions = {
  'dart',
  'vue',
  'tsx',
  'jsx',
  'ts',
  'js',
  'kt',
  'swift',
};
const _ignoredDirectories = {
  'node_modules',
  'build',
  'dist',
  'vendor',
  '_archive',
  'coverage',
  'target',
  'pods',
  'deriveddata',
  'artifacts',
  'generated',
  'secrets',
  'credentials',
  'keychains',
  'private-keys',
  'backups',
};
const _maxTextBytes = 256 * 1024;
const _maxXmlBytes = 2 * 1024 * 1024;
const _maxDocuments = 1800;
const _maxTotalBytes = 16 * 1024 * 1024;
const _maxSkippedDetails = 200;
final _credentialFile = RegExp(
  r'(^|[ _.\-])(secrets?|credentials?|passwords?|private[-_]?keys?|service[-_]?account|tokens?|test[ _-]?accounts?)([ _.\-]|$)'
  r'|계정[ _.\-]*(정보|목록|리스트|모음)|(?:테스트|qa)[ _.\-]*계정|비밀번호|패스워드'
  r'|(?:^|[ _.(-])(?:계정|accounts?)[ ._-]*[0-9]+(?=[ _.()-]|$)'
  r'|(?:계정|\baccounts?\b).*\.(?:csv|tsv|xlsx)$',
);
final _generatedFile = RegExp(
  r'\.(?:min\.js|d\.ts|g\.dart|freezed\.dart|bundle\.js)$',
);
final _accountSheet = RegExp(
  r'^(?:accounts?|credentials?|계정)(?:$|[ _.·/()-]*(?:정보|목록|배정|기기|리스트|모음|list|assignments?))'
  r'|테스트[ _.-]*계정|비밀번호|passwords?',
);
// Filenames exported from macOS can use decomposed modern Hangul syllables.
final _hangulJamo = RegExp(
  r'([\u1100-\u1112])([\u1161-\u1175])([\u11a8-\u11c2])?',
);
String _matchedName(String name) =>
    name.toLowerCase().replaceAllMapped(_hangulJamo, (m) {
      final initial = m[1]!.codeUnitAt(0) - 0x1100;
      final medial = m[2]!.codeUnitAt(0) - 0x1161;
      final finalJamo = m[3];
      final trailing = finalJamo == null ? 0 : finalJamo.codeUnitAt(0) - 0x11a7;
      return String.fromCharCode(
        0xac00 + (initial * 21 + medial) * 28 + trailing,
      );
    });
const _sourceKinds = {'tc', 'plan', 'mockup', 'code'};
const _sourceExtensions = {'html', ..._tcExtensions, ..._codeExtensions};

String _slashPath(String path) => path.replaceAll('\\', '/');
String _basename(String path) => _slashPath(path).split('/').last;
String _key(String path) {
  final normalized = _slashPath(path);
  return Platform.isWindows ? normalized.toLowerCase() : normalized;
}

bool _contains(String parent, String child) {
  final base = _key(parent), path = _key(child);
  return path == base || path.startsWith(base.endsWith('/') ? base : '$base/');
}

// Show the shortest recognizable path that distinguishes same-named attachments.
String _standaloneReference(File file, Iterable<String> paths) {
  final path = _key(file.path);
  final parts = _slashPath(file.path).split('/');
  var suffix = parts.last;
  for (var i = parts.length - 2; i >= 0; i--) {
    if (!paths.any((p) => p != path && p.endsWith('/${_key(suffix)}'))) break;
    suffix = '${parts[i]}/$suffix';
  }
  return 'file:$suffix';
}

String _category(String reference) {
  final name = reference.toLowerCase(),
      ext = name.split('#').first.split('.').last;
  if (RegExp(r'(^|[/_. -])(tc|test[ _-]?cases?)([/_. -]|$)|테스트\s*케이스')
      .hasMatch(name)) {
    return 'tc';
  }
  if (ext == 'pptx' ||
      ext == 'html' ||
      RegExp(
        r'(^|[/_. -])(mockups?|wireframes?|figma|prototype)([/_. -]|$)|목업|화면설계',
      ).hasMatch(name)) {
    return 'mockup';
  }
  if (_codeExtensions.contains(ext)) return 'code';
  return 'plan';
}

class StoryLinkInput {
  const StoryLinkInput(this.url, {this.category = 'plan', this.excerpt = ''});
  final String url, category, excerpt;
  bool get hasExcerpt => excerpt.trim().isNotEmpty;
  Map<String, dynamic> get metadata => {
    'url': url,
    'category': category,
    'hasExcerpt': hasExcerpt,
  };
}

class ProjectStorySources {
  ProjectStorySources(
    this.folder,
    this.documents,
    this.skipped, {
    this.tcReferences = const [],
    this.roots = const [],
    this.explicitCategories = const {},
    this.links = const [],
    this.folderScanLimited = false,
    this.excludedAccountFiles = const [],
    this.structuredCases = const {},
    this.structuredStepExpectations = const {},
    this.structuredJourneyTitles = const {},
    int? skippedCount,
  }) : skippedCount = skippedCount ?? skipped.length;
  final String folder;
  final Map<String, StorySource> documents;
  final List<String> skipped;
  final int skippedCount;

  /// Explicit inputs only. Data from these sources must survive AI selection.
  final List<String> tcReferences;
  final List<String> roots;
  final Map<String, String> explicitCategories;
  final List<StoryLinkInput> links;
  final bool folderScanLimited;
  final List<String> excludedAccountFiles;
  final Map<String, SourceTestCase> structuredCases;
  final Map<String, List<String>> structuredStepExpectations;
  final Map<String, String> structuredJourneyTitles;
  Set<String> get requiredReferences => {
    ...tcReferences,
    ...explicitCategories.keys,
  };

  static Future<String?> chooseRoot() => getDirectoryPath();
  static bool isTcFile(String path, String category) =>
      category == 'tc' ||
      (category == 'auto' && _category(_basename(path)) == 'tc');

  static Future<List<String>> chooseFiles({String? category}) async {
    final files = await openFiles(
      acceptedTypeGroups: [
        XTypeGroup(
          label: '스토리보드 자료',
          extensions: category == 'tc'
              ? _tcExtensions
              : _sourceExtensions.toList(),
        ),
      ],
    );
    return files.map((file) => file.path).toList();
  }

  static Future<String?> chooseTcFile() async {
    final choice = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(label: '테스트 케이스', extensions: _tcExtensions),
      ],
    );
    return choice?.path;
  }

  static Future<ProjectStorySources?> pick() async {
    final path = await chooseRoot();
    return path == null ? null : scan(path);
  }

  static Future<ProjectStorySources> scan(String path) =>
      collect(roots: [path]);

  static Future<ProjectStorySources> collect({
    List<String> roots = const [],
    String? tcFile,
    String? tcText,
    Map<String, String> files = const {},
    List<StoryLinkInput> links = const [],
    bool discoverTcProject = true,
    bool forAi = false,
  }) => Isolate.run(
    () =>
        _ProjectSourceReader(forAi)
            .collect(roots, tcFile, tcText, files, links, discoverTcProject),
  );

  String categoryOf(String ref) =>
      explicitCategories[ref] ??
      (tcReferences.contains(ref) || structuredCases.containsKey(ref)
          ? 'tc'
          : _category(ref));

  Map<String, int> get categoryCounts {
    final counts = {'tc': 0, 'plan': 0, 'mockup': 0, 'code': 0};
    for (final ref in documents.keys) {
      counts.update(categoryOf(ref), (n) => n + 1);
    }
    return counts;
  }

  List<Map<String, String>> get inventory => documents.values.map((s) {
    final codes = RegExp(r'\b[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)+\b')
        .allMatches(s.content)
        .take(8)
        .map((m) => m[0]!)
        .toSet();
    return {
      'reference': s.reference,
      'category': categoryOf(s.reference),
      'preview': String.fromCharCodes(
        s.content.replaceAll(RegExp(r'\s+'), ' ').runes.take(140),
      ),
      'codes': codes.join(' '),
      'bytes': utf8.encode(s.content).length.toString(),
    };
  }).toList();
}

class _ProjectSourceReader {
  _ProjectSourceReader(this.forAi);
  final bool forAi;
  final excludedAccountFiles = <String>{};
  final structuredCases = <String, SourceTestCase>{};
  final structuredStepExpectations = <String, List<String>>{};
  final structuredJourneyTitles = <String, String>{};
  final files = <String, StorySource>{};
  final skipped = <String>[];
  final explicitCategories = <String, String>{};
  final selectedPaths = <String>{};
  final codeDirectories = <(Directory, String)>[];
  int skippedCount = 0;
  int total = 0;
  bool folderScanLimited = false;

  void noteSkipped(String detail) {
    skippedCount++;
    if (skipped.length < _maxSkippedDetails) skipped.add(detail);
  }

  bool _excludeDirectAccount(String path) {
    final name = _basename(path);
    if (!forAi || !_credentialFile.hasMatch(_matchedName(name))) return false;
    excludedAccountFiles.add(name);
    return true;
  }

  Future<ProjectStorySources> collect(
    List<String> paths,
    String? tcPath,
    String? pasted,
    Map<String, String> selected,
    List<StoryLinkInput> linkInputs,
    bool discoverTcProject,
  ) async {
    final rawRoots = <String>[];
    for (final path in paths.where((p) => p.trim().isNotEmpty)) {
      final root = await Directory(path.trim()).resolveSymbolicLinks();
      if (!await Directory(root).exists()) {
        throw const FormatException('자료 폴더를 찾을 수 없습니다.');
      }
      if (!rawRoots.any((r) => _contains(r, root))) {
        rawRoots.removeWhere((r) => _contains(root, r));
        rawRoots.add(root);
      }
    }
    final primaryTc =
        (tcPath?.trim().isNotEmpty ?? false) &&
            !_excludeDirectAccount(tcPath!.trim())
        ? await File(tcPath.trim()).resolveSymbolicLinks()
        : null;
    final selections = <String, (File, String)>{};
    for (final entry in {...selected, ?primaryTc: 'tc'}.entries) {
      if (_excludeDirectAccount(entry.key.trim())) continue;
      final file = File(await File(entry.key.trim()).resolveSymbolicLinks());
      if (_excludeDirectAccount(file.path)) continue;
      final path = _key(file.path);
      if (!await file.exists()) {
        throw FormatException('자료 파일을 찾을 수 없습니다. ${entry.key}');
      }
      final name = _basename(file.path);
      final category = entry.value == 'auto' ? _category(name) : entry.value;
      if (!_sourceKinds.contains(category)) {
        throw FormatException('지원하지 않는 자료 종류 · $category');
      }
      final old = selections[path];
      if (old != null) {
        if (entry.value == 'auto') continue;
        if (old.$2 != 'auto' && old.$2 != category) {
          throw FormatException('같은 파일에 서로 다른 자료 종류가 지정되었습니다. $name');
        }
      }
      selections[path] = (file, entry.value);
      if (category == 'tc') {
        if (primaryTc != null &&
            path == _key(primaryTc) &&
            !_tcExtensions.contains(name.toLowerCase().split('.').last)) {
          throw const FormatException(
            'TC 파일은 MD, TXT, CSV, TSV, XLSX, DOCX, PPTX, JSON, XML, YAML 또는 Gherkin(.feature)을 선택하세요.',
          );
        }
        final inferred = discoverTcProject
            ? await _projectFor(file.parent)
            : null;
        if (inferred != null &&
            !rawRoots.any(
              (r) => _contains(r, inferred.path) || _contains(inferred.path, r),
            )) {
          rawRoots.insert(0, inferred.path);
        }
      }
    }
    final prefixes = <String>{}, rootPrefixes = <String, String>{};
    for (final (i, root) in rawRoots.indexed) {
      var prefix = '';
      if (rawRoots.length > 1) {
        final base = _basename(root);
        prefix = base.isEmpty ? 'root-${i + 1}' : base;
        while (!prefixes.add(_key(prefix))) {
          prefix = '$prefix-${i + 1}';
        }
        prefix = '$prefix/';
      }
      rootPrefixes[root] = prefix;
    }
    if (pasted != null && pasted.trim().isNotEmpty) {
      add('tc:pasted', pasted, category: 'tc');
    }
    for (final (file, category) in selections.values) {
      final path = _key(file.path), name = _basename(file.path);
      selectedPaths.add(path);
      final root = rawRoots.where((r) => _contains(r, file.path)).firstOrNull;
      final String ref;
      if (root != null) {
        final relative = _slashPath(file.path.substring(root.length))
            .replaceFirst(RegExp('^/+'), '');
        ref = '${rootPrefixes[root]}$relative';
      } else if (primaryTc != null && _key(primaryTc) == path) {
        ref = 'tc:file/$name';
      } else {
        ref = _standaloneReference(file, selections.keys);
      }
      await read(
        file,
        ref,
        category == 'auto' ? _category(root == null ? name : ref) : category,
      );
    }
    final links = <String, StoryLinkInput>{};
    for (final link in linkInputs) {
      final validated = StoryReferenceLink.read({
        ...link.metadata,
        'url': link.url.trim(),
      });
      final key = Uri.parse(validated.url).toString();
      final previous = links[key];
      final reference = previous?.url ?? validated.url;
      if (previous != null) {
        if (previous.category != link.category ||
            (previous.hasExcerpt &&
                link.hasExcerpt &&
                previous.excerpt != link.excerpt)) {
          throw FormatException('같은 링크에 서로 다른 종류 또는 본문이 있습니다. $reference');
        }
        if (!link.hasExcerpt) continue;
      }
      links[key] = StoryLinkInput(
        reference,
        category: link.category,
        excerpt: link.excerpt,
      );
    }
    for (final link in links.values.where((l) => l.hasExcerpt)) {
      add(link.url, link.excerpt, category: link.category);
    }
    // Read all explicit evidence before spending the remaining budget on
    // folders. Look for planning/TC/mockup evidence across roots before code.
    for (final entry in rootPrefixes.entries) {
      if (folderScanLimited) break;
      await walk(Directory(entry.key), entry.value);
    }
    for (final (directory, prefix) in codeDirectories) {
      if (folderScanLimited) break;
      await walk(directory, prefix, codeOnly: true);
    }
    if (files.isEmpty && links.isEmpty && excludedAccountFiles.isEmpty) {
      throw const FormatException('읽을 수 있는 TC, 기획, 목업 또는 코드 자료가 없습니다.');
    }
    return ProjectStorySources(
      rawRoots.isEmpty ? '직접 선택한 자료' : rawRoots.join(' · '),
      files,
      skipped,
      tcReferences: [
        for (final e in explicitCategories.entries)
          if (e.value == 'tc') e.key,
      ],
      roots: List.unmodifiable(rawRoots),
      explicitCategories: Map.unmodifiable(explicitCategories),
      links: List.unmodifiable(links.values),
      folderScanLimited: folderScanLimited,
      skippedCount: skippedCount,
      excludedAccountFiles: List.unmodifiable(excludedAccountFiles),
      structuredCases: Map.unmodifiable(structuredCases),
      structuredStepExpectations: Map.unmodifiable(structuredStepExpectations),
      structuredJourneyTitles: Map.unmodifiable(structuredJourneyTitles),
    );
  }

  Future<Directory?> _projectFor(Directory current) async {
    final home =
        Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    while (current.parent.path != current.path) {
      if ((home != null && _key(current.path) == _key(home)) ||
          {
            'desktop',
            'documents',
            'downloads',
            '바탕 화면',
            '다운로드',
            '문서',
          }.contains(_basename(current.path).toLowerCase())) {
        return null;
      }
      for (final marker in [
        '.git',
        'pubspec.yaml',
        'package.json',
        'pnpm-workspace.yaml',
      ]) {
        if (await FileSystemEntity.type(
              '${current.path}/$marker',
              followLinks: false,
            ) !=
            FileSystemEntityType.notFound) {
          return current;
        }
      }
      // Planning-only repositories can also be distributed without their Git metadata.
      final planning =
          await Directory('${current.path}/frd').exists() ||
          await Directory('${current.path}/planning').exists();
      if (planning &&
          (await Directory('${current.path}/mockups').exists() ||
              await Directory('${current.path}/sdd').exists() ||
              await Directory('${current.path}/design').exists())) {
        return current;
      }
      current = current.parent;
    }
    return null;
  }

  void add(String ref, String content, {String? category}) {
    final size = utf8.encode(content).length;
    if (content.trim().isEmpty || size > _maxTextBytes) {
      final reason = content.trim().isEmpty ? '텍스트 없음' : '256 KiB 초과';
      if (category != null) throw FormatException('$ref · $reason');
      noteSkipped('$ref · $reason');
      return;
    }
    if (files.length >= _maxDocuments || total + size > _maxTotalBytes) {
      if (category != null) {
        throw const FormatException(
          '직접 지정한 자료 본문은 최대 1,800개, 합계 16 MiB까지 읽을 수 있습니다. 첨부 범위를 줄여 주세요.',
        );
      }
      folderScanLimited = true;
      return;
    }
    if (files.containsKey(ref)) throw FormatException('자료 경로 중복 · $ref');
    files[ref] = StorySource('document', ref, content);
    total += size;
    if (category != null) explicitCategories[ref] = category;
  }

  Future<void> walk(
    Directory dir,
    String prefix, {
    bool codeOnly = false,
  }) async {
    var hasDeferredCode = false;
    final List<FileSystemEntity> entries;
    try {
      entries = await dir.list(followLinks: false).toList();
    } on FileSystemException {
      noteSkipped(
        '${prefix.isEmpty ? _basename(dir.path) : prefix} · 폴더를 열 수 없음',
      );
      return;
    }
    entries.sort((a, b) => a.path.compareTo(b.path));
    for (final entry in entries) {
      if (folderScanLimited) return;
      final fileName = _basename(entry.path),
          name = fileName.toLowerCase(),
          ref = '$prefix$fileName';
      if (entry is Link || name.startsWith('.') || name.startsWith(r'~$')) {
        continue;
      }
      if (entry is Directory) {
        if (!codeOnly && !_ignoredDirectories.contains(name)) {
          await walk(entry, '$ref/');
        }
      } else if (entry is File) {
        if (selectedPaths.contains(_key(entry.path))) continue;
        if (_credentialFile.hasMatch(_matchedName(name)) ||
            _generatedFile.hasMatch(name) ||
            {
              'agents.md',
              'claude.md',
              'key.properties',
              'google-services.json',
            }.contains(name)) {
          continue;
        }
        final isCode = _category(ref) == 'code';
        if (!codeOnly && isCode && !hasDeferredCode) {
          codeDirectories.add((dir, prefix));
          hasDeferredCode = true;
        }
        if (isCode == codeOnly) {
          try {
            await read(entry, ref, null);
          } on FileSystemException {
            noteSkipped('$ref · 파일을 열 수 없음');
          }
        }
      }
    }
  }

  Future<void> read(File file, String ref, String? category) async {
    final explicit = category != null;
    final ext = _basename(file.path).toLowerCase().split('.').last;
    // A project-wide search would otherwise collect configuration, lockfiles
    // and Android manifests alongside the QA documents.
    if (_explicitTcFormats.contains(ext) && !explicit) return;
    final office = {'pptx', 'docx', 'xlsx'}.contains(ext);
    if (!_sourceExtensions.contains(ext)) {
      if (explicit) throw FormatException('$ref · 미지원 파일 형식');
      noteSkipped('$ref · 미지원 형식');
      return;
    }
    if (await file.length() > (office ? 32 * 1024 * 1024 : _maxTextBytes)) {
      if (explicit) throw FormatException('$ref · 파일 크기 초과');
      noteSkipped('$ref · 파일 크기 초과');
      return;
    }
    final before = files.length;
    try {
      final bytes = await file.readAsBytes();
      if (!office) {
        final content = utf8.decode(bytes);
        if (ext == 'json') jsonDecode(content);
        if (ext == 'xml') {
          if (RegExp(
            r'<!\s*(?:DOCTYPE|ENTITY)\b',
            caseSensitive: false,
          ).hasMatch(content)) {
            throw const FormatException('TC XML은 외부 문서 선언 없이 가져오세요.');
          }
          XmlDocument.parse(content);
        }
        add(ref, content, category: category);
        return;
      }
      final zip = ZipDecoder().decodeBytes(bytes);
      final parts = zip.files.where(
        (f) => switch (ext) {
          'docx' => f.name == 'word/document.xml',
          'xlsx' => RegExp(
            r'^xl/worksheets/sheet[0-9]+\.xml$',
          ).hasMatch(f.name),
          _ => RegExp(r'^ppt/slides/slide[0-9]+\.xml$').hasMatch(f.name),
        },
      );
      final sharedPart = ext == 'xlsx'
          ? zip.findFile('xl/sharedStrings.xml')
          : null;
      final shared = sharedPart == null
          ? <String>[]
          : _xml(sharedPart).descendantElements
                .where((e) => e.localName == 'si')
                .map(_runs)
                .toList();
      final names = ext == 'xlsx'
          ? _worksheetNames(zip)
          : const <String, String>{};
      if (forAi && ext == 'xlsx' && names.isEmpty) {
        throw const FormatException('Excel 통합 문서에서 시트 이름을 확인할 수 없습니다.');
      }
      final accountSheets = {
        if (forAi)
          for (final entry in names.entries)
            if (_accountSheet.hasMatch(_matchedName(entry.value)) ||
                _credentialFile.hasMatch(_matchedName(entry.value)))
              entry.key,
      };
      for (final partName in accountSheets) {
        excludedAccountFiles.add('$ref#${names[partName]}');
      }
      if (names.isNotEmpty) {
        final journeySheets = <String, List<JourneySheetRow>>{};
        for (final entry in names.entries) {
          if (!{
            '여정목록',
            '여정단계',
          }.contains(entry.value.replaceAll(RegExp(r'\s+'), ''))) {
            continue;
          }
          final part = zip.findFile(entry.key);
          if (part == null) throw const FormatException('여정 시트 본문을 찾을 수 없습니다.');
          journeySheets[entry.value] = _sheetRows(_xml(part), shared).toList();
        }
        final Map<String, ImportedJourney>? journeys;
        try {
          journeys = parseJourneyWorkbook(ref, journeySheets);
        } on FormatException catch (e) {
          if (explicit) rethrow;
          noteSkipped('$ref · ${e.message}');
          return;
        }
        if (journeys != null) {
          for (final entry in journeys.entries) {
            final tc = entry.value.testCase;
            add(entry.key, tc.excerpt, category: explicit ? 'tc' : null);
            if (folderScanLimited) break;
            structuredCases[entry.key] = tc;
            structuredJourneyTitles[entry.key] = entry.value.title;
            structuredStepExpectations[entry.key] = List.unmodifiable(
              entry.value.stepExpectations,
            );
          }
          return;
        }
      }
      for (final part in parts) {
        if (folderScanLimited) return;
        if (accountSheets.contains(part.name) ||
            forAi && ext == 'xlsx' && !names.containsKey(part.name)) {
          continue;
        }
        final address = '$ref#${_basename(part.name)}';
        if (part.size > _maxXmlBytes) {
          if (explicit) throw FormatException('$address · 시트 크기 초과');
          noteSkipped('$address · 본문 크기 초과');
          continue;
        }
        final xml = _xml(part);
        final content = ext == 'xlsx'
            ? _sheet(xml, shared)
            : xml.descendantElements
                  .where((e) => e.localName == 'p')
                  .map(_runs)
                  .where((s) => s.trim().isNotEmpty)
                  .join('\n');
        // Blank template sheets are common in an otherwise populated workbook.
        if (content.trim().isEmpty) {
          noteSkipped('$address · 텍스트 없음');
          continue;
        }
        add(address, content, category: category);
      }
      if (before == files.length &&
          !folderScanLimited &&
          accountSheets.isEmpty) {
        if (explicit) throw FormatException('$ref · 본문 없음');
        noteSkipped('$ref · 본문 없음');
      }
    } on FormatException catch (e) {
      if (explicit) throw FormatException('$ref 파일을 읽을 수 없습니다. ${e.message}');
      noteSkipped('$ref · 텍스트를 읽을 수 없음');
    } on XmlException {
      if (explicit) throw FormatException('$ref · 읽을 수 없는 문서 구조');
      noteSkipped('$ref · 읽을 수 없는 문서 구조');
    }
  }

  XmlDocument _xml(ArchiveFile part) {
    if (part.size > _maxXmlBytes) throw const FormatException('문서 본문 크기 초과');
    return XmlDocument.parse(utf8.decode(part.content));
  }

  Map<String, String> _worksheetNames(Archive zip) {
    final workbook = zip.findFile('xl/workbook.xml');
    final relationships = zip.findFile('xl/_rels/workbook.xml.rels');
    if (workbook == null || relationships == null) return {};
    final targets = <String, String>{};
    for (final link in _xml(
      relationships,
    ).descendantElements.where((e) => e.localName == 'Relationship')) {
      final id = link.getAttribute('Id'), target = link.getAttribute('Target');
      if (id == null ||
          target == null ||
          link.getAttribute('TargetMode') == 'External') {
        continue;
      }
      final part = Uri.parse('/xl/workbook.xml').resolve(target);
      if (!part.hasScheme &&
          !part.hasAuthority &&
          part.path.startsWith('/xl/worksheets/')) {
        targets[id] = part.path.substring(1);
      }
    }
    final names = <String, String>{};
    for (final sheet in _xml(
      workbook,
    ).descendantElements.where((e) => e.localName == 'sheet')) {
      final name = sheet.getAttribute('name');
      final id = sheet.attributes
          .where((a) => a.localName == 'id')
          .firstOrNull
          ?.value;
      final path = targets[id];
      if (path != null && name != null) {
        if (names.containsKey(path) || names.containsValue(name)) {
          throw const FormatException('Excel 시트 이름 또는 연결이 중복됩니다.');
        }
        names[path] = name;
      }
    }
    return names;
  }

  String _runs(XmlElement e) => e.descendantElements
      .where((c) => c.localName == 't')
      .map((c) => c.innerText)
      .join();

  Iterable<JourneySheetRow> _sheetRows(
    XmlDocument xml,
    List<String> shared,
  ) sync* {
    var previousRow = 0;
    var length = 0;
    for (final row in xml.descendantElements.where(
      (e) => e.localName == 'row',
    )) {
      final fields = <int, String>{};
      var rowNumber = int.tryParse(row.getAttribute('r') ?? '');
      var previousCol = 0;
      for (final cell in row.childElements.where((e) => e.localName == 'c')) {
        final address = cell.getAttribute('r') ?? '';
        final letters = RegExp(r'^[A-Z]+').stringMatch(address);
        int column = 0;
        for (final ch in (letters ?? '').codeUnits) {
          column = column * 26 + ch - 64;
        }
        if (letters == null) column = previousCol + 1;
        rowNumber ??= int.tryParse(address.substring(letters?.length ?? 0));
        if (column > 16384 || column <= previousCol) {
          throw const FormatException('Excel 셀 주소 오류');
        }
        previousCol = column;
        final type = cell.getAttribute('t');
        final value =
            cell.childElements
                .where((e) => e.localName == 'v')
                .firstOrNull
                ?.innerText ??
            '';
        final String text;
        if (type == 's') {
          final index = int.tryParse(value);
          if (index == null || index < 0 || index >= shared.length) {
            throw const FormatException('Excel 문자열 주소 오류');
          }
          text = shared[index];
        } else if (type == 'inlineStr') {
          text = _runs(cell);
        } else {
          text = value;
        }
        if (text.isEmpty) continue;
        fields[column] = text;
        length += text.length;
      }
      rowNumber ??= previousRow + 1;
      previousRow = rowNumber;
      if (fields.isNotEmpty) {
        length += fields.keys.last;
        if (length > _maxTextBytes + 1) {
          throw const FormatException('시트 텍스트가 256 KiB를 초과합니다.');
        }
        yield (row: rowNumber, cells: fields);
      }
    }
  }

  String _sheet(XmlDocument xml, List<String> shared) {
    final lines = <String>[];
    for (final row in _sheetRows(xml, shared)) {
      final fields = List<String>.filled(row.cells.keys.last, '');
      for (final cell in row.cells.entries) {
        final text = cell.value;
        fields[cell.key - 1] = text.contains(RegExp('[\\t\\n\\r"]'))
            ? '"${text.replaceAll('"', '""')}"'
            : text;
      }
      lines.add(fields.join('\t'));
    }
    return lines.join('\n');
  }
}
