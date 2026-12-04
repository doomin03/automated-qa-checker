import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../core/authoring_profile.dart';

import '../../../features/project_workspace/view_models/workspace_view_model.dart';
import '../../../features/project_workspace/models/workspace.dart';
import '../../../features/project_workspace/services/desktop_defaults_service.dart';
import '../../../features/ai_authoring/view_models/ai_authoring_view_model.dart';
import '../../../features/ai_authoring/models/ai_request.dart';
import '../../../features/interactive_terminal/services/terminal_profile_service.dart';
import '../../../features/interactive_terminal/repositories/terminal_preferences_repository.dart';
import '../../../features/scenario_editor/repositories/blueprint_catalog.dart';
import '../../../features/run_review/services/jira_handoff_service.dart';
import '../../../features/run_review/models/engine_execution.dart';
import '../../../features/run_review/view_models/journey_recording_view_model.dart';
import 'workbench_view_model.dart';

class DesktopWorkspaceViewModel extends ChangeNotifier {
  DesktopWorkspaceViewModel(
    this.workspace,
    this.work,
    this.ai,
    this.catalog,
    this.defaults, {
    this.journeys,
  }) {
    _seenDocumentRevision = work.editor.revision;
    _seenSettingsRevision = work.settings.revision;
    for (final source in _sources) {
      source.addListener(_changed);
    }
    work.editor.addListener(_invalidate);
    work.settings.addListener(_invalidate);
  }
  final WorkspaceViewModel workspace;
  final JourneyRecordingViewModel? journeys;
  final WorkbenchViewModel work;
  final AiAuthoringViewModel ai;
  final BlueprintCatalog catalog;
  final DesktopDefaultsService defaults;
  bool initialized = false,
      _disposed = false,
      _saving = false,
      _executing = false,
      _syncingFlow = false;
  final _authoringPaths = <String, String>{};
  final _authoringModels = <String, String>{};
  int _providerSelection = 0;

  String authoringModelFor(String provider) => ai.settings.provider == provider
      ? ai.settings.model
      : _authoringModels[provider] ?? '';

  Future<AiSettings> settingsForAuthoring(String provider, String model) async {
    final current = ai.settings;
    String? path = current.provider == provider && current.executable.isNotEmpty
        ? current.executable
        : _authoringPaths[provider];
    if (path == null) {
      final saved = await TerminalPreferencesRepository(
        workspace.repository.directory,
      ).read();
      path =
          saved[provider] ??
          TerminalProfileService.findInstalled(provider) ??
          '';
    }
    return AiSettings(
      provider: provider,
      executable: path,
      model: AuthoringProfile.normalizeModel(model),
    );
  }

  Future<void> selectAuthoringProvider(String provider) async {
    if (!const ['codex', 'claude'].contains(provider) || busy || _disposed) {
      return;
    }
    final ticket = ++_providerSelection;
    final current = ai.settings;
    _authoringModels[current.provider] = current.model;
    if (current.executable.isNotEmpty) {
      _authoringPaths[current.provider] = current.executable;
      if (current.provider == provider) return;
    }
    final settings = await settingsForAuthoring(
      provider,
      _authoringModels[provider] ?? '',
    );
    if (_disposed || ticket != _providerSelection || busy) return;
    ai.configure(settings);
  }

  void selectAuthoringModel(String input) {
    if (_disposed || busy) throw StateError('진행 중인 작업이 끝난 후 모델을 선택하세요.');
    final current = ai.settings, model = AuthoringProfile.normalizeModel(input);
    _authoringModels[current.provider] = model;
    ai.configure(
      AiSettings(
        provider: current.provider,
        executable: current.executable,
        model: model,
      ),
    );
  }

  final Set<String> _runBlocks = {};
  bool get externalRunBlocked => _runBlocks.isNotEmpty;
  // Existing terminal assignments affect only the terminal reason.
  set externalRunBlocked(bool value) => setRunBlock('terminal', value);
  void setRunBlock(String reason, bool blocked) {
    if (blocked) {
      _runBlocks.add(reason);
    } else {
      _runBlocks.remove(reason);
    }
  }

  Set<String> get runBlockReasons => Set.unmodifiable(_runBlocks);
  String? error, selectedNode, resultOwner, resultSnapshot;
  (String?, String?) _activeDocument = (null, null);
  String _savedDevice = '', _savedReference = '';
  String? documentPlatform;
  ({Map<String, dynamic> result, String projectId, String qaId})? _jiraResult;

  JiraHandoffService? jiraHandoff(Map<String, dynamic> result) {
    final owner = _jiraResult;
    final runId = result['runId'], attempt = result['attempt'];
    if (owner == null ||
        !identical(owner.result, result) ||
        runId is! String ||
        attempt is! int) {
      return null;
    }
    return JiraHandoffService(
      workspace.repository.directory,
      owner.projectId,
      owner.qaId,
      runId,
      attempt,
    );
  }

  int selectionRevision = 0, _identityRevision = 0;
  int _seenDocumentRevision = 0, _seenSettingsRevision = 0;
  String? _undoSource;
  int? _undoRevision;
  Map<String, dynamic>? contract;
  Map<String, dynamic>? authoringContract;
  List<ChangeNotifier> get _sources => [workspace, work, ai];
  bool get busy =>
      _saving || _executing || workspace.busy || work.busy || ai.busy;
  bool get dirty =>
      workspace.promptsDirty ||
      work.flow.isDirty ||
      (workspace.qa != null &&
          (work.source != workspace.qa!.source ||
              work.settings.execution.referenceRoot != _savedReference ||
              work.settings.execution.appiumConfig != _savedDevice));
  bool get canUndoAi =>
      _undoSource != null && work.editor.revision == _undoRevision && !busy;
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _invalidate() {
    if (_disposed) return;
    final documentChanged = _seenDocumentRevision != work.editor.revision;
    final settingsChanged = _seenSettingsRevision != work.settings.revision;
    _seenDocumentRevision = work.editor.revision;
    _seenSettingsRevision = work.settings.revision;
    if (!documentChanged && !settingsChanged) return;
    if (ai.proposal != null) ai.invalidate();
    if (documentChanged && !_syncingFlow && work.flow.blueprint != null) {
      work.flow.clear();
    }
  }

  Future<void> initialize() async {
    if (initialized || _disposed) return;
    await workspace.initialize();
    if (_disposed) return;
    try {
      contract = await catalog.load();
      authoringContract = await catalog.authoring();
      var initial = <String, String>{};
      try {
        initial = await defaults.load();
      } catch (failure) {
        error = '번들 실행 환경 검증 실패: $failure. 외부 실행 환경 설정을 선택할 수 있습니다.';
      }
      if (_disposed) return;
      final s = {...initial, ...workspace.workspace.settings};
      for (final provider in ['codex', 'claude']) {
        _authoringModels[provider] = s['${provider}Model'] ?? '';
      }
      ai.configure(
        AiSettings(
          provider: s['aiProvider'] ?? 'codex',
          executable: s['aiExecutable'] ?? '',
          model: _authoringModels[s['aiProvider'] ?? 'codex'] ?? '',
        ),
      );
      work.settings.restore(initial, workspace.workspace.settings);
    } catch (_) {
      error = '앱 계약 또는 초기 연결 설정을 읽지 못했습니다.';
    }
    initialized = true;
    _changed();
  }

  void select(String? projectId, String? qaId) {
    if (busy || _disposed) return;
    workspace.select(projectId, qaId);
    _activateDocument();
    work.editor.loadWorkspaceDocument(workspace.qa?.source ?? '');
    _identityRevision++;
    selectNode(null);
    _undoSource = null;
    ai.resetContext();
    work.run.invalidateValidation();
    _changed();
  }

  void _activateDocument() {
    final projectId = workspace.projectId, qaId = workspace.qaId;
    final identity = (projectId, qaId);
    if (_activeDocument != identity) {
      journeys?.disarm();
      _activeDocument = identity;
      resultOwner = null;
      resultSnapshot = null;
      _jiraResult = null;
      error = null;
      work.run.clearDocument();
      work.design.clearDocument();
      work.message = null;
      final qa = workspace.qa;
      documentPlatform = qa == null
          ? null
          : QaDocument.sourcePlatform(qa.source);
      _savedDevice = documentPlatform == 'web'
          ? ''
          : qa?.appiumConfig?.trim() ?? '';
      _savedReference = qa?.referenceRoot?.trim() ?? '';
      work.settings.update(
        work.settings.value.copyWith(
          appiumConfig: _savedDevice,
          referenceRoot: _savedReference,
        ),
      );
      work.settings.selectPlatform(
        documentPlatform ?? (_savedDevice.isEmpty ? 'web' : 'android'),
      );
    }
    work.shared.repository.activateDocument(
      qaId == null ? null : '$projectId/$qaId',
    );
  }

  void selectNode(String? id) {
    if (selectedNode == id) return;
    selectedNode = id;
    selectionRevision++;
    ai.invalidate();
    _changed();
  }

  Future<void> createProject(
    String name, {
    String? parent,
    String? agentProvider,
  }) async {
    if (busy) return;
    if (await workspace.createProject(
      name,
      parent: parent,
      agentProvider: agentProvider,
    )) {
      _activateDocument();
      work.editor.loadWorkspaceDocument('');
      _identityRevision++;
      ai.resetContext();
      selectNode(null);
    }
  }

  Future<void> createQa(String name) async {
    if (busy || contract == null) return;
    // Public example starts editable; its target is explicit and never auto-run.
    final source = const JsonEncoder.withIndent('  ')
        .convert(contract!['example']);
    await createQaFromSource(name, source);
  }

  Future<bool> createQaFromSource(
    String name,
    String source, {
    String? appiumConfig,
    String? sessionId,
  }) async {
    if (busy || workspace.projectId == null) return false;
    if (await workspace.createQa(
      name,
      source,
      appiumConfig: appiumConfig,
      sessionId: sessionId,
    )) {
      _activateDocument();
      work.editor.loadWorkspaceDocument(source);
      _identityRevision++;
      ai.resetContext();
      selectNode(null);
      return true;
    }
    return false;
  }

  Future<bool> selectAndroidRunDevice(String serial, AiStamp owner) async {
    if (!_current(owner) ||
        busy ||
        journeys?.occupied == true ||
        documentPlatform != 'android' ||
        workspace.qa == null ||
        serial.isEmpty) {
      return false;
    }
    try {
      final config = await workspace.repository.androidConfig(serial);
      if (!_current(owner) || busy || journeys?.occupied == true) return false;
      work.settings.update(work.settings.value.copyWith(appiumConfig: config));
      return true;
    } catch (e) {
      if (_current(owner)) {
        error = '실행 기기 설정을 저장할 수 없습니다. $e';
        _changed();
      }
      return false;
    }
  }

  Map<String, String> get savedSettings => {
    ...work.settings.runtimeProvenance,
    'aiProvider': ai.settings.provider,
    'aiExecutable': ai.settings.executable,
    for (final entry in {
      ..._authoringModels,
      ai.settings.provider: ai.settings.model,
    }.entries)
      if (entry.value.isNotEmpty) '${entry.key}Model': entry.value,
    'nodePath': work.settings.value.nodePath,
    'cliPath': work.settings.value.cliPath,
    'reportRoot': work.settings.value.reportRoot,
    // Preserve old workspace-wide paths solely for explicit migration. New
    // values are saved with the current document and never become defaults.
    for (final key in ['referenceRoot', 'appiumConfig'])
      if (workspace.workspace.settings[key] case final legacy?
          when legacy.isNotEmpty)
        key: legacy,
  };

  String? legacyDocumentPath({required bool device}) {
    final qa = workspace.qa;
    if (qa == null || (device && documentPlatform == 'web')) return null;
    final key = device ? 'appiumConfig' : 'referenceRoot';
    final path = workspace.workspace.settings[key]?.trim();
    final saved = device ? qa.appiumConfig : qa.referenceRoot;
    if (path == null || path.isEmpty || saved != null) return null;
    bool matches(String? value) {
      if (value == null) return false;
      String normalize(String input) => Platform.isWindows
          ? input.replaceAll('/', '\\').toLowerCase()
          : input;
      return normalize(value.trim()) == normalize(path);
    }

    final owned = workspace.workspace.projects
        .expand((p) => p.documents)
        .any((doc) => matches(device ? doc.appiumConfig : doc.referenceRoot));
    return owned ? null : path;
  }

  void _syncTarget(String? target) {
    if (target == null) return;
    documentPlatform = target;
    if (target == 'web' && work.settings.value.appiumConfig.isNotEmpty) {
      work.settings.update(work.settings.value.copyWith(appiumConfig: ''));
    }
    work.settings.selectPlatform(target);
  }

  Future<bool> save({String? projectName, String? qaName}) async {
    if (busy || _disposed) return false;
    if (work.flow.isDirty) applyFlow();
    _saving = true;
    _changed();
    final source = work.source;
    _syncTarget(QaDocument.sourcePlatform(source));
    final device = work.settings.execution.appiumConfig;
    final reference = work.settings.execution.referenceRoot;
    final saved = await workspace.save(
      source,
      projectName: projectName,
      qaName: qaName,
      settings: savedSettings,
      appiumConfig: device.isNotEmpty || workspace.qa?.appiumConfig != null
          ? device
          : null,
      referenceRoot: reference.isNotEmpty || workspace.qa?.referenceRoot != null
          ? reference
          : null,
    );
    if (_disposed) return false;
    if (saved) {
      _savedDevice = device;
      _savedReference = reference;
      work.editor.markWorkspaceSaved(source);
    }
    _saving = false;
    final current = saved && !dirty;
    if (saved) {
      error = current ? null : '저장하는 동안 새 변경이 들어왔습니다. 현재 초안을 다시 저장하세요.';
    }
    _changed();
    return current;
  }

  AiStamp get stamp => AiStamp(
    workspace.projectId ?? '',
    workspace.qaId ?? '',
    work.editor.revision,
    selectionRevision + workspace.selectionRevision,
    workspace.promptRevision,
    work.settings.revision + ai.settingsRevision,
    _identityRevision,
  );
  bool _current(AiStamp value) => !_disposed && stamp == value;
  Directory get agentSessions => Directory(
    '${workspace.repository.directory}${Platform.pathSeparator}sessions${Platform.pathSeparator}${workspace.projectId}',
  );

  Future<void> generate() async {
    if (busy || workspace.qa == null || contract == null) return;
    if (work.flow.isDirty) applyFlow();
    await ai.generate(
      stamp: stamp,
      isCurrent: _current,
      engineSettings: work.settings.execution,
      sessions: agentSessions,
      source: work.source,
      instructions: workspace.instructions,
      loadGuides: () => workspace.repository.guides(workspace.projectId!),
      qaPrompt: workspace.prompt,
      selectedNode: selectedNode,
      contract: contract!,
    );
  }

  bool applyProposal() {
    final proposal = ai.proposal;
    if (busy ||
        proposal == null ||
        ai.status != 'review' ||
        !_current(proposal.stamp)) {
      error = '이전 문서/선택의 제안입니다. 다시 생성하세요.';
      _changed();
      return false;
    }
    return applyTerminalDraft(proposal);
  }

  Future<AiProposal> reviewTerminalDraft(String draftName) async {
    final project = workspace.projectId;
    if (busy || project == null || workspace.qa == null || work.flow.isDirty) {
      throw StateError('대상 QA와 편집 중인 Flow를 먼저 확인하세요.');
    }
    final snapshot = stamp, originalText = work.source;
    final execution = work.settings.execution;
    final draft = await workspace.repository.agentDraftSource(
      project,
      draftName,
    );
    final candidate = await ai.engine.validate(execution, draft);
    PreparedScenario? original;
    String? issue;
    try {
      original = await ai.engine.validate(execution, originalText);
    } catch (e) {
      issue = e.toString();
    }
    if (!_current(snapshot) ||
        work.source != originalText ||
        work.flow.isDirty) {
      throw StateError('검토 중 QA가 변경되었습니다. 다시 검토하세요.');
    }
    return AiProposal(
      answer: AiAnswer(draftName, draft, ''),
      candidate: candidate,
      original: original,
      sourceIssue: issue,
      source: originalText,
      stamp: snapshot,
    );
  }

  bool applyTerminalDraft(AiProposal proposal) {
    if (busy ||
        !_current(proposal.stamp) ||
        work.source != proposal.source ||
        work.flow.isDirty) {
      error = '검토 이후 문서가 변경되었습니다. 다시 검토하세요.';
      _changed();
      return false;
    }
    _undoSource = work.source;
    work.editor.edit(proposal.answer.xml);
    _undoRevision = work.editor.revision;
    work.run.invalidateValidation();
    ai.dismiss();
    error = null;
    _changed();
    return true;
  }

  void undoAi() {
    if (!canUndoAi) {
      error = '적용 이후 편집이 있어 이전 제안을 되돌릴 수 없습니다.';
      _changed();
      return;
    }
    work.editor.edit(_undoSource!);
    _undoSource = null;
    work.run.invalidateValidation();
    ai.dismiss();
    _changed();
  }

  void applyFlow() {
    if (work.flow.blueprint == null || busy) return;
    _syncingFlow = true;
    try {
      work.applyFlow();
      work.flow.markClean();
    } finally {
      _syncingFlow = false;
    }
  }

  void acceptExternalDocument(String source, Map<String, dynamic> plan) {
    if (_disposed || work.run.running) return;
    _syncingFlow = true;
    try {
      work.editor.edit(source);
      work.flow.load(plan['blueprint'] as Map<String, dynamic>);
      work.run.invalidateValidation();
    } finally {
      _syncingFlow = false;
    }
    _changed();
  }

  Future<void> validate() async {
    if (!busy && workspace.qa != null) {
      if (work.flow.isDirty) applyFlow();
      final identity = _activeDocument, source = work.source;
      _syncTarget(QaDocument.sourcePlatform(source));
      final config = work.settings.execution.appiumConfig;
      if (documentPlatform == 'android' && config.isNotEmpty) {
        try {
          final refreshed = await workspace.repository.refreshAndroidConfig(
            config,
          );
          if (_disposed ||
              identity != _activeDocument ||
              source != work.source ||
              work.settings.execution.appiumConfig != config) {
            return;
          }
          if (refreshed != config) {
            work.settings.update(
              work.settings.value.copyWith(appiumConfig: refreshed),
            );
          }
        } catch (e) {
          if (!_disposed && identity == _activeDocument) {
            error = '실행 기기 설정을 확인하세요. $e';
            _changed();
          }
          return;
        }
      }
      await work.validate();
      if (!_disposed &&
          identity == _activeDocument &&
          source == work.source &&
          work.canUsePlan) {
        final actual = work.run.plan?['blueprint']?['target']?['platform'];
        if (actual is String &&
            const {'web', 'android', 'ios'}.contains(actual) &&
            (actual != documentPlatform || actual != work.settings.platform)) {
          _syncTarget(actual);
          if (!work.canUsePlan) await work.validate();
        }
      }
      if (!_disposed &&
          identity == _activeDocument &&
          source == work.source &&
          work.canUsePlan) {
        work.loadPlanIntoFlow();
      }
    }
  }

  Future<void> execute() async {
    if (busy || externalRunBlocked || workspace.qa == null) return;
    if (journeys?.occupied == true) {
      error = '진행 중인 녹화를 마친 뒤 기능 QA를 실행하세요.';
      _changed();
      return;
    }
    if (work.flow.isDirty) applyFlow();
    if (!work.canUsePlan) {
      error = '현재 QA와 설정을 먼저 검증하세요.';
      _changed();
      return;
    }
    resultOwner =
        '${workspace.project!.name} / ${workspace.qa!.name} (${workspace.qaId})';
    resultSnapshot = work.run.plan?['blueprintSnapshotHash'] as String?;
    final projectId = workspace.projectId!, qaId = workspace.qaId!;
    final previous = work.run.result;
    _executing = true;
    _jiraResult = null;
    _changed();
    try {
      final capture = journeys;
      final root = workspace.repository.projectPath(projectId);
      final record =
          capture != null &&
          capture.armed != null &&
          root != null &&
          await capture.startForRun(
            projectRoot: root,
            projectId: projectId,
            qaId: qaId,
            config: work.settings.execution.appiumConfig,
            plan: work.run.plan!,
          );
      try {
        if (!_disposed &&
            workspace.projectId == projectId &&
            workspace.qaId == qaId &&
            work.canUsePlan &&
            work.run.plan?['blueprintSnapshotHash'] == resultSnapshot &&
            !externalRunBlocked) {
          await work.execute();
        }
      } finally {
        if (record) {
          final outcome = work.run.result;
          final fresh = outcome != null && !identical(outcome, previous);
          await capture.stop(
            outcome: fresh ? outcome['outcome'] : 'cancelled',
            runId: fresh ? outcome['runId'] : null,
            captureFailure:
                fresh &&
                const {
                  'failed',
                  'blocked',
                  'infra_error',
                }.contains(outcome['outcome']),
          );
        }
      }
      final result = work.run.result;
      if (_disposed || result == null || identical(result, previous)) return;
      _jiraResult = (result: result, projectId: projectId, qaId: qaId);
      final path = work.run.reportDirectory;
      if (path != null) {
        await workspace.recordRun(
          projectId,
          qaId,
          LastRun(
            runId: result['runId'],
            snapshotHash: resultSnapshot!,
            reportDirectory: path,
            outcome: result['outcome'],
          ),
        );
      }
    } finally {
      _executing = false;
      _changed();
    }
  }

  Future<void> importFile(String path) async {
    if (!busy) {
      await work.editor.open(path);
      _identityRevision++;
      ai.dismiss();
      selectNode(null);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final source in _sources) {
      source.removeListener(_changed);
    }
    work.editor.removeListener(_invalidate);
    work.settings.removeListener(_invalidate);
    super.dispose();
  }
}
