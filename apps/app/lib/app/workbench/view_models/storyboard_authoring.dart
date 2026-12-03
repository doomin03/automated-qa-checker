import 'dart:convert';
import 'dart:io';

import '../../../features/ai_authoring/models/storyboard_request.dart';

import '../../../features/ai_authoring/services/ai_cli_service.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import '../../../features/project_workspace/models/workspace.dart';
import '../../../features/project_workspace/services/story_source_file_service.dart';
import '../../../features/project_workspace/services/project_story_sources.dart';
import 'desktop_workspace_view_model.dart';

class StoryboardAuthoring {
  StoryboardAuthoring(this.desktop) : projectId = desktop.workspace.project!.id;
  final DesktopWorkspaceViewModel desktop;
  final String projectId;
  final files = StorySourceFileService();
  Directory get _sessions => Directory(
    '${desktop.workspace.repository.directory}/sessions/${storyDigest(projectId)}',
  );
  Storyboard? get board => desktop.workspace.project?.storyboard;
  Future<void> connect(
    StoryState state,
    String? destination,
    bool Function() active,
  ) => _save(
    board!.connect(state.key, destination),
    desktop.workspace.workspace.revision,
    active,
  );

  Future<List<dynamic>> references(QaDocument document) async {
    final prepared = await desktop.ai.engine.validate(
      desktop.work.settings.execution,
      document.source,
    );
    return List.of(prepared.plan['blueprint']['references'] ?? const []);
  }

  Future<void> _save(
    Storyboard value,
    int revision,
    bool Function() active, {
    List<QaDocument> docs = const [],
  }) async {
    if (!await desktop.workspace.saveStoryboard(
      projectId,
      revision,
      value,
      generated: docs,
      isCurrent: active,
    )) {
      throw StateError(desktop.workspace.error ?? '저장할 수 없습니다.');
    }
  }

  Future<void> draft(List<StorySource> sources, bool Function() active) async {
    final revision = desktop.workspace.workspace.revision;
    final stamp = desktop.stamp;
    if (board != null) throw StateError('이미 저장된 스토리보드가 있습니다.');
    final service = desktop.ai.repository.service;
    if (service is! StructuredAiCliService) {
      throw StateError('구조화 출력을 제공하는 AI 연결이 필요합니다.');
    }
    final response = await (service as StructuredAiCliService).generateObject(
      desktop.ai.settings,
      _sessions,
      storyDraftPrompt(sources),
      storyDraftSchema,
    );
    await _save(
      Storyboard.parse(sources, response['states']),
      revision,
      () => active() && stamp == desktop.stamp,
    );
  }

  Future<ProjectStorySources?> pickProjectSources() =>
      ProjectStorySources.pick();
  Future<String?> chooseTcFile() => ProjectStorySources.chooseTcFile();
  Future<String?> chooseSourceRoot() => ProjectStorySources.chooseRoot();
  Future<ProjectStorySources> collectTcSources({
    List<String> roots = const [],
    String? tcFile,
    String? tcText,
  }) =>
      ProjectStorySources.collect(roots: roots, tcFile: tcFile, tcText: tcText);
  String get provider => desktop.ai.settings.provider;
  Future<void> selectProvider(String provider) =>
      desktop.selectAuthoringProvider(provider);
  bool _draftAwaitingCli = false;
  Future<T> _draftCliCall<T>(Future<T> Function() call) async {
    _draftAwaitingCli = true;
    try {
      return await call();
    } finally {
      _draftAwaitingCli = false;
    }
  }

  Future<void> cancelDraft() async {
    if (_draftAwaitingCli) await desktop.ai.repository.cancel();
  }

  Future<void> draftProject(
    ProjectStorySources folder,
    String request,
    bool Function() active,
    void Function(String) progress,
  ) async {
    final goal = request.trim(),
        revision = desktop.workspace.workspace.revision,
        stamp = desktop.stamp;
    if (goal.isEmpty || utf8.encode(goal).length > 4096) {
      throw const FormatException('QA 목표를 4 KiB 이내로 입력하세요.');
    }
    bool current() =>
        active() &&
        board == null &&
        desktop.workspace.projectId == projectId &&
        desktop.stamp == stamp &&
        desktop.workspace.workspace.revision == revision;
    void check() {
      if (!current()) throw StateError('작성 대상이 변경되었습니다.');
    }

    check();
    final ai = desktop.ai.repository.service;
    if (ai is! StructuredAiCliService) {
      throw StateError('구조화 출력을 제공하는 AI 연결이 필요합니다.');
    }
    final service = ai as StructuredAiCliService,
        settings = desktop.ai.settings;
    final tcRefs = folder.tcReferences;
    if (tcRefs.length > 48) {
      throw const FormatException('원본 TC 자료가 48개를 초과합니다. TC 파일을 나누어 선택하세요.');
    }
    final refs = tcRefs.toSet();
    final inventory = folder.inventory;
    if (refs.length < folder.documents.length && refs.length < 48) {
      progress('목표와 관련된 기획·목업·구현 자료를 고르는 중…');
      final selection = await _draftCliCall(
        () => service.generateObject(
          settings,
          _sessions,
          projectSelectionPrompt(
            goal,
            inventory,
            originalCases: [for (final ref in tcRefs) folder.documents[ref]!],
          ),
          projectSelectionSchema,
        ),
      );
      check();
      final extras = selection['references'];
      if (extras is! List ||
          extras.length > 48 ||
          extras.toSet().length != extras.length ||
          !extras.every(folder.documents.containsKey)) {
        throw const FormatException('AI가 선택한 자료 참조를 확인하세요.');
      }
      refs.addAll(extras.cast<String>());
    }
    if (refs.isEmpty || refs.length > 48) {
      throw const FormatException('원본 TC와 관련 자료를 합쳐 1~48개까지 사용할 수 있습니다.');
    }
    final categories = {
      for (final item in inventory)
        if (refs.contains(item['reference']) && item['category'] != null)
          item['reference']!: item['category']!,
    };
    final inputCases = tcRefs.isNotEmpty
        ? tcRefs
        : refs.where((r) => categories[r] == 'tc').toList();
    final sources = [for (final ref in refs) folder.documents[ref]!];
    progress('선택한 자료 ${sources.length}개에서 매핑과 QA 흐름을 작성하는 중…');
    final prompt = projectPlanPrompt(
      goal,
      sources,
      tcReferences: inputCases,
      categories: categories,
    );
    final value = await _draftCliCall(
      () => _validatedPlan(
        service,
        prompt,
        check,
        progress,
        (raw) => _parseProject(
          sources,
          raw,
          goal,
          folder.documents.length,
          inputCases,
          categories,
        ),
      ),
    );
    await _save(value, revision, current);
  }

  bool get hasLinkedQa =>
      desktop.workspace.project?.documents.any(
        (d) => d.storyboardStateKey != null,
      ) ??
      false;

  Future<void> reviseProject(
    String instructions,
    bool Function() active,
    void Function(String) progress,
  ) async {
    final original = board, plan = original?.plan, edit = instructions.trim();
    if (plan == null || original == null) {
      throw StateError('수정할 프로젝트 초안이 없습니다.');
    }
    if (hasLinkedQa) throw StateError('연결된 QA가 있어 초안을 교체할 수 없습니다.');
    if (edit.isEmpty || utf8.encode(edit).length > 4096) {
      throw const FormatException('수정 요청을 4 KiB 이내로 입력하세요.');
    }
    final revision = desktop.workspace.workspace.revision,
        stamp = desktop.stamp;
    bool current() =>
        active() &&
        desktop.workspace.projectId == projectId &&
        desktop.stamp == stamp &&
        desktop.workspace.workspace.revision == revision;
    void check() {
      if (!current()) throw StateError('수정 대상이 변경되었습니다.');
    }

    check();
    final ai = desktop.ai.repository.service;
    if (ai is! StructuredAiCliService) {
      throw StateError('구조화 출력을 제공하는 AI 연결이 필요합니다.');
    }
    final byKey = {for (final s in original.states) s.key: s};
    final prompt = jsonEncode({
      ...jsonDecode(
        projectPlanPrompt(
          plan.goal,
          original.sources,
          tcReferences: plan.tcReferences,
          categories: plan.categories,
        ),
      ) as Map<String, dynamic>,
      'revisionRequest': edit,
      'previousDraft': {
        'states': original.states.map((s) => s.toJson()).toList(),
        'journeys': [
          for (final j in plan.journeys)
            {
              ...j.toJson(),
              'steps': [
                for (final k in j.steps)
                  {'screen': byKey[k]!.screen, 'state': byKey[k]!.state},
              ],
            },
        ],
        'questions': plan.questions,
      },
      'revisionRules': 'Apply the user revision to the supplied draft. Keep unrelated states, reviewed outcomes and topology. Preserve every existing sourceCase EXACTLY. Place alternate or additional procedures in proposed journeys. Return the complete updated storyboard. Use the provided snapshots only.',
    });
    progress('저장한 자료와 수정 요청으로 초안을 다시 작성하는 중…');
    final value = await _validatedPlan(
      ai as StructuredAiCliService,
      prompt,
      check,
      progress,
      (raw) {
        var next = _parseProject(
          original.sources,
          raw,
          plan.goal,
          plan.available,
          plan.tcReferences,
          plan.categories,
        );
        final revisedCases = next.plan!.journeys
            .map((j) => j.sourceCase)
            .whereType<SourceTestCase>()
            .map((tc) => storyDigest(tc.toJson()))
            .toSet();
        for (final tc
            in plan.journeys
                .map((j) => j.sourceCase)
                .whereType<SourceTestCase>()) {
          if (!revisedCases.contains(storyDigest(tc.toJson()))) {
            throw FormatException('기존 TC [${tc.id}] 원문 연결을 유지하세요.');
          }
        }
        for (final s in next.states) {
          final prior = byKey[s.key];
          if (prior?.choice != null &&
              storyDigest(prior!.select(null).toJson()) ==
                  storyDigest(s.toJson())) {
            next = next.review(s.key, prior.choice);
          }
        }
        return next;
      },
    );
    await _save(value, revision, current);
  }

  Future<Storyboard> _validatedPlan(
    StructuredAiCliService service,
    String prompt,
    void Function() check,
    void Function(String) progress,
    Storyboard Function(Map<String, dynamic>) parse,
  ) async {
    final settings = desktop.ai.settings;
    final raw = await service.generateObject(
      settings,
      _sessions,
      prompt,
      projectPlanSchema,
    );
    check();
    try {
      return parse(raw);
    } on FormatException catch (error) {
      progress('원문과 맞지 않는 매핑이나 단계를 AI가 다시 확인하는 중…');
      final correction = jsonEncode({
        ...jsonDecode(prompt) as Map<String, dynamic>,
        'validationError': error.message,
        'revisionInstruction': 'Return a corrected complete plan. Copy source references, feature names, and quotes character for character including punctuation. For a feature with an explicit ID use only that ID in feature. Every named step must be in states.',
      });
      final corrected = await service.generateObject(
        settings,
        _sessions,
        correction,
        projectPlanSchema,
      );
      check();
      return parse(corrected);
    }
  }

  Storyboard _parseProject(
    List<StorySource> sources,
    Map<String, dynamic> raw,
    String goal,
    int available,
    List<String> tcReferences,
    Map<String, String> categories,
  ) {
    final rows = raw['states'], journeys = raw['journeys'];
    if (rows is! List ||
        journeys is! List ||
        rows.any(
          (r) =>
              r is! Map<String, dynamic> ||
              r['options'] is! List ||
              (r['options'] as List).any((o) => o is! Map<String, dynamic>),
        ) ||
        journeys.any(
          (j) =>
              j is! Map ||
              j['steps'] is! List ||
              (j['steps'] as List).any(
                (s) =>
                    s is! Map ||
                    s['screen'] is! String ||
                    s['state'] is! String,
              ),
        )) {
      throw const FormatException('AI 스토리보드 형식 오류');
    }
    final mapped = [
      for (final row in rows)
        {
          ...row as Map<String, dynamic>,
          'options': [
            for (final option in row['options'] as List)
              {...option as Map<String, dynamic>, 'role': 'document'},
          ],
        },
    ];
    final plan = {
      'goal': goal,
      'available': available,
      'tcReferences': tcReferences,
      'categories': categories,
      'questions': raw['questions'],
      'journeys': [
        for (final j in journeys)
          {
            'name': j['name'],
            'sourceCase': j['sourceCase'],
            'evidence': j['evidence'],
            'steps': [
              for (final step in j['steps'])
                storyDigest([step['screen'], step['state']]),
            ],
          },
      ],
    };
    return Storyboard.parse(sources, mapped, projectPlan: plan);
  }

  Future<String> generateJourney(
    QaJourney journey,
    String platform,
    String target,
    bool Function() active,
  ) async {
    final ws = desktop.workspace,
        value = board!,
        revision = ws.workspace.revision,
        stamp = desktop.stamp;
    final address = target.trim(), contract = desktop.contract;
    if (contract == null ||
        address.isEmpty ||
        !['web', 'android', 'ios'].contains(platform)) {
      throw StateError('Engine 계약과 실행 대상을 확인하세요.');
    }
    bool current() =>
        active() &&
        desktop.stamp == stamp &&
        ws.projectId == projectId &&
        ws.workspace.revision == revision;
    final steps = <Map<String, dynamic>>[];
    final refs = journey.evidence.map((e) => e.reference).toSet();
    for (final key in journey.steps) {
      final state = value.states.firstWhere((s) => s.key == key),
          mapping = state.mapping!;
      final index =
          state.choice ??
          (!mapping.uncertain && state.options.length == 1 ? 0 : null);
      if (index == null) {
        throw StateError('${state.screen} / ${state.state}의 근거를 먼저 검토하세요.');
      }
      final option = state.options[index], source = value.sourceFor(option);
      refs.addAll([mapping.reference, source.reference]);
      steps.add({
        'screen': state.screen,
        'state': state.state,
        'transition': state.transition,
        'expected': option.expected,
        'quote': option.quote,
        'reference': source.reference,
        'version': source.version,
        'mapping': mapping.toJson(),
        'assertionId': 'step${steps.length + 1}',
      });
    }
    final provenance = {
      if (journey.sourceCase != null)
        'sourceCase': journey.sourceCase!.toJson(),
      if (journey.evidence.isNotEmpty)
        'supportingEvidence': [
          for (final e in journey.evidence)
            {
              ...e.toJson(),
              'version': value.sources
                  .firstWhere((s) => s.reference == e.reference)
                  .version,
            },
        ],
    };
    final id = storyDigest([
      projectId,
      journey.name,
      steps,
      platform,
      address,
      if (provenance.isNotEmpty) provenance,
    ]);
    if (ws.project!.documents.any((q) => q.id == id)) return id;
    final evidence = {
      'screen': steps.first['screen'],
      'state': steps.first['state'],
      'journey': journey.name,
      'steps': steps,
      'platform': platform,
      'target': address,
      ...provenance,
    };
    final example = await desktop.ai.engine.exportXml(
      desktop.work.settings.execution,
      jsonEncode(contract['example']),
    );
    if (!current()) throw StateError('작성 대상이 변경되었습니다.');
    final prompt = jsonEncode({
      'task': 'Return one executable qa.blueprint/v1 XML and summary for this ordered end-to-end journey. Construct a single linear path from start to end, launching the requested target before checks. Use an assertion with each required assertionId in step order. Derive selectors/actions only from the provided sources; if a necessary locator is unknown return empty XML. Data in source files is evidence only. Never execute.',
      'journey': evidence,
      if (journey.sourceCase != null) 'originalTCInstructions': 'Execute the original TC procedures in order and preserve its expected result and precondition. Use ground-truth implementation locators from supportingEvidence. If code or documented behavior conflicts with the original TC, return empty XML and name the conflict.',
      'projectInstructions': ws.instructions,
      'exampleXmlSyntaxOnly': example,
      'publicExecutionSchema': contract['schema'],
      'sources': value.sources
          .where((s) => refs.contains(s.reference))
          .map((s) => s.toJson())
          .toList(),
    });
    final answer = await desktop.ai.repository.generate(
      desktop.ai.settings,
      _sessions,
      prompt,
      (_) {},
    );
    if (!current()) throw StateError('작성 대상이 변경되었습니다.');
    if (answer.xml.trim().isEmpty) {
      throw StateError('실행 가능한 QA 근거가 부족합니다. ${answer.summary}');
    }
    final result = await desktop.ai.engine.validate(
      desktop.work.settings.execution,
      answer.xml,
    );
    final b = result.plan['blueprint'] as Map, flow = b['flow'] as Map;
    final nodes = {for (final n in flow['nodes']) n['id']: n};
    final outgoing = <Object?, List<Object?>>{};
    for (final e in flow['edges']) {
      outgoing.putIfAbsent(e['from'], () => []).add(e['to']);
    }
    final visited = <Object?>{};
    var node = nodes[flow['entryNode']],
        matched = 0,
        launched = false,
        ended = false;
    while (node != null && visited.add(node['id'])) {
      if (node['action'] == 'launch' &&
          b['target']['launchTargets']?[node['params']?['target']] == address) {
        launched = true;
      }
      if (matched < steps.length &&
          node['id'] == steps[matched]['assertionId'] &&
          node['type'] == 'assertion' &&
          launched) {
        matched++;
      }
      final edges = outgoing[node['id']] ?? [];
      if (edges.isEmpty) {
        ended = node['type'] == 'end';
        break;
      }
      if (edges.length != 1) break;
      node = nodes[edges.single];
    }
    if (b['target']['platform'] != platform ||
        !ended ||
        matched != steps.length ||
        visited.length != nodes.length) {
      throw StateError('생성된 QA의 실행 대상 또는 검증 단계 순서가 요청과 다릅니다.');
    }
    if (!current()) throw StateError('작성 대상이 변경되었습니다.');
    final doc = QaDocument(
      id: id,
      name: '${journey.name} · $platform',
      source: answer.xml,
      storyEvidence: jsonEncode(evidence),
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
    await _save(value, revision, current, docs: [doc]);
    return id;
  }

  Future<void> review(StoryState state, int? choice, bool Function() active) =>
      _save(
        board!.review(state.key, choice),
        desktop.workspace.workspace.revision,
        active,
      );

  String documentId(
    StoryState state,
    String platform,
    String kind,
    String target,
  ) => storyDigest([
    projectId,
    state.key,
    platform,
    kind,
    target.trim(),
    state.options[state.choice!].toJson(),
  ]);
  String? exclusion(
    StoryState state,
    String platform,
    String kind,
    String target,
  ) {
    if (state.choice == null) return '검토 대기';
    if (target.trim().isEmpty) return '실행 대상 입력 필요';
    if (kind == 'design' &&
        platform != 'web' &&
        desktop.contract?['schema']?['definitions']?['nativeCaptureProfile'] ==
            null) {
      return '현재 Engine은 네이티브 디자인 비교를 지원하지 않습니다';
    }
    if (desktop.workspace.project!.documents.any(
      (d) => d.id == documentId(state, platform, kind, target),
    )) {
      return '이미 생성됨';
    }
    return null;
  }

  Future<int> generate(
    StoryScope scope,
    StoryState current,
    String platform,
    String kind,
    String target,
    bool Function() active,
  ) async {
    final ws = desktop.workspace,
        board = this.board!,
        revision = ws.workspace.revision;
    final stamp = desktop.stamp;
    bool valid() =>
        active() && stamp == desktop.stamp && ws.workspace.revision == revision;
    final contract = desktop.contract;
    if (contract == null || target.trim().isEmpty) {
      throw StateError('Engine 계약과 실행 대상 주소 또는 앱 식별자가 필요합니다.');
    }
    final pending = board
        .scoped(scope, current)
        .where((state) => exclusion(state, platform, kind, target) == null)
        .toList();
    if (pending.isEmpty) return 0;
    final docs = <QaDocument>[];
    final exampleXml = await desktop.ai.engine.exportXml(
      desktop.work.settings.execution,
      jsonEncode(contract['example']),
    );
    for (final state in pending) {
      if (!valid()) throw StateError('작성 대상이 변경되었습니다.');
      final option = state.options[state.choice!];
      final source = board.sourceFor(option);
      final evidence = jsonEncode({
        'screen': state.screen,
        'state': state.state,
        'transition': state.transition,
        'expected': option.expected,
        'role': source.role,
        'reference': source.reference,
        'version': source.version,
        'quote': option.quote,
        if (state.mapping != null) 'mapping': state.mapping!.toJson(),
        'platform': platform,
        'kind': kind,
        'target': target,
      });
      final answer = await desktop.ai.repository.generate(
        desktop.ai.settings,
        _sessions,
        storyQaPrompt(
          board.plan == null
              ? board.sources
              : board.sources
                    .where(
                      (s) =>
                          s.reference == source.reference ||
                          s.reference == state.mapping?.reference,
                    )
                    .toList(),
          evidence,
          exampleXml,
          ws.instructions,
          contract['schema'],
        ),
        (_) {},
      );
      if (!valid()) throw StateError('작성 대상이 변경되었습니다.');
      final result = await desktop.ai.engine.validate(
        desktop.work.settings.execution,
        answer.xml,
      );
      final blueprint = result.plan['blueprint'] as Map;
      final nodes = blueprint['flow']['nodes'] as List;
      final targets = blueprint['target']['launchTargets'];
      if (blueprint['target']['platform'] != platform ||
          targets is! Map ||
          !nodes.any(
            (n) =>
                n['action'] == 'launch' &&
                targets[n['params']['target']] == target,
          ) ||
          !nodes.any(
            (n) =>
                n['type'] == 'assertion' &&
                (kind != 'design' ||
                    ['assertImage', 'assertLayout'].contains(n['action'])),
          )) {
        throw StateError('생성한 QA의 실행 대상 또는 검증 단계가 요청과 다릅니다.');
      }
      docs.add(
        QaDocument(
          id: documentId(state, platform, kind, target),
          name:
              '${state.screen} · ${state.state} · $platform · ${kind == 'design' ? '디자인' : '기능'}',
          source: answer.xml,
          prompt: evidence,
          storyEvidence: evidence,
          updatedAt: DateTime.now().toUtc().toIso8601String(),
        ),
      );
    }
    if (docs.isNotEmpty) await _save(board, revision, valid, docs: docs);
    return docs.length;
  }
}
