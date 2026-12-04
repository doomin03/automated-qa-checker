import 'dart:convert';

import 'package:xml/xml.dart';

import 'storyboard.dart';
import 'qa_authoring_session.dart';
export 'qa_authoring_session.dart';

enum QaEvidenceStatus { current, previous, unknown }

class QaDocument {
  const QaDocument({
    required this.id,
    required this.name,
    this.source = '',
    this.prompt = '',
    this.updatedAt = '',
    this.storyEvidence,
    this.sessionId,
    this.lastRun,
    this.appiumConfig,
    this.referenceRoot,
  });
  final String id, name, source, prompt, updatedAt;
  final LastRun? lastRun;
  final String? appiumConfig, referenceRoot;

  /// A display hint until the engine validates the document. The engine also
  /// accepts XML blueprints whose direct target element contains JSON.
  static String? sourcePlatform(String source) {
    try {
      final text = source.trim();
      dynamic target;
      if (text.startsWith('{')) {
        final document = jsonDecode(text);
        if (document is Map) target = document['target'];
      } else if (text.startsWith('<')) {
        final root = XmlDocument.parse(text).rootElement;
        if (root.name.local != 'blueprint') return null;
        final element = root.getElement('target');
        if (element != null) target = jsonDecode(element.innerText);
      }
      final platform = target is Map ? target['platform'] : null;
      return const {'web', 'android', 'ios'}.contains(platform)
          ? platform as String
          : null;
    } on FormatException {
      return null;
    } on XmlException {
      return null;
    }
  }

  final String? storyEvidence;
  final String? sessionId;
  Map<String, dynamic>? get _storyboardEvidence {
    final evidence = storyEvidence;
    if (evidence == null) return null;
    try {
      final value = jsonDecode(evidence);
      return value is Map<String, dynamic> ? value : null;
    } on FormatException {
      // Older imported documents can carry unstructured evidence.
      return null;
    }
  }

  String? get storyboardJourneyName {
    final evidence = _storyboardEvidence;
    return evidence != null &&
            evidence['steps'] is List &&
            evidence['journey'] is String
        ? evidence['journey'] as String
        : null;
  }

  String? get storyboardStateKey {
    final value = _storyboardEvidence;
    if (value == null ||
        value['screen'] is! String ||
        value['state'] is! String) {
      return null;
    }
    return storyDigest([value['screen'], value['state']]);
  }

  ({String screen, String state})? get singleStoryboardRow {
    final value = _storyboardEvidence;
    if (value == null) return null;
    final screen = value['screen'], state = value['state'];
    if (screen is! String ||
        screen.trim().isEmpty ||
        state is! String ||
        state.trim().isEmpty) {
      return null;
    }
    // A journey repeats its first row at the top level for navigation.
    if (value.containsKey('steps') || value.containsKey('journey')) {
      final steps = value['steps'];
      if (steps is! List || steps.length != 1) return null;
      final step = steps.single;
      if (step is! Map || step['screen'] != screen || step['state'] != state) {
        return null;
      }
    }
    return (screen: screen, state: state);
  }

  bool hasStoryboardState(String key) {
    if (storyboardStateKey == key) return true;
    if (storyEvidence == null) return false;
    try {
      final data = jsonDecode(storyEvidence!);
      if (data is! Map || data['steps'] is! List) return false;
      return (data['steps'] as List).any(
        (v) =>
            v is Map &&
            v['screen'] is String &&
            v['state'] is String &&
            storyDigest([v['screen'], v['state']]) == key,
      );
    } on FormatException {
      return false;
    }
  }

  /// Compares the saved input for every assertion, including all journey steps.
  QaEvidenceStatus evidenceStatus(Storyboard board) {
    final raw = storyEvidence;
    if (raw == null) return QaEvidenceStatus.unknown;
    final dynamic data;
    try {
      data = jsonDecode(raw);
    } on FormatException {
      return QaEvidenceStatus.unknown;
    }
    if (data is! Map) return QaEvidenceStatus.unknown;
    final journey = data.containsKey('steps');
    final steps = journey ? data['steps'] : [data];
    if (steps is! List || steps.isEmpty) return QaEvidenceStatus.unknown;
    var status = QaEvidenceStatus.current;
    for (final step in steps) {
      if (step is! Map ||
          ['screen', 'state', 'expected', 'reference', 'quote', 'version'].any(
            (key) => step[key] is! String || (step[key] as String).isEmpty,
          )) {
        status = QaEvidenceStatus.unknown;
        continue;
      }
      // Journey documents originally stored the project source reference and
      // hash without the role. Project-plan snapshots always use "document".
      final role =
          step['role'] ?? (journey && board.plan != null ? 'document' : null);
      if (role is! String || role.isEmpty) {
        status = QaEvidenceStatus.unknown;
        continue;
      }
      final row =
          board.statesByKey[storyDigest([step['screen'], step['state']])];
      if (row == null) return QaEvidenceStatus.previous;
      final choice =
          row.choice ??
          (journey && row.mapping?.uncertain == false && row.options.length == 1
              ? 0
              : null);
      if (choice == null) return QaEvidenceStatus.previous;
      final option = row.options[choice], source = board.sourceFor(option);
      if (step['expected'] != option.expected ||
          step['quote'] != option.quote ||
          role != source.role ||
          step['reference'] != source.reference ||
          step['version'] != source.version ||
          (step['transition'] != null &&
              step['transition'] != row.transition)) {
        return QaEvidenceStatus.previous;
      }
      if (step['mapping'] case final Map savedMapping) {
        final current = row.mapping?.toJson();
        if (current == null ||
            current.entries.any(
              (field) => savedMapping[field.key] != field.value,
            )) {
          return QaEvidenceStatus.previous;
        }
      }
    }
    return status;
  }

  QaDocument copyWith({
    String? name,
    String? source,
    String? prompt,
    LastRun? lastRun,
    String? appiumConfig,
    String? referenceRoot,
  }) => QaDocument(
    id: id,
    name: name ?? this.name,
    source: source ?? this.source,
    prompt: prompt ?? this.prompt,
    updatedAt: DateTime.now().toUtc().toIso8601String(),
    lastRun: lastRun ?? this.lastRun,
    appiumConfig: appiumConfig ?? this.appiumConfig,
    referenceRoot: referenceRoot ?? this.referenceRoot,
    storyEvidence: storyEvidence,
    sessionId: sessionId,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'source': source,
    'prompt': prompt,
    'updatedAt': updatedAt,
    if (lastRun != null) 'lastRun': lastRun!.toJson(),
    'appiumConfig': ?appiumConfig,
    'referenceRoot': ?referenceRoot,
    if (storyEvidence != null) 'storyEvidence': storyEvidence,
    'sessionId': ?sessionId,
  };
  factory QaDocument.fromJson(Map<String, dynamic> j) {
    keys(j, {
      'id',
      'name',
      'source',
      'prompt',
      'updatedAt',
      'lastRun',
      'appiumConfig',
      'referenceRoot',
      'storyEvidence',
      'sessionId',
    });
    return QaDocument(
      id: text(j, 'id', 128),
      sessionId: j['sessionId'] == null ? null : text(j, 'sessionId', 32),
      name: text(j, 'name', 512),
      source: text(j, 'source', 1024 * 1024),
      prompt: text(j, 'prompt', 65536),
      updatedAt: text(j, 'updatedAt', 64),
      appiumConfig: j.containsKey('appiumConfig')
          ? text(j, 'appiumConfig', 4096)
          : null,
      referenceRoot: j.containsKey('referenceRoot')
          ? text(j, 'referenceRoot', 4096)
          : null,
      storyEvidence: j['storyEvidence'] == null
          ? null
          : text(j, 'storyEvidence', 2 * 1024 * 1024),
      lastRun: j['lastRun'] == null
          ? null
          : LastRun.fromJson(j['lastRun'] as Map<String, dynamic>),
    );
  }
}

class LastRun {
  const LastRun({
    required this.runId,
    required this.snapshotHash,
    required this.reportDirectory,
    required this.outcome,
  });
  final String runId, snapshotHash, reportDirectory, outcome;
  Map<String, dynamic> toJson() => {
    'runId': runId,
    'snapshotHash': snapshotHash,
    'reportDirectory': reportDirectory,
    'outcome': outcome,
  };
  factory LastRun.fromJson(Map<String, dynamic> j) {
    keys(j, {'runId', 'snapshotHash', 'reportDirectory', 'outcome'});
    return LastRun(
      runId: text(j, 'runId', 256),
      snapshotHash: text(j, 'snapshotHash', 128),
      reportDirectory: text(j, 'reportDirectory', 4096),
      outcome: text(j, 'outcome', 64),
    );
  }
}

class QaProject {
  QaProject({
    required this.id,
    required this.name,
    this.instructions = '',
    this.agentProvider,
    this.storyboard,
    List<QaAuthoringSession> sessions = const [],
    List<QaDocument> documents = const [],
  }) : documents = List.unmodifiable(documents),
       sessions = List.unmodifiable(sessions);
  final String id, name, instructions;
  final String? agentProvider;
  final List<QaDocument> documents;
  final Storyboard? storyboard;
  final List<QaAuthoringSession> sessions;
  QaAuthoringSession? session(String id) =>
      sessions.where((s) => s.id == id).firstOrNull;
  QaProject copyWith({
    String? name,
    String? agentProvider,
    String? instructions,
    List<QaDocument>? documents,
    Storyboard? storyboard,
    List<QaAuthoringSession>? sessions,
  }) => QaProject(
    id: id,
    name: name ?? this.name,
    agentProvider: agentProvider ?? this.agentProvider,
    instructions: instructions ?? this.instructions,
    documents: documents ?? this.documents,
    storyboard: storyboard ?? this.storyboard,
    sessions: sessions ?? this.sessions,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'instructions': instructions,
    if (agentProvider != null) 'agentProvider': agentProvider,
    'documents': documents.map((q) => q.toJson()).toList(),
    if (storyboard != null) 'storyboard': storyboard!.toJson(),
    if (sessions.isNotEmpty)
      'sessions': sessions.map((s) => s.toJson()).toList(),
  };
  factory QaProject.fromJson(Map<String, dynamic> j) {
    keys(j, {
      'id',
      'name',
      'instructions',
      'agentProvider',
      'documents',
      'storyboard',
      'sessions',
    });
    final sessions = objects(j['sessions'] ?? [])
        .map(QaAuthoringSession.read)
        .toList();
    final ids = sessions.map((s) => s.id).toSet();
    if (j['agentProvider'] != null &&
        !{'codex', 'claude'}.contains(j['agentProvider'])) {
      throw const FormatException('프로젝트 에이전트를 확인하세요.');
    }
    final docs = objects(j['documents']).map(QaDocument.fromJson).toList();
    if (ids.length != sessions.length ||
        docs.any((q) => q.sessionId != null && !ids.contains(q.sessionId))) {
      throw const FormatException('QA 세션의 식별자와 연결을 확인하세요.');
    }
    return QaProject(
      id: text(j, 'id', 128),
      name: text(j, 'name', 512),
      instructions: text(j, 'instructions', 65536),
      agentProvider: j['agentProvider'] as String?,
      documents: docs,
      sessions: sessions,
      storyboard: j['storyboard'] == null
          ? null
          : Storyboard.read(j['storyboard']),
    );
  }
}

class Workspace {
  Workspace({
    this.revision = 0,
    List<QaProject> projects = const [],
    Map<String, String> settings = const {},
  }) : projects = List.unmodifiable(projects),
       settings = Map.unmodifiable(settings);
  final int revision;
  final List<QaProject> projects;
  final Map<String, String> settings;
  static const settingKeys = {
    'runtimeMode',
    'runtimeDefaultNode',
    'runtimeDefaultCli',
    'aiProvider',
    'aiExecutable',
    'codexModel',
    'claudeModel',
    'nodePath',
    'cliPath',
    'reportRoot',
    'referenceRoot',
    'appiumConfig',
  };
  Workspace copyWith({
    int? revision,
    List<QaProject>? projects,
    Map<String, String>? settings,
  }) => Workspace(
    revision: revision ?? this.revision,
    projects: projects ?? this.projects,
    settings: settings ?? this.settings,
  );
  Map<String, dynamic> toJson() => {
    'version': 1,
    'revision': revision,
    'projects': projects.map((p) => p.toJson()).toList(),
    'settings': settings,
  };
  factory Workspace.fromJson(Map<String, dynamic> j) {
    keys(j, {'version', 'revision', 'projects', 'settings'});
    if (j['version'] != 1 ||
        j['revision'] is! int ||
        j['revision'] < 0 ||
        j['settings'] is! Map) {
      throw const FormatException('지원하지 않는 작업 공간 형식입니다.');
    }
    final projects = objects(j['projects']).map(QaProject.fromJson).toList();
    final ids = <String>{};
    for (final p in projects) {
      if (p.id.isEmpty || !ids.add(p.id)) {
        throw const FormatException('중복 프로젝트 ID');
      }
      for (final q in p.documents) {
        if (q.id.isEmpty || !ids.add(q.id)) {
          throw const FormatException('중복 QA ID');
        }
      }
    }
    final settings = <String, String>{};
    for (final entry in (j['settings'] as Map).entries) {
      if (!settingKeys.contains(entry.key) ||
          entry.value is! String ||
          utf8.encode(entry.value).length > 4096) {
        throw const FormatException('잘못된 연결 설정');
      }
      settings[entry.key as String] = entry.value as String;
    }
    return Workspace(
      revision: j['revision'],
      projects: projects,
      settings: settings,
    );
  }
}

String text(Map<String, dynamic> j, String key, int limit) {
  final value = j[key];
  if (value is! String || utf8.encode(value).length > limit) {
    throw FormatException('잘못된 필드: $key');
  }
  return value;
}

void keys(Map<String, dynamic> value, Set<String> allowed) {
  if (value.keys.any((key) => !allowed.contains(key))) {
    throw const FormatException('지원하지 않는 작업 공간 필드입니다. 원본은 보존됩니다.');
  }
}

List<Map<String, dynamic>> objects(dynamic value) {
  if (value is! List ||
      value.length > 10000 ||
      value.any((v) => v is! Map<String, dynamic>)) {
    throw const FormatException('잘못된 목록');
  }
  return value.cast<Map<String, dynamic>>();
}
