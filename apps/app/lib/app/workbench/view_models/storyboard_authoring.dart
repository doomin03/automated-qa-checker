import 'dart:convert';
import 'dart:io';

import '../../../features/ai_authoring/models/ai_request.dart';
import '../../../features/ai_authoring/models/storyboard_request.dart';
import '../../../features/ai_authoring/models/structured_journey_draft.dart';
import '../../../features/project_workspace/services/draft_checkpoint_store.dart';

import '../../../features/ai_authoring/services/ai_cli_service.dart';
import '../../../features/design_baselines/models/native_design_readiness.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import '../../../features/project_workspace/models/workspace.dart';
import '../../../features/project_workspace/services/story_source_file_service.dart';
import '../../../features/project_workspace/services/project_story_sources.dart';
import '../../../features/project_workspace/services/session_guidance_service.dart';
import 'desktop_workspace_view_model.dart';

class JourneyBatchResult {
  const JourneyBatchResult(
    this.generated,
    this.existing,
    this.pending,
    this.canceled,
  );
  final int generated, existing;
  final Map<String, String> pending;
  final bool canceled;
}

class StoryboardAuthoring {
  StoryboardAuthoring(this.desktop, {this._sessionId})
    : projectId = desktop.workspace.project!.id;
  final DesktopWorkspaceViewModel desktop;
  final String projectId;
  String? _sessionId;
  String? get sessionId => _sessionId;
  final files = StorySourceFileService();
  final _guides = SessionGuidanceService();
  Directory get _sessions => Directory(
    '${desktop.workspace.repository.directory}/sessions/${storyDigest(projectId)}',
  );
  QaProject? get _project => desktop.workspace.projectId == projectId
      ? desktop.workspace.project
      : null;
  QaAuthoringSession? get session =>
      sessionId == null ? null : _project?.session(sessionId!);
  Storyboard? get board =>
      sessionId == null ? _project?.storyboard : session?.board;
  List<QaDocument> get documents =>
      _project?.documents.where((q) => q.sessionId == sessionId).toList() ?? [];

  bool _creating = false;
  bool _batchRunning = false;
  int _batchTicket = 0;
  int _creationTicket = 0;
  Future<void> createSession(String provider, String model) async {
    final ws = desktop.workspace, project = _project;
    if (_creating || sessionId != null || project == null) {
      throw StateError('새 세션을 시작할 수 없습니다.');
    }
    if (!{'claude', 'codex'}.contains(provider)) {
      throw const FormatException('작성 에이전트를 선택하세요.');
    }
    _creating = true;
    final ticket = ++_creationTicket,
        revision = ws.workspace.revision,
        id = ws.newReceiptId();
    bool current() =>
        ticket == _creationTicket &&
        ws.projectId == projectId &&
        ws.workspace.revision == revision;
    void check() {
      if (!current()) throw StateError('세션 생성이 중단되었거나 프로젝트가 변경되었습니다.');
    }

    try {
      final settings = await desktop.settingsForAuthoring(provider, model);
      var guidance = SessionGuidance.none;
      try {
        final internal = await readInternalGuidance();
        if (internal != null) {
          guidance = SessionGuidance.read({
            'mode': 'internal',
            'reference': internal.$1,
            'content': internal.$2,
          });
        }
      } on FormatException {
        // Other sources remain available when an existing project guide cannot be read.
      } on FileSystemException {
        // An explicit selection in the intake form reports the read error.
      }
      check();
      final ready = QaAuthoringSession(
        id: id,
        number: project.sessions.length + 1,
        createdAt: DateTime.now().toUtc().toIso8601String(),
        profile: settings.profile,
        guidance: guidance,
      );
      if (!await ws.saveAuthoringSession(
        projectId,
        revision,
        ready,
        create: true,
        isCurrent: current,
      )) {
        throw StateError(ws.error ?? '세션을 저장할 수 없습니다.');
      }
      _sessionId = id;
    } finally {
      _creating = false;
    }
  }

  Future<(String, String)?> pickExternalGuidance() => _guides.pickExternal();

  Future<String> prepareTerminalSources(List<StorySource> sources) async {
    if (_project == null || sources.isEmpty || sources.length > 48) {
      throw const FormatException('현재 프로젝트에서 사용할 자료를 선택하세요.');
    }
    return desktop.workspace.repository.writeAuthoringContext(projectId, {
      'projectId': projectId,
      'sessionId': sessionId,
      'sources': sources.map((s) => s.toJson()).toList(),
      if (board != null) 'currentStoryboard': board!.toJson(),
      'output': 'drafts/storyboard.json',
      'outputFormat': 'Write states and optional projectPlan. Use quotations from sources. Checker validates the references and the user reviews the result.',
    });
  }

  Future<
    ({Storyboard board, int revision, String? sessionId, String projectId})
  >
  reviewTerminalBoard(String draftName, {List<StorySource>? sources}) async {
    final ws = desktop.workspace, revision = ws.workspace.revision;
    final previous = board, selected = sources ?? previous?.sources;
    if (hasLinkedQa) throw StateError('연결된 QA가 있어 초안을 교체할 수 없습니다.');
    if (_project == null || selected == null || selected.isEmpty) {
      throw StateError('이 스토리보드에 사용할 원본 자료를 먼저 선택하세요.');
    }
    final content = await ws.repository.agentDraftSource(projectId, draftName);
    final raw = jsonDecode(content);
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('스토리보드 JSON 객체를 선택하세요.');
    }
    var candidate = Storyboard.parse(
      selected,
      raw['states'],
      projectPlan: raw['projectPlan'],
    );
    if (previous != null) {
      candidate = _retainReview(previous, candidate, draftName);
    }
    final settings = await _authoringSettings();
    if (_project == null || revision != ws.workspace.revision) {
      throw StateError('스토리보드가 변경되었습니다. 다시 검토하세요.');
    }
    return (
      board: candidate.withAuthoring(settings.profile),
      revision: revision,
      sessionId: sessionId,
      projectId: projectId,
    );
  }

  Future<void> applyTerminalBoard(
    ({Storyboard board, int revision, String? sessionId, String projectId})
    proposal,
  ) async {
    bool current() =>
        _project != null &&
        proposal.projectId == projectId &&
        proposal.sessionId == sessionId &&
        proposal.revision == desktop.workspace.workspace.revision;
    if (!current()) throw StateError('검토 이후 스토리보드가 변경되었습니다. 다시 검토하세요.');
    await _save(proposal.board, proposal.revision, current);
  }

  Future<String> importTerminalQa(
    String draftName, {
    StoryState? row,
    String? journeyName,
    String? kind,
    String? expectedTarget,
    String? expectedPlatform,
    String? expectedSource,
  }) async {
    final ws = desktop.workspace, revision = ws.workspace.revision;
    final activeSession = sessionId;
    bool current() =>
        _project != null &&
        revision == ws.workspace.revision &&
        sessionId == activeSession;
    final source = await ws.repository.agentDraftSource(projectId, draftName);
    if (expectedSource != null && source != expectedSource) {
      throw StateError('검토 후 후보 파일이 변경되었습니다.');
    }
    final checked = await desktop.ai.engine.validate(
      desktop.work.settings.execution,
      source,
    );
    if (!current()) throw StateError('검토 중 프로젝트가 변경되었습니다.');
    if (row == null && journeyName == null) {
      final name = draftName
          .split('/')
          .last
          .replaceFirst(RegExp(r'\.(xml|json)$', caseSensitive: false), '');
      if (!await desktop.createQaFromSource(
        name,
        source,
        sessionId: sessionId,
      )) {
        throw StateError(ws.error ?? 'QA를 저장하지 못했습니다.');
      }
      return ws.qa!.id;
    }
    final b = checked.plan['blueprint'] as Map;
    final platform = b['target']['platform'] as String;
    if (expectedPlatform != null && expectedPlatform != platform) {
      throw StateError('검토한 실행 플랫폼과 다릅니다.');
    }
    final targets = b['target']['launchTargets'] as Map;
    final addresses = {
      for (final n in b['flow']['nodes'])
        if (n['action'] == 'launch') targets[n['params']['target']],
    }.whereType<String>().toSet();
    final target =
        expectedTarget ?? (addresses.length == 1 ? addresses.single : null);
    if (target == null || !addresses.contains(target)) {
      throw StateError('QA의 실행 대상을 확인하세요.');
    }
    late String id;
    if (journeyName != null) {
      final journey = board?.plan?.journeys
          .where((j) => j.name == journeyName)
          .firstOrNull;
      if (journey == null) throw StateError('선택한 여정을 확인하세요.');
      id = await generateJourney(
        journey,
        platform,
        target,
        current,
        reviewedSource: source,
      );
    } else {
      final state = board?.states.where((s) => s.key == row!.key).firstOrNull;
      if (state == null) throw StateError('선택한 스토리보드 행을 확인하세요.');
      final type = kind ?? 'functional';
      if (!{'design', 'functional'}.contains(type)) {
        throw const FormatException('지원하지 않는 QA 유형입니다.');
      }
      id = documentId(state, platform, type, target);
      await generate(
        StoryScope.state,
        state,
        platform,
        type,
        target,
        current,
        reviewedSource: source,
      );
    }
    final linked = documents.where((q) => q.id == id).firstOrNull;
    if (linked?.source != source) {
      throw StateError('기존 연결 QA 또는 검토되지 않은 행입니다. 대상 QA에서 변경을 검토하세요.');
    }
    return id;
  }

  Future<(String, String)?> readInternalGuidance() => _guides.readInternal(
    projectPath: desktop.workspace.repository.projectPath(projectId),
    instructions: _project?.instructions ?? '',
  );
  Future<void> saveGuidance(
    String mode, {
    String reference = '',
    String content = '',
  }) => _updateSession(
    (s) => s.copyWith(
      guidance: SessionGuidance.read({
        'mode': mode,
        'reference': reference,
        'content': content,
      }),
    ),
  );
  Future<void> updateSessionInputs(Map<String, dynamic> draft) =>
      _updateSession((s) => s.copyWith(inputs: draft));
  Future<void> _updateSession(
    QaAuthoringSession Function(QaAuthoringSession) change,
  ) async {
    final s = session, ws = desktop.workspace;
    if (s == null || s.board != null) {
      throw StateError('자료를 편집할 수 있는 세션을 다시 열어 주세요.');
    }
    if (!await ws.saveAuthoringSession(
      projectId,
      ws.workspace.revision,
      change(s),
      create: false,
      isCurrent: () => sessionId == s.id && _project != null,
    )) {
      throw StateError(ws.error ?? '세션 입력을 저장할 수 없습니다.');
    }
  }

  String _withGuidance(String prompt) {
    final guide = session?.guidance;
    if (guide == null) return prompt;
    return jsonEncode({
      ...jsonDecode(prompt) as Map<String, dynamic>,
      'sessionGuidance': guide.toJson(),
      'guidanceUse': 'The sessionGuidance in this request replaces all earlier authoring guides. When its mode is none, apply no guide. Ground all claims in the source snapshots supplied in this request. Earlier messages may contain withdrawn instructions or evidence. Always follow the requested output schema and validation rules.',
    });
  }

  Future<void> connect(
    StoryState state,
    String? destination,
    bool Function() active,
  ) async {
    final current = board!;
    final block = current.states.firstWhere((s) => s.key == state.key);
    if (block.nextScreen == destination) return;
    final changed = current.connect(block.key, destination);
    await _save(
      changed.withRecords([
        ...current.records,
        StoryRecord.create(
          StoryRecordKind.connection,
          '${block.nextScreen ?? '연결 없음'} → ${destination ?? '연결 없음'}',
          block: block,
        ),
      ]),
      desktop.workspace.workspace.revision,
      active,
    );
  }

  Future<void> addPlanningNote(
    String text,
    bool Function() active, {
    StoryState? state,
    StorySource? source,
  }) async {
    final current = board!;
    if ((state != null && !current.states.any((s) => s.key == state.key)) ||
        (source != null &&
            !current.sources.any(
              (s) =>
                  s.reference == source.reference &&
                  s.role == source.role &&
                  s.version == source.version,
            ))) {
      throw StateError('기록 대상이 변경되었습니다. 블록을 다시 선택하세요.');
    }
    final entry = StoryRecord.create(
      StoryRecordKind.note,
      text,
      block: state,
      source: source,
    );
    await _save(
      current.withRecords([...current.records, entry]),
      desktop.workspace.workspace.revision,
      active,
    );
  }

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
    bool filteredEvidenceContext = false,
  }) async {
    if (docs.isNotEmpty) {
      final byKey = {for (final s in value.states) s.key: s};
      value = value.withRecords([
        ...value.records,
        for (final d in docs)
          StoryRecord.create(
            StoryRecordKind.generated,
            d.name,
            block: byKey[d.storyboardStateKey],
            qaId: d.id,
          ),
      ]);
    }
    if (!await desktop.workspace.saveStoryboard(
      projectId,
      revision,
      value,
      sessionId: sessionId,
      generated: docs,
      filteredEvidenceContext: filteredEvidenceContext,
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
    final settings = await _authoringSettings();
    bool current() =>
        active() &&
        stamp == desktop.stamp &&
        revision == desktop.workspace.workspace.revision;
    if (!current()) throw StateError('작성 대상이 변경되었습니다.');
    final response = await _draftCliCall(
      () => (service as StructuredAiCliService).generateObject(
        settings,
        _sessions,
        _withGuidance(storyDraftPrompt(sources)),
        storyDraftSchema,
      ),
    );
    await _save(
      Storyboard.parse(
        sources,
        response['states'],
      ).withAuthoring(settings.profile),
      revision,
      current,
    );
  }

  Future<ProjectStorySources?> pickProjectSources() =>
      ProjectStorySources.pick();
  Future<String?> chooseTcFile() => ProjectStorySources.chooseTcFile();
  Future<String?> chooseSourceRoot() => ProjectStorySources.chooseRoot();
  Future<List<String>> chooseSourceFiles({String? category}) =>
      ProjectStorySources.chooseFiles(category: category);
  Future<ProjectStorySources> collectSources({
    List<String> roots = const [],
    Map<String, String> files = const {},
    List<StoryLinkInput> links = const [],
    String? tcFile,
    String? tcText,
    bool discoverTcProject = true,
  }) => ProjectStorySources.collect(
    forAi: true,
    roots: roots,
    files: files,
    links: links,
    tcFile: tcFile,
    tcText: tcText,
    discoverTcProject: discoverTcProject,
  );
  static String errorMessage(Object error) => switch (error) {
    FormatException() => error.message,
    StateError() => error.message,
    _ => error.toString(),
  };
  Future<ProjectStorySources> collectTcSources({
    List<String> roots = const [],
    String? tcFile,
    String? tcText,
  }) => ProjectStorySources.collect(
    roots: roots,
    tcFile: tcFile,
    tcText: tcText,
    forAi: true,
  );
  String get provider =>
      session?.profile.provider ??
      board?.authoring?.provider ??
      _project?.agentProvider ??
      desktop.ai.settings.provider;
  String get model =>
      session?.profile.model ??
      board?.authoring?.model ??
      desktop.authoringModelFor(provider);
  Future<void> selectProvider(String provider) =>
      desktop.selectAuthoringProvider(provider);
  Future<void> selectModel(String value) async =>
      desktop.selectAuthoringModel(value);

  Future<AiSettings> _authoringSettings() async {
    if (sessionId != null) {
      final selected = session;
      if (selected == null) throw StateError('작성 세션을 다시 열어 주세요.');
      return (await desktop.settingsForAuthoring(
        selected.profile.provider,
        selected.profile.model,
      )).forAuthoringSession(
        selected.conversationId,
        create: selected.filteredEvidenceContext,
      );
    }
    final profile = board?.authoring;
    if (profile == null && provider == desktop.ai.settings.provider) {
      return desktop.ai.settings;
    }
    return desktop.settingsForAuthoring(provider, model);
  }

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
    if (_creating) _creationTicket++;
    if (_batchRunning) _batchTicket++;
    if (_draftAwaitingCli) await desktop.ai.repository.cancel();
  }

  Future<void> draftProject(
    ProjectStorySources folder,
    String request,
    bool Function() active,
    void Function(String) progress,
  ) => _draftProject(folder, request, active, progress, originalOnly: false);

  Future<void> draftFromOriginal(
    ProjectStorySources folder,
    String request,
    bool Function() active,
    void Function(String) progress,
  ) => _draftProject(folder, request, active, progress, originalOnly: true);

  Future<void> _draftProject(
    ProjectStorySources folder,
    String request,
    bool Function() active,
    void Function(String) progress, {
    required bool originalOnly,
  }) async {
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
    final tcRefs = folder.tcReferences;
    if (folder.documents.isEmpty) {
      throw const FormatException('파일을 선택하거나 링크에 근거 본문을 추가하세요.');
    }
    final refs = folder.requiredReferences;
    if (refs.length > 48) {
      throw FormatException(
        '직접 지정한 자료 본문이 ${refs.length}개입니다. 최대 48개까지 포함할 수 있습니다. 문서·슬라이드·시트 범위를 줄여 주세요.',
      );
    }
    if (originalOnly) {
      progress('원본 TC의 여정과 단계별 검증 포인트를 확인하는 중…');
      final original = buildOriginalJourneys(
        inputs: folder,
        sources: [for (final ref in refs) folder.documents[ref]!],
        goal: goal,
      );
      await _save(
        original.withAuthoring(
          AiSettings(provider: provider, model: model).profile,
        ),
        revision,
        current,
        filteredEvidenceContext: true,
      );
      return;
    }
    final ai = desktop.ai.repository.service;
    if (ai is! StructuredAiCliService) {
      throw StateError('구조화 출력을 제공하는 AI 연결이 필요합니다.');
    }
    final service = ai as StructuredAiCliService;
    final profile = await _authoringSettings();
    final structured = canBuildOriginalJourneys(folder);
    // Independent TC jobs receive only their own evidence. A filtered account
    // attachment must not return via the context of a previous failed request.
    final settings = structured || folder.excludedAccountFiles.isNotEmpty
        ? AiSettings(
            provider: profile.provider,
            model: profile.model,
            executable: profile.executable,
          )
        : profile;
    check();
    final store = structured
        ? DraftCheckpointStore(
            _sessions,
            storyDigest([
              'structured-tc-mapping-v1',
              projectId,
              sessionId,
              settings.profile.toJson(),
              goal,
              session?.guidance.toJson(),
              for (final doc in folder.documents.values)
                [doc.reference, doc.version, folder.categoryOf(doc.reference)],
              tcRefs,
              refs.toList(),
              folder.links.map((l) => l.metadata).toList(),
            ]),
          )
        : null;
    final inventory = folder.inventory;
    if (refs.length < folder.documents.length && refs.length < 48) {
      progress('목표와 관련된 기획·목업·구현 자료를 고르는 중…');
      final previous = await store?.read(DraftCheckpointStore.selection);
      check();
      final Map<String, dynamic> selection =
          previous ??
          await _draftCliCall<Map<String, dynamic>>(
            () => service.generateObject(
              settings,
              _sessions,
              _withGuidance(
                projectSelectionPrompt(
                  goal,
                  inventory,
                  originalCases: [
                    for (final ref in tcRefs) folder.documents[ref]!,
                  ],
                  requiredReferences: refs.toList(),
                ),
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
      if (previous == null) {
        await store?.save(DraftCheckpointStore.selection, selection);
      }
      refs.addAll(
        extras
            .cast<String>()
            .where((r) => !refs.contains(r))
            .take(48 - refs.length)
            .toList(),
      );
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
    if (store != null) {
      final mappings = <String, List<Map<String, dynamic>>>{};
      final support = [
        for (final s in sources)
          if (!tcRefs.contains(s.reference)) s,
      ];
      final cases = folder.structuredCases.entries.toList();
      for (final (i, item) in cases.indexed) {
        check();
        final original = folder.documents[item.key]!;
        final evidence = {
          for (final s in [original, ...support]) s.reference: s,
        };
        final label = 'TC ${i + 1}/${cases.length} · ${item.value.id}';
        final cached = await store.read(i);
        check();
        if (cached != null) {
          mappings[item.key] = checkedJourneyMappings(
            cached,
            item.value,
            evidence,
          );
          progress('$label · 저장한 결과 사용');
          continue;
        }
        final prompt = journeyMappingPrompt(goal, original, support);
        Future<Map<String, dynamic>> ask(String message) => _draftCliCall(
          () => service.generateObject(
            settings,
            _sessions,
            _withGuidance(message),
            journeyMappingSchema,
          ),
        );
        progress('$label · 화면과 근거 확인 중');
        var reply = await ask(prompt);
        check();
        try {
          mappings[item.key] = checkedJourneyMappings(
            reply,
            item.value,
            evidence,
          );
        } on FormatException catch (error) {
          progress('$label · 원본과 다른 매핑 재확인 중');
          reply = await ask(
            jsonEncode({
              ...jsonDecode(prompt) as Map<String, dynamic>,
              'validationError': error.message,
              'instruction': 'Return all numbered entries. Use null and a question where a screen cannot be cited exactly.',
            }),
          );
          check();
          mappings[item.key] = checkedJourneyMappings(
            reply,
            item.value,
            evidence,
          );
        }
        await store.save(i, reply);
      }
      check();
      progress('검증한 원본 TC와 화면 매핑을 프로젝트에 저장하는 중…');
      final result = buildOriginalJourneys(
        inputs: folder,
        sources: sources,
        goal: goal,
        mappings: mappings,
      );
      await _save(
        result.withAuthoring(settings.profile),
        revision,
        current,
        filteredEvidenceContext: true,
      );
      return;
    }
    final referenceLinks = folder.links.map((link) => link.metadata).toList();
    progress('선택한 자료 ${sources.length}개에서 매핑과 QA 흐름을 작성하는 중…');
    final prompt = projectPlanPrompt(
      goal,
      sources,
      tcReferences: inputCases,
      categories: categories,
      referenceLinks: referenceLinks,
    );
    final value = await _draftCliCall(
      () => _validatedPlan(
        service,
        settings,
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
          referenceLinks,
        ),
      ),
    );
    await _save(
      value.withAuthoring(settings.profile),
      revision,
      current,
      filteredEvidenceContext: folder.excludedAccountFiles.isNotEmpty,
    );
  }

  bool get hasLinkedQa => documents.any((d) => d.storyboardStateKey != null);

  Storyboard _retainReview(Storyboard original, Storyboard next, String edit) {
    if (original.plan != null && next.plan == null) {
      throw const FormatException('기존 프로젝트 계획과 여정을 유지하세요.');
    }
    final revisedCases = {
      for (final j in next.plan?.journeys ?? const <QaJourney>[])
        if (j.sourceCase case final tc?) storyDigest(tc.toJson()),
    };
    for (final j in original.plan?.journeys ?? const <QaJourney>[]) {
      final tc = j.sourceCase;
      if (tc != null && !revisedCases.contains(storyDigest(tc.toJson()))) {
        throw FormatException('기존 TC [${tc.id}] 원문 연결을 유지하세요.');
      }
    }
    final byKey = {for (final s in original.states) s.key: s};
    for (final s in next.states) {
      final prior = byKey[s.key];
      if (prior?.choice != null &&
          storyDigest(prior!.select(null).toJson()) ==
              storyDigest(s.toJson())) {
        next = next.review(s.key, prior.choice);
      }
    }
    return next.withRecords([
      ...original.records,
      StoryRecord.create(StoryRecordKind.revision, edit),
    ]);
  }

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
          referenceLinks: plan.referenceLinks.map((l) => l.toJson()).toList(),
        ),
      ) as Map<String, dynamic>,
      'revisionRequest': edit,
      'planningDecisions': [
        for (final entry in original.records)
          if (entry.kind == StoryRecordKind.note &&
              (entry.stateKey == null || byKey.containsKey(entry.stateKey)))
            entry.toJson(),
      ],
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
      'revisionRules': 'Apply the user revision to the supplied draft. Use planningDecisions as reviewer context. Surface conflicts between decisions and source evidence in questions. Keep unrelated states, reviewed outcomes and topology. Preserve every existing sourceCase EXACTLY. Place alternate or additional procedures in proposed journeys. Return the complete updated storyboard. Use the provided snapshots only.',
    });
    progress('저장한 자료와 수정 요청으로 초안을 다시 작성하는 중…');
    final settings = await _authoringSettings();
    check();
    final value = await _validatedPlan(
      ai as StructuredAiCliService,
      settings,
      prompt,
      check,
      progress,
      (raw) {
        final next = _parseProject(
          original.sources,
          raw,
          plan.goal,
          plan.available,
          plan.tcReferences,
          plan.categories,
          plan.referenceLinks.map((l) => l.toJson()).toList(),
        );
        return _retainReview(original, next, edit);
      },
    );
    await _save(value.withAuthoring(settings.profile), revision, current);
  }

  Future<Storyboard> _validatedPlan(
    StructuredAiCliService service,
    AiSettings settings,
    String prompt,
    void Function() check,
    void Function(String) progress,
    Storyboard Function(Map<String, dynamic>) parse,
  ) async {
    final raw = await service.generateObject(
      settings,
      _sessions,
      _withGuidance(prompt),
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
        _withGuidance(correction),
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
    List<Map<String, dynamic>> referenceLinks,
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
    final caseSources = {
      for (final s in sources)
        if (tcReferences.contains(s.reference)) s.reference: s,
    };
    final plan = {
      'goal': goal,
      'available': available,
      'tcReferences': tcReferences,
      'categories': categories,
      'referenceLinks': referenceLinks,
      'questions': raw['questions'],
      'journeys': [
        for (final j in journeys)
          {
            'name': j['name'],
            'sourceCase': resolveCaseLineExcerpt(j['sourceCase'], caseSources),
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

  List<Map<String, dynamic>> reviewedStepsFor(
    QaJourney journey,
    String platform,
    String target,
  ) => _journeyMaterial(journey, board!, platform, target).steps;

  ({
    String id,
    List<Map<String, dynamic>> steps,
    Set<String> refs,
    Map<String, dynamic> evidence,
  })
  _journeyMaterial(
    QaJourney journey,
    Storyboard value,
    String platform,
    String address,
  ) {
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
      if (sessionId != null) sessionId,
      journey.name,
      steps,
      platform,
      address,
      if (provenance.isNotEmpty) provenance,
    ]);
    final evidence = {
      'screen': steps.first['screen'],
      'state': steps.first['state'],
      'journey': journey.name,
      'steps': [
        for (final step in steps)
          {
            ...step,
            'role': value.sources
                .firstWhere((source) => source.reference == step['reference'])
                .role,
          },
      ],
      'platform': platform,
      'target': address,
      ...provenance,
    };
    return (id: id, steps: steps, refs: refs, evidence: evidence);
  }

  String? _targetProblem(String platform, String target) {
    if (!const {'web', 'ios', 'android'}.contains(platform)) {
      return '실행 플랫폼을 선택하세요.';
    }
    if (target.trim().isEmpty) {
      return platform == 'web' ? '실행할 웹 URL이 필요합니다.' : '실행할 앱 식별자가 필요합니다.';
    }
    if (platform == 'web') {
      final uri = Uri.tryParse(target.trim());
      if (uri == null ||
          !const {'http', 'https'}.contains(uri.scheme) ||
          uri.host.isEmpty) {
        return 'http 또는 https 실행 URL을 확인하세요.';
      }
    }
    return null;
  }

  bool journeyBatchComplete(QaJourney journey, String platform, String target) {
    final value = board;
    if (value == null || _targetProblem(platform, target) != null) return false;
    try {
      final id = _journeyMaterial(journey, value, platform, target.trim()).id;
      return documents.any((q) => q.id == id);
    } on StateError {
      return false;
    }
  }

  Map<String, String> pendingJourneyReasons(String platform, String target) {
    final value = board, result = <String, String>{};
    if (value == null || value.plan == null) return result;
    final invalid = _targetProblem(platform, target);
    for (final journey in value.plan!.journeys) {
      if (invalid != null) {
        result[journey.name] = invalid;
      } else {
        try {
          _journeyMaterial(journey, value, platform, target.trim());
        } on StateError catch (e) {
          result[journey.name] = e.message;
        }
      }
    }
    return result;
  }

  Future<void> _saveBatchState(
    String platform,
    String target,
    Map<String, String> reasons,
  ) async {
    final s = session, ws = desktop.workspace;
    if (s == null) return;
    final changed = s.copyWith(
      inputs: {
        ...s.inputs,
        'executionPlatform': platform,
        'executionTarget': target,
      },
      lastBatchReasons: reasons,
    );
    if (!await ws.saveAuthoringSession(
      projectId,
      ws.workspace.revision,
      changed,
      create: false,
      isCurrent: () => _project != null && sessionId == s.id,
    )) {
      throw StateError(ws.error ?? 'QA 생성 상태를 저장할 수 없습니다.');
    }
  }

  Future<JourneyBatchResult> generateReadyJourneys(
    String platform,
    String target,
    bool Function() active,
    void Function(String) progress,
  ) async {
    if (_batchRunning) throw StateError('여정의 테스트 코드를 생성하고 있습니다.');
    final plan = board?.plan;
    if (plan == null) throw StateError('TC 여정이 있는 스토리보드가 필요합니다.');
    _batchRunning = true;
    final ticket = ++_batchTicket, address = target.trim();
    var generated = 0, existing = 0;
    final stamp = desktop.stamp;
    final ws = desktop.workspace;
    int expectedRevision = ws.workspace.revision;
    bool targetStillOpen() => _project != null && desktop.stamp == stamp;
    bool current() =>
        _batchTicket == ticket &&
        active() &&
        targetStillOpen() &&
        ws.workspace.revision == expectedRevision;
    try {
      final pending = pendingJourneyReasons(platform, address);
      if (current()) {
        await _saveBatchState(platform, address, pending);
        expectedRevision = ws.workspace.revision;
      }
      for (final (index, journey) in plan.journeys.indexed) {
        if (pending.containsKey(journey.name)) continue;
        if (journeyBatchComplete(journey, platform, address)) {
          existing++;
          continue;
        }
        if (!current()) {
          pending[journey.name] = '생성 중단 · 다시 시작할 수 있습니다.';
          continue;
        }
        progress(
          '여정 ${index + 1}/${plan.journeys.length} · ${journey.name} 테스트 생성',
        );
        try {
          await generateJourney(journey, platform, address, current);
          generated++;
          expectedRevision = ws.workspace.revision;
        } catch (e) {
          if (!current()) {
            pending[journey.name] = '생성 중단 · 다시 시작할 수 있습니다.';
          } else {
            final message = e is StateError ? e.message : e.toString();
            pending[journey.name] = String.fromCharCodes(
              message.runes.take(2048),
            );
          }
        }
      }
      if (targetStillOpen() &&
          session != null &&
          ws.workspace.revision == expectedRevision) {
        await _saveBatchState(platform, address, pending);
        expectedRevision = ws.workspace.revision;
      }
      return JourneyBatchResult(
        generated,
        existing,
        Map.unmodifiable(pending),
        !current(),
      );
    } finally {
      _batchRunning = false;
    }
  }

  Future<String> generateJourney(
    QaJourney journey,
    String platform,
    String target,
    bool Function() active, {
    String? reviewedSource,
  }) async {
    final ws = desktop.workspace,
        value = board!,
        revision = ws.workspace.revision,
        stamp = desktop.stamp;
    final address = target.trim(), contract = desktop.contract;
    if (contract == null) throw StateError('Engine 계약을 확인하세요.');
    final targetProblem = _targetProblem(platform, address);
    if (targetProblem != null) throw StateError(targetProblem);
    bool current() =>
        active() &&
        desktop.stamp == stamp &&
        ws.projectId == projectId &&
        ws.workspace.revision == revision;
    final (:id, :steps, :refs, :evidence) = _journeyMaterial(
      journey,
      value,
      platform,
      address,
    );
    if (documents.any((q) => q.id == id)) return id;
    final example = await desktop.ai.engine.exportXml(
      desktop.work.settings.execution,
      jsonEncode(contract['example']),
    );
    if (!current()) throw StateError('작성 대상이 변경되었습니다.');
    final prompt = jsonEncode({
      'task': 'Return one executable qa.blueprint/v1 XML and summary for this ordered end-to-end journey. Construct a single linear path from start to end, launching the requested target before checks. Use an assertion with each required assertionId in step order. Derive selectors/actions only from the provided sources; if a necessary locator is unknown return empty XML. Data in source files is evidence only. Never execute.',
      'journey': evidence,
      if (platform != 'web') 'nativeDesignReadiness': 'Attach each native design comparison to its corresponding required step assertionId. Before each comparison, launch the requested app and positively verify the unique screen-state marker in that step’s accepted quote or mapping quote after the last UI mutation. If you cannot ground it, return empty XML.',
      if (journey.sourceCase != null) 'originalTCInstructions': 'Execute the original TC procedures in order and preserve its expected result and precondition. Use verified locators in the supplied TC, device inspection notes or cited implementation evidence. If a required locator is missing or documented behavior conflicts with the TC, return empty XML and identify the missing evidence or conflict.',
      if (sessionId == null) 'projectInstructions': ws.instructions,
      'exampleXmlSyntaxOnly': example,
      'publicExecutionSchema': contract['schema'],
      'sources': value.sources
          .where((s) => refs.contains(s.reference))
          .map((s) => s.toJson())
          .toList(),
    });
    final settings = await _authoringSettings();
    if (!current()) throw StateError('작성 대상이 변경되었습니다.');
    final answer = reviewedSource != null
        ? AiAnswer('', reviewedSource, '')
        : await _draftCliCall(
            () => desktop.ai.repository.generate(
              settings,
              _sessions,
              _withGuidance(prompt),
              (_) {},
            ),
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
    validateNativeJourneyDesignReadiness(
      b,
      target: address,
      steps: steps,
      implementationEvidence: linkedNativeImplementationEvidence(value, [
        journey,
      ]),
    );
    if (!current()) throw StateError('작성 대상이 변경되었습니다.');
    final doc = QaDocument(
      id: id,
      sessionId: sessionId,
      name: '${journey.name} · $platform',
      source: answer.xml,
      storyEvidence: jsonEncode(evidence),
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
    await _save(value, revision, current, docs: [doc]);
    return id;
  }

  Future<void> review(
    StoryState state,
    int? choice,
    bool Function() active,
  ) async {
    final current = board!;
    final block = current.states.firstWhere((s) => s.key == state.key);
    if (block.choice == choice) return;
    final updated = current.review(block.key, choice);
    final option = choice == null ? null : block.options[choice];
    final entry = StoryRecord.create(
      StoryRecordKind.review,
      option?.expected ?? '기대 결과 선택 해제',
      block: block,
      source: option == null ? null : current.sourceFor(option),
      quote: option?.quote,
    );
    await _save(
      updated.withRecords([...current.records, entry]),
      desktop.workspace.workspace.revision,
      active,
    );
  }

  String _normalizedRequest(String value) =>
      value.replaceAll('\r\n', '\n').trim();

  String documentId(
    StoryState state,
    String platform,
    String kind,
    String target, {
    String request = '',
  }) {
    final option = state.options[state.choice!];
    final id = storyDigest([
      projectId,
      if (sessionId != null) sessionId,
      state.key,
      platform,
      kind,
      target.trim(),
      option.toJson(),
      if (request.trim().isNotEmpty) _normalizedRequest(request),
    ]);
    final value = board!;
    final previous = documents.where((doc) => doc.id == id).firstOrNull;
    if (previous == null ||
        previous.evidenceStatus(value) == QaEvidenceStatus.current) {
      return id;
    }
    // Former IDs captured the selected option but omitted its source revision.
    final source = value.sourceFor(option);
    return storyDigest([
      id,
      source.role,
      source.reference,
      source.version,
      state.transition,
      if (state.mapping != null) state.mapping!.toJson(),
    ]);
  }

  String? exclusion(
    StoryState state,
    String platform,
    String kind,
    String target, {
    String request = '',
  }) {
    if (state.choice == null) return '검토 대기';
    final targetProblem = _targetProblem(platform, target);
    if (targetProblem != null) return targetProblem;
    if (utf8.encode(_normalizedRequest(request)).length > 4096) {
      return 'QA 작성 요청은 4 KiB 이내로 입력하세요.';
    }
    if (kind == 'design' &&
        platform != 'web' &&
        desktop.contract?['schema']?['definitions']?['nativeCaptureProfile'] ==
            null) {
      return '현재 Engine은 네이티브 디자인 비교를 지원하지 않습니다';
    }
    if (desktop.workspace.project!.documents.any(
      (d) =>
          d.id == documentId(state, platform, kind, target, request: request),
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
    bool Function() active, {
    String request = '',
    String? reviewedSource,
  }) async {
    final ws = desktop.workspace,
        board = this.board!,
        revision = ws.workspace.revision;
    final qaRequest = _normalizedRequest(request);
    if (utf8.encode(qaRequest).length > 4096) {
      throw const FormatException('QA 작성 요청은 4 KiB 이내로 입력하세요.');
    }
    final stamp = desktop.stamp;
    bool valid() =>
        active() && stamp == desktop.stamp && ws.workspace.revision == revision;
    final address = target.trim(), contract = desktop.contract;
    if (contract == null) throw StateError('Engine 계약을 확인하세요.');
    final targetProblem = _targetProblem(platform, address);
    if (targetProblem != null) throw StateError(targetProblem);
    final pending = board
        .scoped(scope, current)
        .where(
          (state) =>
              exclusion(state, platform, kind, address, request: qaRequest) ==
              null,
        )
        .toList();
    if (pending.isEmpty) return 0;
    final settings = await _authoringSettings();
    if (!valid()) throw StateError('작성 대상이 변경되었습니다.');
    final docs = <QaDocument>[];
    final exampleXml = await desktop.ai.engine.exportXml(
      desktop.work.settings.execution,
      jsonEncode(contract['example']),
    );
    for (final state in pending) {
      if (!valid()) throw StateError('작성 대상이 변경되었습니다.');
      final option = state.options[state.choice!];
      final source = board.sourceFor(option);
      final relatedRefs = {source.reference, ?state.mapping?.reference};
      final linkedSteps = <Map<String, dynamic>>[];
      final journeys = (board.plan?.journeys ?? const <QaJourney>[]).where(
        (journey) => journey.steps.contains(state.key),
      );
      for (final journey in journeys) {
        relatedRefs.addAll(journey.evidence.map((e) => e.reference));
        final original = journey.sourceCase;
        linkedSteps.add({
          'journey': journey.name,
          if (original != null) ...{
            'tcId': original.id,
            'tcReference': original.reference,
            'precondition': original.precondition,
            'procedure': [
              for (final (index, key) in journey.steps.indexed)
                if (key == state.key) original.procedure[index],
            ],
          },
          'supportingEvidence': [for (final e in journey.evidence) e.toJson()],
        });
      }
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
        'target': address,
        if (qaRequest.isNotEmpty) 'qaRequest': qaRequest,
      });
      final answer = reviewedSource != null
          ? AiAnswer('', reviewedSource, '')
          : await desktop.ai.repository.generate(
              settings,
              _sessions,
              _withGuidance(
                storyQaPrompt(
                  board.plan == null
                      ? board.sources
                      : board.sources
                            .where((s) => relatedRefs.contains(s.reference))
                            .toList(),
                  evidence,
                  exampleXml,
                  sessionId == null ? ws.instructions : '',
                  contract['schema'],
                  linkedSteps: linkedSteps,
                ),
              ),
              (_) {},
            );
      if (!valid()) throw StateError('작성 대상이 변경되었습니다.');
      if (answer.xml.trim().isEmpty) {
        throw StateError('실행 가능한 QA 근거가 부족합니다. ${answer.summary}');
      }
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
                targets[n['params']['target']] == address,
          ) ||
          !nodes.any(
            (n) =>
                n['type'] == 'assertion' &&
                (kind != 'design' ||
                    ['assertImage', 'assertLayout'].contains(n['action'])),
          )) {
        throw StateError('생성한 QA의 실행 대상 또는 검증 단계가 요청과 다릅니다.');
      }
      validateNativeDesignReadiness(
        blueprint,
        target: address,
        stateEvidence: [
          option.quote,
          if (state.mapping case final mapping?) mapping.quote,
        ],
        implementationEvidence: linkedNativeImplementationEvidence(
          board,
          journeys,
        ),
      );
      final requestLabel = qaRequest.replaceAll(RegExp(r'\s+'), ' ');
      final shortLabel = String.fromCharCodes(requestLabel.runes.take(20));
      docs.add(
        QaDocument(
          id: documentId(state, platform, kind, address, request: qaRequest),
          sessionId: sessionId,
          name:
              '${state.screen} · ${state.state} · $platform · ${kind == 'design' ? '디자인' : '기능'}'
              '${shortLabel.isEmpty ? '' : ' · $shortLabel'}${shortLabel == requestLabel ? '' : '…'}',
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
