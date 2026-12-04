import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/workspace.dart';
import '../models/storyboard.dart';
import '../repositories/workspace_repository.dart';

class WorkspaceViewModel extends ChangeNotifier {
  WorkspaceViewModel(this.repository);
  final WorkspaceRepository repository;
  Workspace _workspace = Workspace();
  Workspace get workspace => _workspace;
  String? projectId, qaId, error;
  String instructions = '', prompt = '';
  int selectionRevision = 0, promptRevision = 0;
  bool busy = false, ready = false, _disposed = false;
  QaProject? get project =>
      _workspace.projects.where((p) => p.id == projectId).firstOrNull;
  QaDocument? get qa =>
      project?.documents.where((q) => q.id == qaId).firstOrNull;
  bool get promptsDirty =>
      instructions != (project?.instructions ?? '') ||
      prompt != (qa?.prompt ?? '');
  String _id() => List.generate(
    16,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<bool> _operation(Future<void> Function() action) async {
    if (busy || _disposed) return false;
    busy = true;
    error = null;
    _notify();
    try {
      await action();
      return !_disposed;
    } catch (e) {
      if (!_disposed) error = '작업 공간 오류: $e';
      return false;
    } finally {
      if (!_disposed) {
        busy = false;
        _notify();
      }
    }
  }

  Future<bool> initialize() => _operation(() async {
    final value = await repository.load();
    if (_disposed) return;
    _workspace = value;
    ready = true;
  });
  void select(String? projectId, String? qaId) {
    if (busy || _disposed) return;
    this.projectId = projectId;
    this.qaId = qaId;
    instructions = project?.instructions ?? '';
    prompt = qa?.prompt ?? '';
    selectionRevision++;
    promptRevision++;
    error = null;
    _notify();
  }

  void editInstructions(String value) {
    if (busy || _disposed || value == instructions) return;
    instructions = value;
    promptRevision++;
    _notify();
  }

  void editPrompt(String value) {
    if (busy || _disposed || value == prompt) return;
    prompt = value;
    promptRevision++;
    _notify();
  }

  Future<bool> createProject(
    String name, {
    String? parent,
    String? agentProvider,
  }) => _operation(() async {
    if (name.trim().isEmpty) throw const FormatException('프로젝트 이름을 입력하세요.');
    final p = QaProject(
      id: _id(),
      name: name.trim(),
      agentProvider: agentProvider,
    );
    final value = await repository.save(
      _workspace.copyWith(projects: [..._workspace.projects, p]),
      projectId: p.id,
      parent: parent ?? repository.defaultParent,
    );
    if (_disposed) return;
    _workspace = value;
    projectId = p.id;
    qaId = null;
    instructions = '';
    prompt = '';
    selectionRevision++;
    promptRevision++;
  });
  Future<bool> connectFolder(
    String parent, {
    String? destination,
    String? agentProvider,
  }) => _operation(() async {
    final p = _workspace.projects
        .where((p) => p.id == (destination ?? projectId))
        .firstOrNull;
    if (p == null || repository.projectPath(p.id) != null) {
      throw const FormatException('연결할 기존 프로젝트를 선택하세요.');
    }
    _workspace = await repository.save(
      _workspace.copyWith(
        projects: [
          for (final item in _workspace.projects)
            item.id == p.id
                ? item.copyWith(agentProvider: agentProvider)
                : item,
        ],
      ),
      projectId: p.id,
      parent: parent,
    );
  });
  Future<bool> chooseProjectAgent(String destination, String provider) =>
      _operation(() async {
        if (projectId != destination ||
            !{'codex', 'claude'}.contains(provider)) {
          throw const FormatException('프로젝트와 작성 에이전트를 확인하세요.');
        }
        if (project?.agentProvider == provider) return;
        _workspace = await repository.save(
          _workspace.copyWith(
            projects: [
              for (final p in _workspace.projects)
                p.id == destination ? p.copyWith(agentProvider: provider) : p,
            ],
          ),
          canCommit: () => !_disposed && projectId == destination,
        );
      });
  Future<bool> createQa(
    String name,
    String source, {
    String? appiumConfig,
    String? sessionId,
  }) => _operation(() async {
    final p = project;
    if (p == null || name.trim().isEmpty) {
      throw const FormatException('프로젝트와 QA 이름이 필요합니다.');
    }
    if (sessionId != null && p.session(sessionId) == null) {
      throw StateError('선택한 작성 세션을 찾을 수 없습니다.');
    }
    final q = QaDocument(
      id: _id(),
      name: name.trim(),
      source: source,
      sessionId: sessionId,
      appiumConfig: appiumConfig,
    );
    final value = await repository.save(
      _workspace.copyWith(
        projects: _workspace.projects
            .map(
              (v) =>
                  v.id == p.id ? v.copyWith(documents: [...v.documents, q]) : v,
            )
            .toList(),
      ),
      projectId: p.id,
      qaId: q.id,
    );
    if (_disposed) return;
    _workspace = value;
    qaId = q.id;
    prompt = '';
    selectionRevision++;
    promptRevision++;
  });
  String newReceiptId() => _id();

  Future<bool> saveAuthoringSession(
    String destination,
    int revision,
    QaAuthoringSession session, {
    required bool create,
    required bool Function() isCurrent,
  }) => _operation(() async {
    final p = project;
    bool current() =>
        !_disposed &&
        isCurrent() &&
        projectId == destination &&
        _workspace.revision == revision;
    if (p == null || !current() || (p.session(session.id) == null) != create) {
      throw const FormatException('QA 세션이 변경되었습니다. 다시 열어 주세요.');
    }
    final updated = p.copyWith(
      sessions: create
          ? [...p.sessions, session]
          : [for (final s in p.sessions) s.id == session.id ? session : s],
    );
    final value = await repository.save(
      _workspace.copyWith(
        projects: [
          for (final item in _workspace.projects)
            item.id == p.id ? updated : item,
        ],
      ),
      projectId: destination,
      canCommit: current,
    );
    if (!_disposed) _workspace = value;
  });

  Future<bool> saveStoryboard(
    String destination,
    int revision,
    Storyboard board, {
    String? sessionId,
    bool filteredEvidenceContext = false,
    List<QaDocument> generated = const [],
    required bool Function() isCurrent,
  }) => _operation(() async {
    final p = project;
    bool current() =>
        !_disposed &&
        isCurrent() &&
        projectId == destination &&
        _workspace.revision == revision;
    if (p == null ||
        !current() ||
        (sessionId != null && p.session(sessionId) == null)) {
      throw const FormatException('프로젝트가 변경되었습니다. 다시 열어 주세요.');
    }
    final ids = p.documents.map((d) => d.id).toSet();
    if (generated.any((d) => d.sessionId != sessionId || !ids.add(d.id))) {
      throw const FormatException('이미 생성된 QA입니다.');
    }
    final updated = p.copyWith(
      storyboard: sessionId == null ? board : null,
      sessions: sessionId == null
          ? p.sessions
          : [
              for (final s in p.sessions)
                s.id == sessionId
                    ? s.copyWith(
                        board: board,
                        filteredEvidenceContext:
                            s.filteredEvidenceContext ||
                            filteredEvidenceContext,
                      )
                    : s,
            ],
      documents: [...p.documents, ...generated],
    );
    final value = await repository.save(
      _workspace.copyWith(
        projects: _workspace.projects
            .map((item) => item.id == destination ? updated : item)
            .toList(),
      ),
      projectId: destination,
      generatedIds: generated.map((q) => q.id),
      canCommit: current,
    );
    if (!_disposed) _workspace = value;
  });
  Future<bool> receiveQa(
    String destination,
    String name,
    String source, {
    String? localId,
    required Future<void> Function(String qaId) prepare,
    required bool Function() isCurrent,
  }) => _operation(() async {
    final p = _workspace.projects.where((p) => p.id == destination).firstOrNull;
    if (p == null || name.trim().isEmpty || !isCurrent()) {
      throw const FormatException('수신할 프로젝트와 QA 이름을 다시 선택하세요.');
    }
    if (localId != null &&
        (!RegExp(r'^[0-9a-f]{32}$').hasMatch(localId) ||
            p.documents.any((q) => q.id == localId))) {
      throw const FormatException('받을 QA ID가 이미 있거나 올바르지 않습니다.');
    }
    final q = QaDocument(
      id: localId ?? _id(),
      name: name.trim(),
      source: source,
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
    await prepare(q.id);
    if (_disposed || !isCurrent()) {
      throw const FormatException('수신 대상이 바뀌어 QA를 만들지 않았습니다.');
    }
    final value = await repository.save(
      _workspace.copyWith(
        projects: _workspace.projects
            .map(
              (v) => v.id == destination
                  ? v.copyWith(documents: [...v.documents, q])
                  : v,
            )
            .toList(),
      ),
      canCommit: isCurrent,
      projectId: destination,
      qaId: q.id,
    );
    if (_disposed) return;
    _workspace = value;
    projectId = destination;
    qaId = q.id;
    instructions = p.instructions;
    prompt = '';
    selectionRevision++;
    promptRevision++;
  });
  Future<bool> save(
    String source, {
    String? projectName,
    String? qaName,
    Map<String, String>? settings,
    String? appiumConfig,
    String? referenceRoot,
  }) => _operation(() async {
    final p = project;
    final q = qa;
    final projects = _workspace.projects
        .map(
          (v) => v.id == p?.id
              ? v.copyWith(
                  name: projectName,
                  instructions: instructions,
                  documents: v.documents
                      .map(
                        (d) => d.id == q?.id
                            ? d.copyWith(
                                name: qaName,
                                source: source,
                                prompt: prompt,
                                appiumConfig: appiumConfig,
                                referenceRoot: referenceRoot,
                              )
                            : d,
                      )
                      .toList(),
                )
              : v,
        )
        .toList();
    final value = await repository.save(
      _workspace.copyWith(projects: projects, settings: settings),
      projectId: p?.id,
      qaId: q?.id,
    );
    if (!_disposed) _workspace = value;
  });
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<bool> recordRun(String projectId, String qaId, LastRun summary) =>
      _operation(() async {
        final projects = _workspace.projects
            .map(
              (p) => p.id == projectId
                  ? p.copyWith(
                      documents: p.documents
                          .map(
                            (q) =>
                                q.id == qaId ? q.copyWith(lastRun: summary) : q,
                          )
                          .toList(),
                    )
                  : p,
            )
            .toList();
        final value = await repository.save(
          _workspace.copyWith(projects: projects),
        );
        if (!_disposed) _workspace = value;
      });
}
