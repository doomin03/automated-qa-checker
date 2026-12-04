import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../core/authoring_profile.dart';

String _string(dynamic value, int max) {
  if (value is! String ||
      value.trim().isEmpty ||
      utf8.encode(value).length > max) {
    throw const FormatException('스토리보드 문자열 길이 또는 내용이 올바르지 않습니다.');
  }
  return value;
}

List<Map<String, dynamic>> _items(dynamic value, int max) {
  if (value is! List ||
      value.isEmpty ||
      value.length > max ||
      value.any((v) => v is! Map<String, dynamic>)) {
    throw const FormatException('스토리보드 목록 형식 또는 개수를 확인하세요.');
  }
  return value.cast<Map<String, dynamic>>();
}

String storyDigest(Object value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();

class StorySource {
  StorySource(String role, String reference, String content)
    : role = _string(role, 16),
      reference = _string(reference, 2048),
      content = _string(content, 262144) {
    if (!['plan', 'mockup', 'figma', 'document'].contains(role)) {
      throw const FormatException('지원하지 않는 자료 역할입니다.');
    }
    if (RegExp(r'^(?:https?://\S+|[A-Za-z]:[\\/][^\r\n]+)$')
        .hasMatch(content.trim())) {
      throw const FormatException('링크나 경로와 함께 자료 본문이나 export 내용을 제공하세요.');
    }
  }
  final String role, reference, content;
  late final String version = sha256.convert(utf8.encode(content)).toString();
  Map<String, dynamic> toJson() => {
    'role': role,
    'reference': reference,
    'content': content,
    'version': version,
  };
  factory StorySource.read(Map<String, dynamic> j) {
    final s = StorySource(j['role'], j['reference'], j['content']);
    if (j['version'] != s.version) {
      throw const FormatException('자료 버전이 일치하지 않습니다.');
    }
    return s;
  }
}

class StoryOption {
  const StoryOption(this.expected, this.role, this.quote, [this.reference]);
  final String expected, role, quote;
  final String? reference;
  Map<String, dynamic> toJson() => {
    'expected': expected,
    'role': role,
    'quote': quote,
    if (reference != null) 'reference': reference,
  };
}

class StoryMapping {
  const StoryMapping(this.feature, this.reference, this.quote, this.uncertain);
  final String feature, reference, quote;
  final bool uncertain;
  Map<String, dynamic> toJson() => {
    'feature': feature,
    'reference': reference,
    'quote': quote,
    'uncertain': uncertain,
  };
  static StoryMapping read(dynamic row, Map<String, StorySource> documents) {
    if (row is! Map || row['uncertain'] is! bool) {
      throw const FormatException('매핑 형식 오류');
    }
    final feature = _string(row['feature'], 192),
        ref = _string(row['reference'], 2048),
        quote = _string(row['quote'], 2048);
    if (!(documents[ref]?.content.contains(quote) ?? false) ||
        !quote.contains(feature)) {
      throw FormatException('자료 $ref 의 원문 인용과 기능명 [$feature]를 확인하세요.');
    }
    return StoryMapping(feature, ref, quote, row['uncertain'] as bool);
  }
}

class QaJourney {
  const QaJourney(
    this.name,
    this.steps, {
    this.sourceCase,
    this.evidence = const [],
  });
  final String name;
  final List<String> steps;
  final SourceTestCase? sourceCase;
  final List<JourneyEvidence> evidence;
  Map<String, dynamic> toJson() => {
    'name': name,
    'steps': steps,
    if (sourceCase != null) 'sourceCase': sourceCase!.toJson(),
    if (evidence.isNotEmpty)
      'evidence': evidence.map((e) => e.toJson()).toList(),
  };
}

/// An imported case remains a verbatim excerpt of an immutable source snapshot.
class SourceTestCase {
  const SourceTestCase(
    this.id,
    this.reference,
    this.excerpt,
    this.precondition,
    this.procedure,
    this.expected,
  );
  final String id, reference, excerpt, expected;
  final String? precondition;
  final List<String> procedure;
  Map<String, dynamic> toJson() => {
    'id': id,
    'reference': reference,
    'excerpt': excerpt,
    'precondition': precondition,
    'procedure': procedure,
    'expected': expected,
  };

  static SourceTestCase read(
    dynamic row,
    Map<String, StorySource> sources,
    List<String> inputs,
    int stepCount,
  ) {
    if (row is! Map ||
        row['procedure'] is! List ||
        row['procedure'].length != stepCount) {
      throw const FormatException('원본 TC 절차와 스토리보드 단계 수가 다릅니다.');
    }
    final id = _string(row['id'], 192),
        ref = _string(row['reference'], 2048),
        excerpt = _string(row['excerpt'], 65536),
        expected = _string(row['expected'], 8192);
    final precondition = row['precondition'] == null
        ? null
        : _string(row['precondition'], 8192);
    // A short ID such as TC-1 must not match the beginning of TC-101.
    final idPattern = RegExp(
      '(?:^|[^A-Za-z0-9_-])${RegExp.escape(id)}(?=\$|[^A-Za-z0-9_-])',
    );
    if (!inputs.contains(ref) ||
        !(sources[ref]?.content.contains(excerpt) ?? false) ||
        !idPattern.hasMatch(excerpt) ||
        !idPattern.hasMatch(sources[ref]!.content) ||
        !excerpt.contains(expected) ||
        (precondition != null && !excerpt.contains(precondition))) {
      throw FormatException('입력한 TC [$id]의 식별자·조건·기대 결과·인용 구간을 원문과 대조하세요.');
    }
    final procedure = <String>[];
    var offset = 0;
    for (final text in row['procedure']) {
      final action = _string(text, 8192);
      final at = excerpt.indexOf(action, offset);
      if (at == -1) throw FormatException('TC [$id]의 절차를 원문 순서대로 연결하세요.');
      offset = at + action.length;
      procedure.add(action);
    }
    return SourceTestCase(
      id,
      ref,
      excerpt,
      precondition,
      List.unmodifiable(procedure),
      expected,
    );
  }
}

class JourneyEvidence {
  const JourneyEvidence(this.reference, this.quote);
  final String reference, quote;
  Map<String, dynamic> toJson() => {'reference': reference, 'quote': quote};
  static JourneyEvidence read(
    Map<String, dynamic> row,
    Map<String, StorySource> sources,
  ) {
    final ref = _string(row['reference'], 2048),
        quote = _string(row['quote'], 2048);
    if (!(sources[ref]?.content.contains(quote) ?? false)) {
      throw FormatException('자료 $ref 에서 여정 근거 인용을 찾을 수 없습니다.');
    }
    return JourneyEvidence(ref, quote);
  }
}

class StoryReferenceLink {
  const StoryReferenceLink(this.url, this.category, this.hasExcerpt);
  final String url, category;
  final bool hasExcerpt;
  Map<String, dynamic> toJson() => {
    'url': url,
    'category': category,
    'hasExcerpt': hasExcerpt,
  };
  factory StoryReferenceLink.read(dynamic row) {
    if (row is! Map ||
        row['hasExcerpt'] is! bool ||
        !{'tc', 'plan', 'mockup', 'code'}.contains(row['category'])) {
      throw const FormatException('저장한 참고 링크 정보를 확인하세요.');
    }
    final url = _string(row['url'], 2048), uri = Uri.tryParse(url);
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        RegExp(r'\s').hasMatch(url)) {
      throw const FormatException('저장한 참고 링크의 주소를 확인하세요.');
    }
    return StoryReferenceLink(
      url,
      row['category'] as String,
      row['hasExcerpt'] as bool,
    );
  }
}

class ProjectFlowPlan {
  const ProjectFlowPlan(
    this.goal,
    this.available,
    this.journeys,
    this.questions, {
    this.tcReferences = const [],
    this.categories = const {},
    this.referenceLinks = const [],
  });
  final String goal;
  final int available;
  final List<QaJourney> journeys;
  final List<String> questions;
  final List<String> tcReferences;
  final Map<String, String> categories;
  final List<StoryReferenceLink> referenceLinks;

  /// Conservative coverage check for free-form tables, Markdown and pasted TC text.
  /// Includes titles/headers that the source owner may choose to ignore.
  Map<int, String> unlinkedTcLines(StorySource source) {
    final content = source.content;
    // A joined workbook snapshot covers a single imported journey. Its row
    // addresses and column headings are provenance for the mapped procedures.
    final linked = journeys.where(
      (j) => j.sourceCase?.reference == source.reference,
    );
    if (source.reference.toLowerCase().contains('.xlsx#journey/') && linked.length == 1) {
      final journey = linked.first;
      final tc = journey.sourceCase!;
      final markers = RegExp(
        r'^여정 단계 · [0-9]+행 · ([0-9]+)단계$',
        multiLine: true,
      ).allMatches(content).toList();
      if (source.reference.endsWith('#journey/${Uri.encodeComponent(tc.id)}') &&
          tc.excerpt == content &&
          RegExp(r'^여정 목록 · [0-9]+행\n').hasMatch(content) &&
          markers.length == tc.procedure.length &&
          journey.steps.length == markers.length &&
          markers.indexed.every(
            (entry) => entry.$2.group(1) == '${entry.$1 + 1}',
          )) {
        return const {};
      }
    }
    final covered = Uint8List(content.length);
    for (final j in journeys) {
      final tc = j.sourceCase;
      if (tc == null || tc.reference != source.reference) continue;
      final start = content.indexOf(tc.excerpt);
      void cover(String field, int at) =>
          covered.fillRange(start + at, start + at + field.length, 1);
      for (final field in [
        tc.id,
        if (tc.precondition != null) tc.precondition!,
        tc.expected,
      ]) {
        cover(field, tc.excerpt.indexOf(field));
      }
      var offset = 0;
      for (final step in tc.procedure) {
        final at = tc.excerpt.indexOf(step, offset);
        cover(step, at);
        offset = at + step.length;
      }
    }
    final missing = <int, String>{};
    var offset = 0, number = 0;
    final words = RegExp(r'[\p{L}\p{N}]', unicode: true);
    for (final line in content.split('\n')) {
      number++;
      final remainder = String.fromCharCodes([
        for (var i = 0; i < line.length; i++)
          if (covered[offset + i] == 0) line.codeUnitAt(i),
      ]);
      if (words.hasMatch(remainder)) missing[number] = line;
      offset += line.length + 1;
    }
    return missing;
  }

  Map<String, dynamic> toJson() => {
    'goal': goal,
    'available': available,
    'journeys': journeys.map((j) => j.toJson()).toList(),
    'questions': questions,
    if (tcReferences.isNotEmpty) 'tcReferences': tcReferences,
    if (categories.isNotEmpty) 'categories': categories,
    if (referenceLinks.isNotEmpty)
      'referenceLinks': referenceLinks.map((link) => link.toJson()).toList(),
  };
  static ProjectFlowPlan read(
    dynamic row,
    Set<String> states,
    Map<String, StorySource> sources,
  ) {
    if (row is! Map ||
        row['available'] is! int ||
        row['available'] < sources.length) {
      throw const FormatException('자료 목록 범위 오류');
    }
    final names = <String>{};
    final tcRefs = row['tcReferences'] ?? [];
    final categories = row['categories'] ?? {};
    if (tcRefs is! List ||
        !tcRefs.every(sources.containsKey) ||
        tcRefs.toSet().length != tcRefs.length ||
        categories is! Map ||
        !categories.keys.every(sources.containsKey) ||
        !categories.values.every({'tc', 'plan', 'mockup', 'code'}.contains)) {
      throw const FormatException('프로젝트 원본 자료 참조 오류');
    }
    final inputRefs = List<String>.unmodifiable(tcRefs.cast<String>());
    final links = row['referenceLinks'] ?? [];
    if (links is! List) throw const FormatException('저장한 참고 링크 목록을 확인하세요.');
    final referenceLinks = List<StoryReferenceLink>.unmodifiable(
      links.map(StoryReferenceLink.read),
    );
    if (referenceLinks.map((l) => l.url).toSet().length !=
        referenceLinks.length) {
      throw const FormatException('참고 링크 주소가 중복됩니다.');
    }
    for (final link in referenceLinks) {
      if (link.hasExcerpt != sources.containsKey(link.url) ||
          (link.hasExcerpt && categories[link.url] != link.category)) {
        throw const FormatException('참고 링크와 저장한 원문 또는 자료 종류가 일치하지 않습니다.');
      }
    }
    final journeys = <QaJourney>[];
    for (final j in _items(row['journeys'], 64)) {
      final name = _string(j['name'], 192), steps = j['steps'];
      if (!names.add(name) ||
          steps is! List ||
          steps.isEmpty ||
          steps.length > 128 ||
          !steps.every(states.contains)) {
        throw const FormatException('QA 흐름에 잘못된 단계가 있습니다.');
      }
      final origins = j['evidence'] ?? [];
      if (origins is! List ||
          origins.length > 48 ||
          origins.any((o) => o is! Map<String, dynamic>)) {
        throw const FormatException('여정 근거 목록 오류');
      }
      final sourceCase = j['sourceCase'] == null
          ? null
          : SourceTestCase.read(
              j['sourceCase'],
              sources,
              inputRefs,
              steps.length,
            );
      journeys.add(
        QaJourney(
          name,
          List.unmodifiable(steps.cast<String>()),
          sourceCase: sourceCase,
          evidence: List.unmodifiable(
            origins.cast<Map<String, dynamic>>().map(
              (o) => JourneyEvidence.read(o, sources),
            ),
          ),
        ),
      );
    }
    final questions = row['questions'];
    if (questions is! List || questions.length > 128) {
      throw const FormatException('확인 항목 형식 오류');
    }
    return ProjectFlowPlan(
      _string(row['goal'], 4096),
      row['available'],
      List.unmodifiable(journeys),
      List.unmodifiable(questions.map((q) => _string(q, 2048))),
      tcReferences: inputRefs,
      categories: Map.unmodifiable(categories.cast<String, String>()),
      referenceLinks: referenceLinks,
    );
  }
}

class StoryState {
  StoryState(
    this.screen,
    this.state,
    this.transition,
    this.options,
    this.choice, [
    this.nextScreen,
    this.mapping,
  ]);
  final String screen, state, transition;
  final List<StoryOption> options;
  final int? choice;
  final String? nextScreen;
  final StoryMapping? mapping;
  String get key => storyDigest([screen, state]);
  StoryState select(int? index) => StoryState(
    screen,
    state,
    transition,
    options,
    index,
    nextScreen,
    mapping,
  );
  Map<String, dynamic> toJson() => {
    'screen': screen,
    'state': state,
    'transition': transition,
    'options': options.map((v) => v.toJson()).toList(),
    'choice': choice,
    if (nextScreen != null) 'nextScreen': nextScreen,
    if (mapping != null) 'mapping': mapping!.toJson(),
  };
}

enum StoryScope { state, screen, project }

enum StoryRecordKind {
  note('기획 결정'),
  review('기대 결과 검토'),
  connection('화면 연결'),
  revision('AI 초안 수정'),
  generated('QA 생성');

  const StoryRecordKind(this.label);
  final String label;
}

/// Labels and source version are snapshots, so an AI rename cannot erase history.
class StoryRecord {
  const StoryRecord._(
    this.kind,
    this.text,
    this.at,
    this.screen,
    this.state,
    this.reference,
    this.version,
    this.quote,
    this.qaId,
  );

  final StoryRecordKind kind;
  final String text;
  final DateTime at;
  final String? screen, state, reference, version, quote, qaId;
  String? get stateKey => screen == null ? null : storyDigest([screen, state]);

  factory StoryRecord.create(
    StoryRecordKind kind,
    String text, {
    StoryState? block,
    StorySource? source,
    String? quote,
    String? qaId,
  }) {
    if (quote != null &&
        source?.content.contains(_string(quote, 2048)) != true) {
      throw const FormatException('기록의 인용을 원본 자료에서 확인할 수 없습니다.');
    }
    return StoryRecord._(
      kind,
      _string(text.trim(), 8192),
      DateTime.now().toUtc(),
      block?.screen,
      block?.state,
      source?.reference,
      source?.version,
      quote,
      qaId == null ? null : _string(qaId, 128),
    );
  }

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'text': text,
    'at': at.toIso8601String(),
    if (screen != null) 'screen': screen,
    if (state != null) 'state': state,
    if (reference != null) 'reference': reference,
    if (version != null) 'version': version,
    if (quote != null) 'quote': quote,
    if (qaId != null) 'qaId': qaId,
  };

  factory StoryRecord.read(Map<String, dynamic> row) {
    String? field(String key, int limit) =>
        row[key] == null ? null : _string(row[key], limit);
    final kind = StoryRecordKind.values
        .where((k) => k.name == row['kind'])
        .firstOrNull;
    final at = DateTime.tryParse(_string(row['at'], 64));
    final screen = field('screen', 192), state = field('state', 192);
    final reference = field('reference', 2048),
        version = field('version', 64),
        quote = field('quote', 2048);
    if (kind == null ||
        at == null ||
        !at.isUtc ||
        (screen == null) != (state == null) ||
        (reference == null) != (version == null) ||
        (quote != null && reference == null) ||
        (version != null && !RegExp(r'^[0-9a-f]{64}$').hasMatch(version))) {
      throw const FormatException('저장된 기획 기록을 읽을 수 없습니다.');
    }
    return StoryRecord._(
      kind,
      _string(row['text'], 8192),
      at,
      screen,
      state,
      reference,
      version,
      quote,
      field('qaId', 128),
    );
  }
}

class Storyboard {
  Storyboard._(
    this.sources,
    this.states,
    this.plan, [
    this.records = const [],
    this.authoring,
  ]);
  final AuthoringProfile? authoring;
  Storyboard withAuthoring(AuthoringProfile profile) =>
      Storyboard._(sources, states, plan, records, profile);
  final List<StoryRecord> records;
  Storyboard withRecords(Iterable<StoryRecord> value) =>
      Storyboard._(sources, states, plan, List.unmodifiable(value), authoring);
  final ProjectFlowPlan? plan;
  StorySource sourceFor(StoryOption option) => sources.firstWhere(
    (s) =>
        s.role == option.role &&
        (option.reference == null || s.reference == option.reference),
  );
  final List<StorySource> sources;
  final List<StoryState> states;
  late final Map<String, StoryState> statesByKey = Map.unmodifiable({
    for (final state in states) state.key: state,
  });
  factory Storyboard.parse(
    List<StorySource> sources,
    dynamic rows, {
    bool saved = false,
    dynamic projectPlan,
  }) {
    final documents = {for (final source in sources) source.reference: source};
    if (projectPlan != null) {
      if (sources.isEmpty ||
          sources.length > 48 ||
          documents.length != sources.length ||
          sources.any((s) => s.role != 'document')) {
        throw const FormatException('프로젝트 자료 목록 오류');
      }
    } else if (sources.length != 2 ||
        sources.first.role != 'plan' ||
        !['mockup', 'figma'].contains(sources.last.role)) {
      throw const FormatException('기획과 시각 자료를 함께 선택하세요.');
    }
    final seen = <String>{};
    final states = <StoryState>[];
    for (final row in _items(rows, 128)) {
      final options = <StoryOption>[];
      for (final o in _items(row['options'], 8)) {
        final role = _string(o['role'], 16), quote = _string(o['quote'], 2048);
        final ref = projectPlan == null ? null : _string(o['reference'], 2048);
        if (!sources.any(
          (s) =>
              s.role == role &&
              (ref == null || s.reference == ref) &&
              s.content.contains(quote),
        )) {
          throw const FormatException('선택한 자료 원문에서 AI가 인용한 근거를 찾지 못했습니다.');
        }
        options.add(
          StoryOption(_string(o['expected'], 2048), role, quote, ref),
        );
      }
      final mapping = projectPlan == null
          ? null
          : StoryMapping.read(row['mapping'], documents);
      final choice = saved ? row['choice'] : null;
      if (choice != null &&
          (choice is! int || choice < 0 || choice >= options.length)) {
        throw const FormatException('저장된 검토 결정을 확인하세요.');
      }
      final state = StoryState(
        _string(row['screen'], 192),
        _string(row['state'], 192),
        _string(row['transition'], 2048),
        List.unmodifiable(options),
        choice,
        row['nextScreen'] == null ? null : _string(row['nextScreen'], 192),
        mapping,
      );
      if (!seen.add(state.key)) throw const FormatException('중복 화면 상태입니다.');
      states.add(state);
    }
    final screens = states.map((state) => state.screen).toSet();
    if (states.any(
      (state) =>
          state.nextScreen != null && !screens.contains(state.nextScreen),
    )) {
      throw const FormatException('이어지는 화면이 스토리보드에 없습니다.');
    }
    return Storyboard._(
      List.unmodifiable(sources),
      List.unmodifiable(states),
      projectPlan == null
          ? null
          : ProjectFlowPlan.read(projectPlan, seen, documents),
    );
  }
  Storyboard connect(String stateKey, String? destination) {
    if (!states.any((s) => s.key == stateKey) ||
        (destination != null && !states.any((s) => s.screen == destination))) {
      throw const FormatException('연결할 화면과 상태를 확인하세요.');
    }
    return Storyboard._(
      sources,
      List.unmodifiable(
        states.map(
          (s) => s.key == stateKey
              ? StoryState(
                  s.screen,
                  s.state,
                  s.transition,
                  s.options,
                  s.choice,
                  destination,
                  s.mapping,
                )
              : s,
        ),
      ),
      plan,
      records,
      authoring,
    );
  }

  Storyboard review(String key, int? choice) {
    final state = states.firstWhere((s) => s.key == key);
    if (choice != null && (choice < 0 || choice >= state.options.length)) {
      throw RangeError.index(choice, state.options);
    }
    return Storyboard._(
      sources,
      List.unmodifiable(states.map((s) => s.key == key ? s.select(choice) : s)),
      plan,
      records,
      authoring,
    );
  }

  List<StoryState> scoped(StoryScope scope, StoryState current) => states
      .where(
        (s) => switch (scope) {
          StoryScope.state => s.key == current.key,
          StoryScope.screen => s.screen == current.screen,
          StoryScope.project => true,
        },
      )
      .toList();
  Map<String, dynamic> toJson() => {
    if (plan != null) 'projectPlan': plan!.toJson(),
    if (authoring != null) 'authoring': authoring!.toJson(),
    if (records.isNotEmpty) 'records': records.map((r) => r.toJson()).toList(),
    'sources': sources.map((v) => v.toJson()).toList(),
    'states': states.map((v) => v.toJson()).toList(),
  };
  factory Storyboard.read(Map<String, dynamic> j) {
    var board = Storyboard.parse(
      _items(j['sources'], 48).map(StorySource.read).toList(),
      j['states'],
      saved: true,
      projectPlan: j['projectPlan'],
    );
    final records = j['records'];
    if (j['authoring'] != null) {
      board = board.withAuthoring(AuthoringProfile.read(j['authoring']));
    }
    if (records == null) return board;
    if (records is! List || records.any((r) => r is! Map<String, dynamic>)) {
      throw const FormatException('저장된 기획 기록 목록을 확인하세요.');
    }
    return board.withRecords(
      records.cast<Map<String, dynamic>>().map(StoryRecord.read),
    );
  }
}
