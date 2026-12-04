import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../features/interactive_terminal/view_models/project_agent_sessions.dart';

import '../../../core/widgets/qa_brand.dart';

import '../view_models/desktop_workspace_view_model.dart';
import '../view_models/terminal_workbench_view_model.dart';
import 'terminal_dock.dart';
import 'document_template_dialog.dart';
import '../view_models/document_template_view_model.dart';
import 'adaptive_workbench.dart';
import 'blueprint_workspace.dart';
import 'xml_block_studio.dart';
import '../view_models/xml_block_workbench_view_model.dart';
import '../../../core/widgets/model_text_field.dart';
import '../../../features/ai_authoring/models/ai_request.dart';
import '../../../features/ai_authoring/views/qa_agent_panel.dart';
import '../../../features/scenario_editor/views/flow_forms.dart';
import '../../../features/run_review/views/run_results.dart';
import '../../../features/run_review/views/journey_media_dialog.dart';
import '../../../features/run_review/views/jira_draft_dialog.dart';
import '../../../features/run_review/views/engine_settings_fields.dart';
import 'run_panel.dart';
import 'project_home.dart';
import 'project_folder_dialog.dart';
import 'workbench_style.dart' show WorkbenchRunStatus;
import 'storyboard_workspace.dart';
import '../view_models/storyboard_authoring.dart';
import '../view_models/project_home_view_model.dart';

class DesktopWorkspaceView extends StatefulWidget {
  const DesktopWorkspaceView({this.onToggleTheme, super.key});
  final VoidCallback? onToggleTheme;
  @override
  State<DesktopWorkspaceView> createState() => _DesktopWorkspaceViewState();
}

class _DesktopWorkspaceViewState extends State<DesktopWorkspaceView> {
  bool _flow = true, _navigation = false, _assistant = true, _results = false;
  bool _compactAgent = false;
  ({
    String projectId,
    String documentId,
    String stateKey,
    String? journeyName,
    int? step,
  })?
  _storyboardReturn;
  bool get _inlineResults =>
      _results && MediaQuery.sizeOf(context).height >= 700;

  void _showResults({bool toggle = true}) {
    if (MediaQuery.sizeOf(context).height >= 700) {
      setState(() => _results = toggle ? !_results : true);
      return;
    }
    setState(() => _results = false);
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: WorkbenchDialogBody(
          width: 1000,
          height: 650,
          child: Column(
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('실행 로그 / 결과'),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('결과 닫기'),
                  ),
                ],
              ),
              Expanded(
                child:
                    Consumer2<
                      DesktopWorkspaceViewModel,
                      XmlBlockWorkbenchViewModel
                    >(
                      builder: (context, vm, blocks, _) =>
                          _resultBody(vm, blocks),
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _compiledPreview = false;
  bool get _composition => context.read<XmlBlockWorkbenchViewModel>().enabled;
  set _composition(bool value) =>
      context.read<XmlBlockWorkbenchViewModel>().setEnabled(value);
  AppLifecycleListener? _lifecycle;
  Future<AppExitResponse>? _pendingExit;
  GlobalKey<StoryboardWorkspaceState>? _activeStoryboard;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<DesktopWorkspaceViewModel>().initialize();
    });
    _lifecycle = AppLifecycleListener(
      onExitRequested: () => _pendingExit ??= _prepareForExit().whenComplete(
        () => _pendingExit = null,
      ),
    );
  }

  Future<AppExitResponse> _prepareForExit() async {
    final storyboard = _activeStoryboard?.currentState;
    if (storyboard != null && !await storyboard.prepareToLeave()) {
      return AppExitResponse.cancel;
    }
    if (!mounted || !await _leave() || !mounted) return AppExitResponse.cancel;
    final terminals = context.read<TerminalWorkbenchViewModel>();
    final projectTerminals = context.read<ProjectAgentSessions>();
    final recording = context.read<DesktopWorkspaceViewModel>().journeys;
    if (terminals.active ||
        projectTerminals.active ||
        recording?.occupied == true) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('앱 종료'),
          content: Text(
            recording?.occupied == true
                ? '진행 중인 녹화와 터미널 세션을 종료하고 작업실을 닫습니다.'
                : '이 앱의 모든 터미널 세션을 종료하고 작업실을 닫습니다.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('모두 종료'),
            ),
          ],
        ),
      );
      if (confirmed != true) return AppExitResponse.cancel;
    }
    await terminals.closeAll();
    try {
      await projectTerminals.closeAll();
    } on StateError {
      return AppExitResponse.cancel;
    }
    if (terminals.sessions.any((s) => s.service.cleanupUnknown)) {
      return AppExitResponse.cancel;
    }
    await recording?.close();
    return AppExitResponse.exit;
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<bool> _leave() async {
    final vm = context.read<DesktopWorkspaceViewModel>();
    final blocks = context.read<XmlBlockWorkbenchViewModel>();
    if (blocks.busy || vm.busy || context.read<ProjectHomeViewModel>().busy) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('진행 중인 작업을 완료하거나 취소한 뒤 이동하세요.')),
      );
      return false;
    }
    if (blocks.dirty) {
      final save = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('XML 블록 조합 저장'),
          content: const Text('현재 조합과 라이브러리를 저장하고 이동합니다.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'cancel'),
              child: const Text('현재 문서 유지'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'discard'),
              child: const Text('변경 버리기'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'save'),
              child: const Text('저장 후 이동'),
            ),
          ],
        ),
      );
      if (save == null || save == 'cancel') return false;
      if (save == 'save' && !await blocks.save()) return false;
      if (!mounted) return false;
    }
    // Sessions retain their QA/cwd identity while the user navigates.
    if (vm.busy) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('진행 중인 작업을 취소하거나 완료한 뒤 이동하세요.')),
      );
      return false;
    }
    if (!vm.dirty) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('저장하지 않은 문서 또는 프롬프트'),
        content: const Text('변경 내용을 저장하고 이동할 수 있습니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'cancel'),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: const Text('변경 버리기'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: const Text('저장 후 이동'),
          ),
        ],
      ),
    );
    if (!mounted) return false;
    return choice == 'discard' || (choice == 'save' && await vm.save());
  }

  Future<String?> _input(String title, {String initial = ''}) async {
    final controller = TextEditingController(text: initial);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          key: const Key('workspace-dialog-input'),
          controller: controller,
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('확인'),
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    return value;
  }

  Future<void> _create(bool project) async {
    if (!await _leave() || !mounted) return;
    final vm = context.read<DesktopWorkspaceViewModel>();
    if (project) {
      String? selectedAgent;
      final result = await showDialog<(String, String)>(
        context: context,
        builder: (_) => ProjectFolderDialog(
          defaultParent: vm.workspace.repository.defaultParent,
          initialAgentProvider: vm.ai.settings.provider,
          onAgentSelected: (value) => selectedAgent = value,
        ),
      );
      if (!mounted || result == null) return;
      final previous = vm.workspace.projectId;
      await vm.createProject(
        result.$1,
        parent: result.$2,
        agentProvider: selectedAgent,
      );
      if (mounted &&
          selectedAgent != null &&
          vm.workspace.projectId != previous) {
        await openProjectAgent(context, vm.workspace);
      }
    } else {
      if (vm.workspace.projectId != null &&
          vm.workspace.repository.projectPath(vm.workspace.projectId!) ==
              null &&
          !await connectProjectFolder(context, vm.workspace)) {
        return;
      }
      if (!mounted) return;
      final name = await _input('새 QA');
      if (!mounted || name == null) return;
      await vm.createQa(name);
    }
  }

  Future<void> _templateQa({bool webOnly = false}) async {
    if (!await _leave() || !mounted) return;
    final ws = context.read<DesktopWorkspaceViewModel>().workspace;
    if (ws.projectId != null &&
        ws.repository.projectPath(ws.projectId!) == null &&
        !await connectProjectFolder(context, ws)) {
      return;
    }
    if (!mounted) return;
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => DocumentTemplateDialog(webOnly: webOnly),
    );
    if (!mounted) return;
    context.read<DocumentTemplateViewModel>().clear();
    if (created == true && ws.projectId != null && ws.qaId != null) {
      final blocks = context.read<XmlBlockWorkbenchViewModel>();
      final saved = await blocks.useSavedSource(ws.projectId!, ws.qaId!);
      if (mounted && saved) {
        setState(() => _flow = true);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(blocks.error ?? '원문 편집 모드를 저장하지 못했습니다.')),
        );
      }
    }
  }

  Future<void> _select(String? project, String? qa) async {
    if (!await _leave() || !mounted) return;
    context.read<DesktopWorkspaceViewModel>().select(project, qa);
    if (mounted) setState(() => _compiledPreview = false);
  }

  Future<void> _openStoryboard({
    String? sessionId,
    bool newSession = false,
  }) async {
    final vm = context.read<DesktopWorkspaceViewModel>();
    final project = vm.workspace.project;
    if (project == null || !await _leave() || !mounted) return;
    final qa = vm.workspace.qa;
    final previous = _storyboardReturn;
    final reopening =
        qa != null &&
        previous != null &&
        previous.projectId == project.id &&
        previous.documentId == qa.id &&
        qa.hasStoryboardState(previous.stateKey);
    final initial = reopening ? previous.stateKey : qa?.storyboardStateKey;
    if (vm.workspace.qa != null) vm.select(project.id, null);
    final authoring = StoryboardAuthoring(
      vm,
      sessionId: newSession ? null : (sessionId ?? qa?.sessionId),
    );
    final key = GlobalKey<StoryboardWorkspaceState>();
    _activeStoryboard = key;
    final StoryboardDestination? destination;
    try {
      destination = await Navigator.push<StoryboardDestination>(
        context,
        MaterialPageRoute(
          builder: (_) => StoryboardWorkspace(
            key: key,
            authoring: authoring,
            newSession: newSession,
            initialStateKey: initial,
            initialJourney: reopening ? previous.journeyName : null,
            initialStep: reopening ? previous.step : null,
            onToggleTheme: widget.onToggleTheme,
          ),
        ),
      );
    } finally {
      if (identical(_activeStoryboard, key)) _activeStoryboard = null;
    }
    if (!mounted ||
        destination == null ||
        vm.workspace.projectId != project.id) {
      return;
    }
    final id = destination.documentId;
    _storyboardReturn = (
      projectId: project.id,
      documentId: id,
      stateKey: destination.stateKey,
      journeyName: destination.journeyName,
      step: destination.step,
    );
    vm.select(project.id, id);
    setState(() {
      _compiledPreview = false;
      _flow = true;
    });
    final blocks = context.read<XmlBlockWorkbenchViewModel>();
    await blocks.loadingDocument;
    if (!mounted ||
        blocks.enabled ||
        vm.workspace.projectId != project.id ||
        vm.workspace.qaId != id) {
      return;
    }
    // Populate the block editor from the new document's own validated snapshot.
    await vm.work.validate();
    if (mounted && vm.workspace.qaId == id && vm.work.canUsePlan) {
      vm.work.loadPlanIntoFlow();
    }
  }

  Future<void> _settings() => showDialog<void>(
    context: context,
    builder: (context) => Consumer<DesktopWorkspaceViewModel>(
      builder: (context, vm, _) => FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(
          requestFocusCallback:
              (node, {alignment, alignmentPolicy, duration, curve}) {
                // Tab wrap must reveal controls above a long, scrolled settings form.
                FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
                  node,
                  alignment: 0.5,
                  alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
                );
              },
        ),
        child: AlertDialog(
          title: const Text('실행 환경 · AI CLI'),
          content: WorkbenchDialogBody(
            width: 760,
            height: 560,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Text(
                    'AI 작성 도구',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Text('PC에 설치된 CLI의 기존 로그인을 사용합니다.'),
                  DropdownButton<String>(
                    isExpanded: true,
                    value: vm.ai.settings.provider,
                    items: const [
                      DropdownMenuItem(
                        value: 'codex',
                        child: Text('OpenAI Codex CLI'),
                      ),
                      DropdownMenuItem(
                        value: 'claude',
                        child: Text('Claude Code CLI'),
                      ),
                    ],
                    onChanged: vm.busy
                        ? null
                        : (v) => vm.selectAuthoringProvider(v!),
                  ),
                  ModelTextField(
                    value: vm.ai.settings.executable,
                    onChanged: (v) => vm.ai.configure(
                      AiSettings(
                        provider: vm.ai.settings.provider,
                        executable: v,
                        model: vm.ai.settings.model,
                      ),
                    ),
                    enabled: !vm.busy,
                    caption: 'AI CLI 실행 파일 절대 경로',
                  ),
                  TextButton(
                    onPressed: vm.busy ? null : vm.ai.diagnose,
                    child: const Text('CLI 설치·로그인 진단'),
                  ),
                  if (vm.ai.diagnosis.isNotEmpty) Text(vm.ai.diagnosis),
                  if (vm.ai.error != null) Text(vm.ai.error!),
                  const Divider(),
                  Text('실행 엔진', style: Theme.of(context).textTheme.titleMedium),
                  EngineSettingsFields(enabled: !vm.busy),
                  EngineSettingsFields(enabled: !vm.busy, advanced: true),
                  const Text(
                    '결과 공유에는 연결된 서버와 실행 환경의 버전 호환이 필요합니다. 공유 실패는 로컬 결과를 바꾸지 않습니다.',
                  ),
                  Text(vm.workspace.repository.directory),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('닫기'),
            ),
            FilledButton(
              onPressed: vm.busy
                  ? null
                  : () async {
                      await vm.save();
                      if (context.mounted && vm.workspace.error == null) {
                        Navigator.pop(context);
                      }
                    },
              child: const Text('설정·작업 저장'),
            ),
          ],
        ),
      ),
    ),
  );
  Future<void> _authoringInstructions(DesktopWorkspaceViewModel vm) async {
    final ws = vm.workspace;
    final owner = (ws.projectId, ws.qaId);
    var instructions = ws.instructions, prompt = ws.prompt;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('QA 작성 지침'),
        content: WorkbenchDialogBody(
          width: 560,
          height: 300,
          child: ListView(
            children: [
              TextFormField(
                initialValue: instructions,
                minLines: 2,
                enabled: !vm.busy,
                onChanged: (value) => instructions = value,
                maxLines: 4,
                decoration: const InputDecoration(labelText: '프로젝트 공통 지침'),
              ),
              const SizedBox(height: 16),
              TextFormField(
                initialValue: prompt,
                minLines: 2,
                enabled: !vm.busy,
                onChanged: (value) => prompt = value,
                maxLines: 4,
                decoration: const InputDecoration(labelText: '이 QA의 지속 요청'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('닫기'),
          ),
          FilledButton(
            onPressed: () async {
              if (vm.busy || owner != (ws.projectId, ws.qaId)) return;
              ws.editInstructions(instructions);
              ws.editPrompt(prompt);
              if (await vm.save() && dialogContext.mounted) {
                Navigator.pop(dialogContext);
              }
            },
            child: const Text('저장'),
          ),
        ],
      ),
    );
  }

  Widget _ai(DesktopWorkspaceViewModel vm, XmlBlockWorkbenchViewModel blocks) {
    final ws = vm.workspace;
    final project = ws.project!, qa = ws.qa!;
    final session = qa.sessionId == null
        ? null
        : project.session(qa.sessionId!);
    final provider =
        session?.profile.provider ??
        project.agentProvider ??
        vm.ai.settings.provider;
    final composing = blocks.enabled && blocks.instances.isNotEmpty;
    return Column(
      children: [
        if (composing)
          ListTile(
            dense: true,
            title: const Text('블록 조합 편집 중'),
            subtitle: const Text('조합을 검증한 뒤 실행 XML의 수정을 요청할 수 있습니다.'),
            trailing: TextButton(
              onPressed: !vm.busy && !blocks.busy && blocks.current
                  ? () => _directDocument(showSource: true)
                  : null,
              child: const Text('XML 편집'),
            ),
          ),
        Expanded(
          child: QaAgentPanel(
            key: ValueKey('agent/${ws.projectId}/${ws.qaId}'),
            model: vm.ai,
            projectId: ws.projectId!,
            qaId: ws.qaId!,
            projectName: ws.project!.name,
            qaName: ws.qa!.name,
            provider: provider,
            modelId: session?.profile.model ?? vm.authoringModelFor(provider),
            resolveSettings: vm.settingsForAuthoring,
            sessions: vm.agentSessions,
            selectedNode: vm.selectedNode,
            onSend: vm.generate,
            onApply: () {
              if (composing || blocks.busy || !vm.applyProposal()) return false;
              if (blocks.enabled) blocks.setEnabled(false);
              setState(() {
                _flow = false;
                _compiledPreview = false;
              });
              return true;
            },
            onUndo: vm.canUndoAi ? vm.undoAi : null,
            enabled:
                !vm.busy && !blocks.busy && !composing && vm.contract != null,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<DesktopWorkspaceViewModel>();
    final blocks = context.watch<XmlBlockWorkbenchViewModel>();
    final home = context.watch<ProjectHomeViewModel>();
    context.watch<TerminalWorkbenchViewModel>();
    final ws = vm.workspace;
    final compact =
        MediaQuery.sizeOf(context).width < 1100 ||
        MediaQuery.textScalerOf(context).scale(13) > 16;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, bounds) => Column(
            children: [
              Container(
                height: workbenchLineHeight(context, 52),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                color: Theme.of(context).colorScheme.surface,
                child: Row(
                  children: [
                    Semantics(
                      button: true,
                      label: 'QA Checker 홈',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: home.busy ? null : () => _select(null, null),
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: QaLogo(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    PopupMenuButton<String>(
                      tooltip: '파일',
                      onSelected: (value) {
                        if (value == 'project') _select(null, null);
                        if (value == 'agent-drafts') {
                          importProjectAgentDraft(context, vm);
                        }
                        if (value == 'settings') _settings();
                        if (value == 'import') _importBlock();
                        if (value == 'import-path') _importBlock(usePath: true);
                        if (value == 'template') _templateQa();
                        if (value == 'instructions') _authoringInstructions(vm);
                        if (value == 'direct-file') _openDirectFile();
                        if (value == 'rename') _renameDocument(vm);
                        if (value == 'export') _exportDocument(vm, blocks);
                        if (value == 'direct-path') {
                          _openDirectFile(usePath: true);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'template',
                          enabled: ws.projectId != null && !vm.busy,
                          child: const Text('템플릿으로 새 QA'),
                        ),
                        const PopupMenuItem(
                          value: 'project',
                          child: Text('프로젝트 열기'),
                        ),
                        if (ws.project != null)
                          const PopupMenuItem(
                            value: 'agent-drafts',
                            child: Text('작성한 QA 가져오기'),
                          ),
                        const PopupMenuItem(
                          value: 'import',
                          child: Text('XML 블록 가져오기'),
                        ),
                        const PopupMenuItem(
                          value: 'import-path',
                          child: Text('XML 블록 경로 입력'),
                        ),
                        if (ws.qa != null) ...[
                          PopupMenuItem(
                            value: 'instructions',
                            enabled: !vm.busy,
                            child: const Text('QA 작성 지침'),
                          ),
                          PopupMenuItem(
                            value: 'direct-file',
                            enabled: !vm.busy && !blocks.busy,
                            child: const Text('XML 직접 열기'),
                          ),
                          PopupMenuItem(
                            value: 'rename',
                            enabled: !vm.busy && !blocks.busy,
                            child: const Text('문서 이름'),
                          ),
                          PopupMenuItem(
                            value: 'export',
                            enabled: !vm.busy && !blocks.busy,
                            child: const Text('내보내기'),
                          ),
                        ],
                        const PopupMenuItem(
                          value: 'direct-path',
                          child: Text('직접 XML 경로 입력'),
                        ),
                        const PopupMenuItem(
                          value: 'settings',
                          child: Text('실행 환경 / 연결'),
                        ),
                      ],
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('파일'),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: '편집',
                      onSelected: (value) {
                        final blocks = context
                            .read<XmlBlockWorkbenchViewModel>();
                        if (value == 'undo') blocks.undo();
                        if (value == 'redo') blocks.redo();
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'undo',
                          child: Text('실행 취소'),
                        ),
                        const PopupMenuItem(
                          value: 'redo',
                          child: Text('다시 실행'),
                        ),
                      ],
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('편집'),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: '보기',
                      onSelected: (value) {
                        if (value == 'navigation') {
                          _openNavigation(compact);
                        }
                        if (value == 'results') {
                          _showResults();
                        }
                        if (value == 'assistant') _openAssistant(compact);
                        if (value == 'project-terminal') {
                          openProjectAgentTerminal(context, ws);
                        }
                        if (value == 'android-inspector') {
                          showProjectAndroidInspector(context, vm);
                        }
                        if (value == 'journey-media' && ws.projectId != null) {
                          showJourneyMedia(
                            context,
                            projectId: ws.projectId!,
                            qa: ws.qa,
                          );
                        }
                        if (value == 'settings') _settings();
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'navigation',
                          child: Text('프로젝트 탐색'),
                        ),
                        const PopupMenuItem(
                          value: 'results',
                          child: Text('출력 / 결과'),
                        ),
                        PopupMenuItem(
                          value: 'assistant',
                          enabled: ws.qa != null,
                          child: const Text('QA 에이전트 열기 / 닫기'),
                        ),
                        if (ws.projectId != null) ...[
                          const PopupMenuItem(
                            value: 'project-terminal',
                            child: Text('프로젝트 터미널'),
                          ),
                          const PopupMenuItem(
                            value: 'android-inspector',
                            child: Text('Android 앱 검사'),
                          ),
                          if (vm.journeys != null)
                            const PopupMenuItem(
                              value: 'journey-media',
                              child: Text('영상·사진'),
                            ),
                        ],
                        const PopupMenuItem(
                          value: 'settings',
                          child: Text('실행 환경 / 연결'),
                        ),
                      ],
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('보기'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    QaTab(
                      label: '홈',
                      icon: Icons.format_list_bulleted,
                      selected: ws.qa == null,
                      onPressed: home.busy ? null : () => _select(null, null),
                    ),
                    if (ws.project != null && !compact)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: QaTab(
                          label: ws.project!.name,
                          icon: Icons.layers_outlined,
                          selected: ws.qa != null,
                          onPressed: () => _select(ws.projectId, null),
                        ),
                      ),
                    if (ws.qa != null)
                      Expanded(
                        child: Text(
                          compact
                              ? '${ws.project!.name} / ${ws.qa!.name}'
                              : ' / ${ws.qa!.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      )
                    else
                      const Spacer(),
                    if (!compact)
                      TextButton(
                        onPressed: _settings,
                        child: const Text('실행 환경 / 연결'),
                      ),
                    if (widget.onToggleTheme != null)
                      IconButton(
                        tooltip: '테마 전환',
                        onPressed: widget.onToggleTheme,
                        icon: Icon(
                          Theme.of(context).brightness == Brightness.dark
                              ? Icons.light_mode_outlined
                              : Icons.dark_mode_outlined,
                          size: 18,
                        ),
                      ),
                    TextButton(
                      onPressed: () => _openNavigation(compact),
                      child: const Text('탐색'),
                    ),
                    if (ws.qa != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: OutlinedButton.icon(
                          key: const Key('toggle-qa-agent'),
                          onPressed: () => _openAssistant(compact),
                          icon: Icon(
                            compact && _compactAgent
                                ? Icons.edit_note
                                : Icons.forum_outlined,
                            size: 17,
                          ),
                          label: Text(
                            compact && _compactAgent ? 'QA 편집기' : 'QA 에이전트',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (ws.error != null || vm.error != null)
                MaterialBanner(
                  content: Text(ws.error ?? vm.error!),
                  actions: [
                    TextButton(
                      onPressed: () => setState(() {
                        vm.error = null;
                        ws.error = null;
                      }),
                      child: const Text('닫기'),
                    ),
                  ],
                ),
              if (!vm.initialized)
                const Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(6),
                      child: Text('실행 환경 확인 중 · 첫 파일 검증에는 시간이 걸릴 수 있습니다.'),
                    ),
                    LinearProgressIndicator(),
                  ],
                ),
              Expanded(
                child: ws.qa == null
                    ? ProjectHome(
                        onStoryboard: _openStoryboard,
                        onWebQa: () => _templateQa(webOnly: true),
                        onNewSession: () => _openStoryboard(newSession: true),
                        onSession: (id) => _openStoryboard(sessionId: id),
                        onCreate: _create,
                        onOpen: _select,
                        onReceived: () {
                          if (mounted) {
                            setState(() {
                              _flow = false;
                              _compiledPreview = false;
                            });
                          }
                        },
                      )
                    : Row(
                        children: [
                          if (_navigation && !compact)
                            SizedBox(
                              width: 170,
                              child: _qaNavigation(vm, dialog: false),
                            ),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, area) {
                                final showAgent = compact
                                    ? _compactAgent
                                    : _assistant;
                                final paneWidth = compact
                                    ? area.maxWidth
                                    : (bounds.maxWidth * .30)
                                          .clamp(338.0, 440.0)
                                          .toDouble();
                                return Stack(
                                  children: [
                                    Positioned(
                                      left: 0,
                                      top: 0,
                                      bottom: 0,
                                      right: !compact && showAgent
                                          ? paneWidth + 1
                                          : 0,
                                      child: Offstage(
                                        offstage: compact && showAgent,
                                        child: ExcludeFocus(
                                          excluding: compact && showAgent,
                                          child: KeyedSubtree(
                                            key: const ValueKey(
                                              'workbench-editor',
                                            ),
                                            child: TickerMode(
                                              enabled: !compact || !showAgent,
                                              child: _editor(vm),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      width: paneWidth,
                                      right: 0,
                                      top: 0,
                                      bottom: 0,
                                      child: Offstage(
                                        offstage: !showAgent,
                                        child: ExcludeFocus(
                                          excluding: !showAgent,
                                          child: Material(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .surface,
                                            shape: compact
                                                ? null
                                                : Border(
                                                    left: BorderSide(
                                                      color: Theme.of(context)
                                                          .dividerColor,
                                                    ),
                                                  ),
                                            child: TickerMode(
                                              enabled: showAgent,
                                              child: _ai(vm, blocks),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ],
                      ),
              ),
              if (ws.qa != null)
                Theme(
                  data: _darkDock,
                  child: TerminalDock(
                    onDirectDocument: _directDocument,
                    onOpenQa: (identity) async {
                      final ids = identity.split('/');
                      if (ids.length == 2) await _select(ids[0], ids[1]);
                    },
                    collapsed: _inlineResults,
                    onOpen: () => setState(() => _results = false),
                    maxHeight:
                        (bounds.maxHeight -
                                workbenchLineHeight(context) * 7 -
                                180)
                            .clamp(100, 260),
                  ),
                ),
              Container(
                height: workbenchLineHeight(context, 26),
                color: Theme.of(context).colorScheme.surface,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    if (ws.project != null) ...[
                      Icon(
                        vm.dirty || blocks.dirty
                            ? Icons.edit_outlined
                            : Icons.check_circle_outline,
                        size: 14,
                        color: vm.dirty || blocks.dirty
                            ? Theme.of(context).colorScheme.tertiary
                            : Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(vm.dirty || blocks.dirty ? '저장하지 않은 변경' : '저장됨'),
                    ],
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        ws.qa?.name ?? ws.project?.name ?? '프로젝트 선택',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Flexible(child: WorkbenchRunStatus(vm.work.run.status)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _qaNavigation(DesktopWorkspaceViewModel vm, {required bool dialog}) {
    final project = vm.workspace.project;
    final count = project?.documents.length ?? 0;
    return ListView.builder(
      itemCount: count + (dialog ? 1 : 2),
      itemBuilder: (context, index) {
        if (index == 0) {
          if (!dialog) return ListTile(title: Text(project!.name), dense: true);
          return TextButton(
            onPressed: () {
              Navigator.pop(context);
              _select(null, null);
            },
            child: const Text('모든 프로젝트'),
          );
        }
        if (index > count) {
          return TextButton(
            onPressed: vm.busy ? null : () => _create(false),
            child: const Text('+ QA'),
          );
        }
        final qa = project!.documents[index - 1];
        return ListTile(
          dense: dialog ? null : true,
          title: Text(qa.name),
          selected: qa.id == vm.workspace.qaId,
          onTap: vm.busy
              ? null
              : () {
                  if (dialog) Navigator.pop(context);
                  _select(project.id, qa.id);
                },
        );
      },
    );
  }

  void _openNavigation(bool compact) {
    if (!compact) {
      setState(() => _navigation = !_navigation);
      return;
    }
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: WorkbenchDialogBody(
          width: 420,
          child: Consumer<DesktopWorkspaceViewModel>(
            builder: (context, vm, _) => Column(
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('프로젝트 탐색'),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('닫기'),
                    ),
                  ],
                ),
                Expanded(child: _qaNavigation(vm, dialog: true)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openAssistant(bool compact) => setState(() {
    if (compact) {
      _compactAgent = !_compactAgent;
    } else {
      _assistant = !_assistant;
    }
  });

  Future<void> _importBlock({bool usePath = false}) async {
    final vm = context.read<DesktopWorkspaceViewModel>();
    if (vm.workspace.qa == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('프로젝트에서 QA 문서를 먼저 여세요.')));
      return;
    }
    final blocks = context.read<XmlBlockWorkbenchViewModel>(),
        owner = context.read<XmlBlockWorkbenchViewModel>().identity;
    final path = usePath
        ? await _input('라이브러리에 가져올 XML 파일 경로')
        : await blocks.chooseFile();
    if (path != null && mounted && owner == blocks.identity) {
      if (await blocks.importFile(path) && mounted) {
        setState(() => _composition = true);
      }
    }
  }

  Future<void> _openDirectFile({bool usePath = false}) async {
    final vm = context.read<DesktopWorkspaceViewModel>(),
        blocks = context.read<XmlBlockWorkbenchViewModel>(),
        owner = context.read<XmlBlockWorkbenchViewModel>().identity;
    final path = usePath
        ? await _input('가져올 XML / JSON 절대 경로')
        : await blocks.chooseFile(allowJson: true);
    if (path == null || !mounted || owner != blocks.identity) return;
    if (!await _leave() || !mounted || owner != blocks.identity) return;
    await vm.importFile(path);
    if (mounted && owner == blocks.identity && vm.work.editor.error == null) {
      blocks.setEnabled(false);
      setState(() {
        _flow = true;
        _compiledPreview = false;
      });
    }
  }

  Future<void> _validateDocument() async {
    await context.read<XmlBlockWorkbenchViewModel>().validateDocument();
  }

  Future<void> _renameDocument(DesktopWorkspaceViewModel vm) async {
    final document = vm.workspace.qa;
    if (document == null) return;
    final project = vm.workspace.projectId;
    final name = await _input('QA 이름', initial: document.name);
    if (mounted &&
        name != null &&
        vm.workspace.projectId == project &&
        vm.workspace.qa?.id == document.id) {
      await vm.save(qaName: name);
    }
  }

  Future<void> _exportDocument(
    DesktopWorkspaceViewModel vm,
    XmlBlockWorkbenchViewModel blocks,
  ) async {
    final owner = blocks.identity;
    final composed = _composition;
    final path = await _input('내보낼 XML / JSON 경로 · 기존 파일 교체');
    if (path == null ||
        !mounted ||
        blocks.identity != owner ||
        composed != _composition) {
      return;
    }
    if (composed) {
      await blocks.export(path);
    } else {
      await vm.work.editor.save(path);
    }
  }

  Future<void> _saveDocument() async {
    final vm = context.read<DesktopWorkspaceViewModel>(),
        blocks = context.read<XmlBlockWorkbenchViewModel>();
    if (vm.busy || blocks.busy) return;
    if (await blocks.save()) await vm.save();
  }

  Future<void> _directDocument({bool showSource = false}) async {
    final blocks = context.read<XmlBlockWorkbenchViewModel>();
    if (blocks.busy) return;
    if (blocks.enabled) {
      final accept = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('직접 XML 문서로 전환'),
          content: const Text(
            '현재 실행 XML을 독립 문서로 편집합니다. 라이브러리 원본과 바깥 조합은 바뀌지 않습니다. 다시 조합하면 이 직접 편집 내용은 합성 결과로 교체됩니다.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('조합 유지'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('직접 문서 편집'),
            ),
          ],
        ),
      );
      if (accept != true || !mounted) return;
    }
    blocks.setEnabled(false);
    setState(() {
      _flow = !showSource;
      if (showSource) _compactAgent = false;
      _compiledPreview = false;
    });
  }

  Widget _editor(DesktopWorkspaceViewModel vm) {
    final blocks = context.watch<XmlBlockWorkbenchViewModel>();
    return LayoutBuilder(
      builder: (context, bounds) => Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            color: Theme.of(context).colorScheme.surface,
            height: workbenchLineHeight(context, 46),
            child: Row(
              children: [
                if (bounds.maxWidth >= 680) ...[
                  const Icon(Icons.description_outlined, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          vm.workspace.qa!.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        if (MediaQuery.textScalerOf(context).scale(14) <= 17)
                          Text(
                            vm.dirty || blocks.dirty ? '저장할 변경 있음' : '저장됨',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                      ],
                    ),
                  ),
                ],
                Flexible(
                  flex: bounds.maxWidth >= 680 ? 3 : 1,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        TextButton.icon(
                          key: const Key('workspace-save'),
                          onPressed: vm.busy || blocks.busy
                              ? null
                              : _saveDocument,
                          icon: const Icon(Icons.save_outlined, size: 16),
                          label: const Text('저장'),
                        ),
                        const SizedBox(width: 4),
                        OutlinedButton.icon(
                          key: const Key('workspace-validate'),
                          onPressed: vm.busy || blocks.busy
                              ? null
                              : _validateDocument,
                          icon: const Icon(Icons.rule, size: 16),
                          label: const Text('검증'),
                        ),
                        const SizedBox(width: 6),
                        FilledButton.icon(
                          key: const Key('workspace-run'),
                          onPressed: blocks.canExecuteDocument
                              ? () async {
                                  _showResults(toggle: false);
                                  await blocks.executeDocument();
                                }
                              : null,
                          icon: const Icon(Icons.play_arrow_rounded, size: 17),
                          label: const Text('실행'),
                        ),
                        if (vm.work.run.running)
                          TextButton(
                            onPressed: vm.work.cancel,
                            child: const Text('취소'),
                          ),
                        if (!blocks.enabled)
                          DesignReferenceButton(
                            compact: true,
                            blocked: vm.busy || blocks.busy,
                          ),
                        if (vm.workspace.qa?.storyboardStateKey != null)
                          TextButton.icon(
                            onPressed: vm.busy ? null : _openStoryboard,
                            icon: const Icon(
                              Icons.account_tree_outlined,
                              size: 16,
                            ),
                            label: const Text('스토리보드'),
                          ),
                        if (blocks.busy)
                          const Padding(
                            padding: EdgeInsets.all(8),
                            child: SizedBox.square(
                              dimension: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            height: workbenchLineHeight(context),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              border: Border(
                bottom: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  TextButton(
                    onPressed: () {
                      blocks.setEnabled(true);
                      setState(() => _compiledPreview = false);
                    },
                    style: TextButton.styleFrom(
                      backgroundColor: _composition && !_compiledPreview
                          ? Theme.of(context).colorScheme.surfaceContainer
                          : null,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 240),
                      child: Text(
                        'XML 블록${blocks.dirty ? ' *' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: vm.busy || blocks.busy ? null : _directDocument,
                    style: TextButton.styleFrom(
                      backgroundColor: !_composition && _flow
                          ? Theme.of(context).colorScheme.surfaceContainer
                          : null,
                    ),
                    child: const Text('Flow'),
                  ),
                  TextButton(
                    onPressed: () {
                      if (_composition) {
                        setState(() => _compiledPreview = true);
                      } else {
                        if (vm.work.flow.isDirty) vm.applyFlow();
                        setState(() => _flow = false);
                      }
                    },
                    style: TextButton.styleFrom(
                      backgroundColor:
                          (_composition && _compiledPreview) ||
                              (!_composition && !_flow)
                          ? Theme.of(context).colorScheme.surfaceContainer
                          : null,
                    ),
                    child: Text(_composition ? '생성 XML' : 'XML 원문'),
                  ),
                  if (_composition)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Text(
                        blocks.current ? '조합됨' : '조합 전',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: AbsorbPointer(
              absorbing: vm.work.run.running || vm.ai.busy,
              child: Padding(
                padding: EdgeInsets.zero,
                child: _composition
                    ? (_compiledPreview
                          ? Container(
                              color: Theme.of(context).colorScheme.surface,
                              width: double.infinity,
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.all(16),
                                child: SelectableText(
                                  blocks.compiledXml ??
                                      '현재 조합을 검증하면 생성 XML이 표시됩니다.',
                                  style: const TextStyle(
                                    fontFamily: 'Consolas',
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            )
                          : Theme(
                              data: _darkDock,
                              child: XmlBlockStudio(
                                importXml: _importBlock,
                                save: _saveDocument,
                              ),
                            ))
                    : _flow
                    ? const BlueprintWorkspace()
                    : _XmlSource(
                        source: vm.work.source,
                        edit: vm.work.editor.edit,
                        selected: vm.selectNode,
                      ),
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                TextButton(
                  onPressed: _showResults,
                  child: Text(_inlineResults ? '결과 접기' : '실행 로그 / 결과'),
                ),
                if (vm.selectedNode != null)
                  TextButton(
                    onPressed: vm.busy
                        ? null
                        : () async {
                            final node = vm.work.flow.nodes
                                .where((n) => n['id'] == vm.selectedNode)
                                .firstOrNull;
                            if (node == null) return;
                            final result =
                                await showDialog<Map<String, dynamic>>(
                                  context: context,
                                  builder: (_) => NodeForm(
                                    node: node,
                                    editor: vm.work.flow,
                                  ),
                                );
                            if (result != null) {
                              vm.work.flow.updateNode(vm.selectedNode!, result);
                            }
                          },
                    child: Text('속성: ${vm.selectedNode}'),
                  ),
                TextButton(
                  onPressed: vm.busy
                      ? null
                      : () => showDialog<void>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('실행·디자인·공유 고급 기능'),
                            content: WorkbenchDialogBody(
                              width: 850,
                              height: 650,
                              child: RunPanel(
                                openReceivedHome: () async {
                                  final home = context
                                      .read<ProjectHomeViewModel>();
                                  Navigator.pop(context);
                                  await _select(null, null);
                                  if (mounted && vm.workspace.qa == null) {
                                    home.navigate('available');
                                  }
                                },
                                execute: vm.execute,
                                validate: vm.validate,
                                blocked: vm.ai.busy,
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('닫기'),
                              ),
                            ],
                          ),
                        ),
                  child: const Text('고급 기능'),
                ),
              ],
            ),
          ),
          if (_inlineResults)
            SizedBox(
              height: (bounds.maxHeight - 220).clamp(80, 200),
              child: _resultBody(vm, blocks),
            ),
        ],
      ),
    );
  }

  Widget _resultBody(
    DesktopWorkspaceViewModel vm,
    XmlBlockWorkbenchViewModel blocks,
  ) => SingleChildScrollView(
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _resultSummary(vm, blocks),
          ExpansionTile(
            key: ValueKey(vm.work.run.result?['runId']),
            initiallyExpanded: vm.work.run.result?['outcome'] == 'failed',
            tilePadding: EdgeInsets.zero,
            title: Text(
              vm.work.run.checks.isEmpty
                  ? '진단 상세'
                  : '검사 결과 · 비교 이미지 (${vm.work.run.checks.length}건)',
              style: const TextStyle(fontSize: 12),
            ),
            children: [
              if (vm.resultOwner != null)
                SelectableText(
                  '실행 소속: ${vm.resultOwner}\nSnapshot: ${vm.resultSnapshot ?? '준비 중'}',
                ),
              RunResults(source: vm.work.source),
            ],
          ),
        ],
      ),
    ),
  );

  Future<void> _showRunImages(DesktopWorkspaceViewModel vm) async {
    final images = List.of(vm.work.run.images);
    if (images.isEmpty) return;
    var index = 0;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) {
          final frame = images[index];
          final filename = frame.path.replaceAll('\\', '/').split('/').last;
          return AlertDialog(
            title: const Text('실행 화면 증거'),
            content: WorkbenchDialogBody(
              width: 850,
              height: 500,
              child: Column(
                children: [
                  Expanded(
                    child: InteractiveViewer(
                      key: ValueKey(frame.path),
                      child: Center(
                        child: Image.memory(
                          frame.bytes,
                          key: ValueKey('evidence-preview-${frame.path}'),
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      if (images.length > 1)
                        IconButton(
                          tooltip: '이전 화면',
                          onPressed: index > 0
                              ? () => refresh(() => index--)
                              : null,
                          icon: const Icon(Icons.chevron_left),
                        ),
                      Expanded(
                        child: Text(
                          '${index + 1} / ${images.length}   $filename',
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (images.length > 1)
                        IconButton(
                          tooltip: '다음 화면',
                          onPressed: index + 1 < images.length
                              ? () => refresh(() => index++)
                              : null,
                          icon: const Icon(Icons.chevron_right),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('닫기'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _resultSummary(
    DesktopWorkspaceViewModel vm,
    XmlBlockWorkbenchViewModel blocks,
  ) {
    final run = vm.work.run, failure = vm.work.run.result?['failure'] as Map?;
    final node = failure?['nodeId'] as String?,
        mapping = blocks.currentRunMapping(node);
    final filename = mapping?['sourceFile']
        ?.replaceAll('\\', '/')
        .split('/')
        .last;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            WorkbenchRunStatus(
              run.status,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 16),
            Text(
              vm.resultOwner?.split(' (').first ??
                  vm.workspace.qa?.name ??
                  '현재 문서',
              style: const TextStyle(fontSize: 12),
            ),
            if (filename != null) ...[
              const SizedBox(width: 16),
              Text(filename, style: const TextStyle(fontSize: 12)),
            ],
            if (node != null && mapping != null)
              TextButton(
                onPressed: () {
                  blocks.focusGenerated(node);
                  setState(() => _composition = true);
                },
                child: const Text('원인 블록 보기'),
              ),
            if (run.images.isNotEmpty)
              TextButton.icon(
                key: const Key('workspace-png'),
                icon: const Icon(Icons.photo_outlined, size: 17),
                onPressed: () => _showRunImages(vm),
                label: Text('PNG ${run.images.length}개'),
              ),
            if (run.result?['outcome'] == 'failed' &&
                run.result?['runId'] is String)
              TextButton.icon(
                icon: const Icon(Icons.note_add_outlined),
                label: const Text('Jira 초안'),
                onPressed: () {
                  final result = run.result;
                  if (result == null || result['outcome'] != 'failed') return;
                  final draft = JiraDraftDialog(
                    result: result,
                    handoff: vm.jiraHandoff(result),
                    events: run.events,
                    checks: run.checks,
                  );
                  showDialog<void>(context: context, builder: (_) => draft);
                },
              ),
            if (run.reportDirectory != null)
              if (vm.journeys != null && vm.workspace.projectId != null)
                TextButton.icon(
                  onPressed: () => showJourneyMedia(
                    context,
                    projectId: vm.workspace.projectId!,
                    qa: vm.workspace.qa,
                  ),
                  icon: const Icon(Icons.perm_media_outlined, size: 16),
                  label: const Text('영상·사진'),
                ),
            if (run.reportDirectory != null)
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: run.reportDirectory!),
                  );
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('결과 폴더 경로를 복사했습니다.')),
                    );
                  }
                },
                child: const Text('결과 폴더 경로 복사'),
              ),
          ],
        ),
        if (failure != null)
          Text(
            '${failure['code'] ?? ''} · ${failure['message'] ?? ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
        if (run.error != null)
          Text(
            run.error!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
        if (run.images.isEmpty && run.result != null)
          const Text('수집된 화면 증거 없음', style: TextStyle(fontSize: 12)),
        if (vm.journeys?.target?.projectId == vm.workspace.projectId &&
            vm.journeys?.target?.qaId == vm.workspace.qaId &&
            vm.journeys?.issue != null)
          Text(
            vm.journeys!.issue!,
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }
}

class _XmlSource extends StatefulWidget {
  const _XmlSource({
    required this.source,
    required this.edit,
    required this.selected,
  });
  final String source;
  final ValueChanged<String> edit;
  final ValueChanged<String?> selected;
  @override
  State<_XmlSource> createState() => _XmlSourceState();
}

class _XmlSourceState extends State<_XmlSource> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.source,
  );
  bool _syncing = false;
  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
  }

  void _changed() {
    if (_syncing) return;
    widget.edit(_controller.text);
    final offset = _controller.selection.baseOffset;
    if (offset < 0) return;
    String? selected;
    for (final match in RegExp(
      r'<node\s[^>]*\bid="([^"]+)"[^>]*>[\s\S]*?</node>|<node\s[^>]*\bid="([^"]+)"[^>]*/>',
    ).allMatches(_controller.text)) {
      if (offset >= match.start && offset <= match.end) {
        selected = match.group(1) ?? match.group(2);
        break;
      }
    }
    widget.selected(selected);
  }

  @override
  void didUpdateWidget(covariant _XmlSource oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller.text != widget.source) {
      _syncing = true;
      _controller.value = TextEditingValue(
        text: widget.source,
        selection: TextSelection.collapsed(
          offset: _controller.selection.baseOffset.clamp(
            0,
            widget.source.length,
          ),
        ),
      );
      _syncing = false;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: const Key('workspace-source'),
    controller: _controller,
    expands: true,
    maxLines: null,
    minLines: null,
    style: const TextStyle(fontFamily: 'Consolas', fontSize: 13),
    decoration: const InputDecoration(
      border: OutlineInputBorder(),
      labelText: '전체 QA 원문 · XML / JSON',
    ),
  );
}

// 터미널·블록 작업대는 테마와 관계없이 어둡게 두되 앱 글꼴(Pretendard)을 쓴다.
final _darkDock = ThemeData(
  brightness: Brightness.dark,
  useMaterial3: false,
  fontFamily: 'Pretendard',
  fontFamilyFallback: const ['Malgun Gothic', 'Segoe UI'],
);
