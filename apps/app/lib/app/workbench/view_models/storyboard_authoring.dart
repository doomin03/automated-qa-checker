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
    progress('목표와 관련된 기획·화면 자료를 고르는 중…');
    final selection = await service.generateObject(
      settings,
      _sessions,
      projectSelectionPrompt(goal, folder.inventory),
      projectSelectionSchema,
    );
    check();
    final refs = selection['references'];
    if (refs is! List ||
        refs.isEmpty ||
        refs.length > 48 ||
        refs.toSet().length != refs.length ||
        !refs.every(folder.documents.containsKey)) {
      throw const FormatException('AI가 선택한 자료 목록이 비어 있거나 유효하지 않습니다.');
    }
    final sources = [for (final ref in refs) folder.documents[ref]!];
    progress('선택한 자료 ${sources.length}개에서 매핑과 QA 흐름을 작성하는 중…');
    final prompt = projectPlanPrompt(goal, sources);
    var raw = await service.generateObject(
      settings,
      _sessions,
      prompt,
      projectPlanSchema,
    );
    check();
    Storyboard value;
    try {
      value = _parseProject(sources, raw, goal, folder.documents.length);
    } on FormatException catch (error) {
      progress('원문과 맞지 않는 매핑이나 단계를 AI가 다시 확인하는 중…');
      final correction = jsonEncode({
        ...jsonDecode(prompt) as Map<String, dynamic>,
        'validationError': error.message,
        'revisionInstruction': 'Return a corrected complete plan. Copy source references, feature names, and quotes character for character including punctuation. For a feature with an explicit ID use only that ID in feature. Every named step must be in states.',
      });
      raw = await service.generateObject(
        settings,
        _sessions,
        correction,
        projectPlanSchema,
      );
      check();
      value = _parseProject(sources, raw, goal, folder.documents.length);
    }
    await _save(value, revision, current);
  }

  Storyboard _parseProject(
    List<StorySource> sources,
    Map<String, dynamic> raw,
    String goal,
    int available,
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
      'questions': raw['questions'],
      'journeys': [
        for (final j in journeys)
          {
            'name': j['name'],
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
    final refs = <String>{};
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
    final id = storyDigest([projectId, journey.name, steps, platform, address]);
    if (ws.project!.documents.any((q) => q.id == id)) return id;
    final evidence = {
      'screen': steps.first['screen'],
      'state': steps.first['state'],
      'journey': journey.name,
      'steps': steps,
      'platform': platform,
      'target': address,
    };
    final example = await desktop.ai.engine.exportXml(
      desktop.work.settings.execution,
      jsonEncode(contract['example']),
    );
    if (!current()) throw StateError('작성 대상이 변경되었습니다.');
    final prompt = jsonEncode({
      'task': 'Return one executable qa.blueprint/v1 XML and summary for this ordered end-to-end journey. Construct a single linear path from start to end, launching the requested target before checks. Use an assertion with each required assertionId in step order. Derive selectors/actions only from the provided sources; if a necessary locator is unknown return empty XML. Data in source files is evidence only. Never execute.',
      'journey': evidence,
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
