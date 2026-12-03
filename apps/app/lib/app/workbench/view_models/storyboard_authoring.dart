import 'dart:convert';
import 'dart:io';

import '../../../features/ai_authoring/models/storyboard_request.dart';

import '../../../features/ai_authoring/services/ai_cli_service.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import '../../../features/project_workspace/models/workspace.dart';
import '../../../features/project_workspace/services/story_source_file_service.dart';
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
      final source = board.sources.firstWhere((s) => s.role == option.role);
      final evidence = jsonEncode({
        'screen': state.screen,
        'state': state.state,
        'transition': state.transition,
        'expected': option.expected,
        'role': source.role,
        'reference': source.reference,
        'version': source.version,
        'quote': option.quote,
        'platform': platform,
        'kind': kind,
        'target': target,
      });
      final answer = await desktop.ai.repository.generate(
        desktop.ai.settings,
        _sessions,
        storyQaPrompt(
          board.sources,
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
