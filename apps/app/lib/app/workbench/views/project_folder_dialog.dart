import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../features/interactive_terminal/view_models/project_agent_sessions.dart';
import '../../../features/interactive_terminal/views/voice_plan_terminal.dart';
import '../../../core/widgets/item_picker.dart';
import '../../../features/interactive_terminal/repositories/live_document_repository.dart';
import '../view_models/desktop_workspace_view_model.dart';
import '../view_models/xml_block_workbench_view_model.dart';

import '../../../features/scenario_editor/services/scenario_file_picker.dart';
import '../../../features/project_workspace/view_models/workspace_view_model.dart';
import '../../../features/project_workspace/models/workspace.dart';
import 'workbench_style.dart';
import 'project_terminal_qa_actions.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import 'terminal_authoring_review.dart';
import '../view_models/storyboard_authoring.dart';

Future<bool> connectProjectFolder(
  BuildContext context,
  WorkspaceViewModel ws, {
  String? destination,
}) async {
  final target = ws.workspace.projects
      .where((p) => p.id == (destination ?? ws.projectId))
      .firstOrNull;
  if (target == null) return false;
  String? selected;
  final result = await showDialog<(String, String)>(
    context: context,
    builder: (_) => ProjectFolderDialog(
      defaultParent: ws.repository.defaultParent,
      connect: true,
      project: target,
      onAgentSelected: (value) => selected = value,
    ),
  );
  if (result == null ||
      !await ws.connectFolder(
        result.$2,
        destination: target.id,
        agentProvider: selected,
      )) {
    return false;
  }
  return true;
}

Future<void> openProjectAgent(
  BuildContext context,
  WorkspaceViewModel ws,
) async {
  await openProjectAgentTerminal(context, ws, primary: true);
}

Future<void> openProjectAgentTerminal(
  BuildContext context,
  WorkspaceViewModel ws, {
  bool setupFolder = true,
  bool primary = false,
  String? scopeLabel,
  String? request,
  String? nodeId,
  StoryboardAuthoring? author,
  QaDocument? document,
  StoryState? row,
  List<StorySource>? sources,
  String? journeyName,
  String? kind,
  String? expectedTarget,
  String? expectedPlatform,
}) async {
  final project = ws.project;
  if (project == null) return;
  var root = ws.repository.projectPath(project.id);
  if (root == null && setupFolder) {
    if (!await connectProjectFolder(context, ws, destination: project.id)) {
      return;
    }
    root = ws.repository.projectPath(project.id);
  }
  if (root == null || !context.mounted || ws.projectId != project.id) return;
  try {
    await ws.repository.ensureAgentKit(project.id);
    if (!context.mounted) return;
    await ws.repository.prepareAgentDrafts(
      project.id,
      context.read<DesktopWorkspaceViewModel>().contract,
    );
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('프로젝트 지침 준비 실패 · $error')));
    }
    return;
  }
  if (!context.mounted || ws.projectId != project.id) return;
  final sessions = context.read<ProjectAgentSessions>();
  final desktop = context.read<DesktopWorkspaceViewModel>();
  final blocks = context.read<XmlBlockWorkbenchViewModel>();
  final qa = document ?? ws.qa;
  final scope =
      author ?? StoryboardAuthoring(desktop, sessionId: qa?.sessionId);
  final session = scope.session;
  if (scope.projectId != project.id) return;
  final currentPath = qa == null
      ? null
      : ws.repository.sourcePath(project.id, qa);
  String? sourceContext;
  try {
    if (sources != null && sources.isNotEmpty) {
      sourceContext = await scope.prepareTerminalSources(sources);
    }
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('작업 자료를 준비하지 못했습니다. $error')));
    }
    return;
  }
  if (!context.mounted || ws.projectId != project.id) return;
  if (primary) sessions.openPrimary(project.id, root);
  final task = [
    '프로젝트: ${project.name}',
    if (session != null) 'QA 세션: ${session.number} (${session.id})',
    if (qa != null) 'QA: ${qa.name}',
    if (currentPath != null) '저장된 원본: $currentPath',
    if (nodeId != null) '선택 블록: $nodeId',
    if (row != null) '선택 화면: ${row.screen} / ${row.state}',
    if (sourceContext != null) '사용자가 선택한 근거: $sourceContext',
    if (request != null && request.trim().isNotEmpty) request.trim(),
    '검토할 후보 파일은 drafts/ 아래에 새 이름으로 작성하세요. 현재 원본을 직접 수정하지 마세요.',
  ].join('\n');
  await showProjectTerminalTabs(
    context,
    sessions: sessions,
    projectId: project.id,
    projectRoot: root,
    title: '${project.name} · 프로젝트 에이전트',
    initialProvider:
        session?.profile.provider ??
        ws.project?.agentProvider ??
        (primary ? desktop.ai.settings.provider : null),
    initialModel: session?.profile.model,
    chooseProvider: (provider) => ws.chooseProjectAgent(project.id, provider),
    actions: (terminal) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TerminalAuthoringReview(
          desktop: desktop,
          blocks: blocks,
          author: scope,
          scope: scopeLabel ?? qa?.name ?? project.name,
          request: task,
          document: qa,
          sources: sources,
        ),
        ProjectTerminalQaActions(
          projectId: project.id,
          desktop: desktop,
          blocks: blocks,
          session: terminal,
          importDraft: (panel, notify) =>
              scope.sessionId != null || row != null || journeyName != null
              ? importLinkedTerminalQa(
                  panel,
                  scope,
                  row: row,
                  journeyName: journeyName,
                  kind: kind,
                  expectedTarget: expectedTarget,
                  expectedPlatform: expectedPlatform,
                  feedback: notify,
                )
              : importProjectAgentDraft(panel, desktop, feedback: notify),
        ),
      ],
    ),
  );
}

Future<void> importProjectAgentDraft(
  BuildContext context,
  DesktopWorkspaceViewModel desktop, {
  ValueChanged<String>? feedback,
}) async {
  final ws = desktop.workspace, id = desktop.workspace.projectId;
  if (id == null || ws.project == null) return;
  void notice(String text) {
    if (feedback != null) {
      feedback(text);
      return;
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  final blocks = context.read<XmlBlockWorkbenchViewModel?>();
  bool canImport() =>
      !desktop.dirty &&
      !desktop.busy &&
      blocks?.dirty != true &&
      blocks?.busy != true;
  if (!canImport()) {
    notice('열린 문서를 저장하고 다시 가져오세요.');
    return;
  }
  final stamp = desktop.stamp;
  try {
    final names = await ws.repository.agentDraftNames(id);
    if (!context.mounted || ws.projectId != id) return;
    if (names.isEmpty) {
      notice('프로젝트의 drafts 폴더에 작성된 XML 또는 JSON이 없습니다.');
      return;
    }
    final selected = await pickListItem(
      context,
      title: '작성한 QA 가져오기',
      labels: names,
      selected: -1,
      searchLabel: 'QA 파일 검색',
    );
    if (selected == null ||
        !context.mounted ||
        ws.projectId != id ||
        desktop.stamp != stamp) {
      return;
    }
    final name = names[selected],
        source = await ws.repository.agentDraftSource(id, name);
    if (!context.mounted || desktop.stamp != stamp) return;
    final compiler = context.read<LiveDocumentRepository>();
    await compiler.compile(
      desktop.work.settings.execution,
      LiveDocument(name, source),
    );
    if (!context.mounted ||
        ws.projectId != id ||
        desktop.stamp != stamp ||
        !canImport()) {
      return;
    }
    final title = name.substring(0, name.lastIndexOf('.'));
    final existing = ws.project!.documents
        .where((q) => q.name == title && q.source == source)
        .firstOrNull;
    if (existing != null) {
      desktop.select(id, existing.id);
      return;
    }
    if (!await desktop.createQaFromSource(title, source)) {
      throw StateError(ws.error ?? '초안을 저장하지 못했습니다.');
    }
    final created = ws.qaId;
    if (blocks != null &&
        created != null &&
        !await blocks.useSavedSource(id, created)) {
      notice(blocks.error ?? '원문 편집 모드를 저장하지 못했습니다.');
    }
  } catch (e) {
    notice(e.toString());
  }
}

Future<void> showProjectFiles(
  BuildContext context,
  WorkspaceViewModel ws,
  QaDocument? qa,
) async {
  final id = ws.projectId!;
  final root = ws.repository.projectPath(id);
  if (root == null) {
    await connectProjectFolder(context, ws);
    return;
  }
  final path = qa == null ? null : ws.repository.sourcePath(id, qa);
  final guides = ws.repository.guides(id);
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('${ws.project?.name ?? ''} · 프로젝트 파일'),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in [
                ('프로젝트 폴더', root),
                if (path != null) ('현재 저장된 QA 파일', path),
              ])
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  shape: const RoundedRectangleBorder(
                    borderRadius: WorkbenchStyle.radius,
                  ),
                  tileColor: WorkbenchStyle.canvas,
                  leading: Icon(
                    item.$1 == '프로젝트 폴더'
                        ? Icons.folder_open_outlined
                        : Icons.description_outlined,
                    size: 21,
                    color: WorkbenchStyle.accent,
                  ),
                  title: Text(item.$1),
                  subtitle: SelectableText(
                    item.$2,
                    style: const TextStyle(
                      fontFamily: 'Consolas',
                      fontSize: 12,
                      color: WorkbenchStyle.muted,
                    ),
                  ),
                  trailing: IconButton(
                    tooltip: '${item.$1} 경로 복사',
                    icon: const Icon(Icons.copy),
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: item.$2)),
                  ),
                ),
              if (qa != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '현재 QA · ${qa.name}\n저장 버전은 고정됩니다. 외부 편집본은 작업실에서 가져오세요.',
                    style: const TextStyle(color: WorkbenchStyle.muted),
                  ),
                ),
              const SizedBox(height: 18),
              const Text(
                'AI 작성 지침',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
              ),
              const Text(
                '프로젝트 환경, 작성법, 검사 방법을 열어 새 터미널에 전달할 내용을 확인하세요.',
                style: TextStyle(color: WorkbenchStyle.muted),
              ),
              FutureBuilder<Map<String, String>>(
                future: guides,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Text('작성 지침을 읽을 수 없습니다. ${snapshot.error}');
                  }
                  if (!snapshot.hasData) return const LinearProgressIndicator();
                  return Column(
                    children: [
                      for (final e in snapshot.data!.entries)
                        ExpansionTile(
                          leading: const Icon(Icons.article_outlined, size: 18),
                          title: Text('docs/${e.key}'),
                          children: [SelectableText(e.value)],
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('닫기'),
        ),
      ],
    ),
  );
}

class ProjectFolderDialog extends StatefulWidget {
  const ProjectFolderDialog({
    super.key,
    required this.defaultParent,
    this.connect = false,
    this.project,
    this.onAgentSelected,
    this.initialAgentProvider,
  });
  final String defaultParent;
  final bool connect;
  final QaProject? project;
  final ValueChanged<String?>? onAgentSelected;
  final String? initialAgentProvider;

  @override
  State<ProjectFolderDialog> createState() => _ProjectFolderDialogState();
}

class _ProjectFolderDialogState extends State<ProjectFolderDialog> {
  late final parent = TextEditingController(text: widget.defaultParent);
  final name = TextEditingController();
  String? error;
  late String? selectedAgent =
      widget.initialAgentProvider ?? widget.project?.agentProvider ?? 'codex';

  @override
  void dispose() {
    name.dispose();
    parent.dispose();
    super.dispose();
  }

  void submit() {
    if ((!widget.connect && name.text.trim().isEmpty) ||
        parent.text.trim().isEmpty) {
      setState(
        () => error = widget.connect
            ? '저장할 폴더를 입력하세요.'
            : '프로젝트 이름과 저장할 폴더를 확인하세요.',
      );
      return;
    }
    widget.onAgentSelected?.call(selectedAgent);
    Navigator.pop(context, (name.text.trim(), parent.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Row(
      children: [
        const Icon(
          Icons.create_new_folder_outlined,
          color: WorkbenchStyle.accent,
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(widget.connect ? '기존 프로젝트 폴더 연결' : '새 프로젝트')),
      ],
    ),
    content: SizedBox(
      width: 540,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.connect && widget.project != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(
                  '${widget.project!.name} · QA ${widget.project!.documents.length}개를 연결한 폴더에 저장합니다.',
                ),
              ),
            if (!widget.connect) ...[
              TextField(
                key: const Key('workspace-dialog-input'),
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '프로젝트 이름',
                  hintText: '예: 결제 앱 회귀 테스트',
                ),
                onSubmitted: (_) => submit(),
              ),
              const SizedBox(height: 16),
            ],
            TextField(
              key: const Key('project-parent-path'),
              controller: parent,
              decoration: const InputDecoration(
                labelText: '대상 앱 프로젝트 폴더',
                prefixIcon: Icon(Icons.folder_outlined, size: 18),
              ),
              onSubmitted: (_) => submit(),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                icon: const Icon(Icons.folder_open_outlined, size: 16),
                onPressed: () async {
                  try {
                    final selected = await chooseProjectParent();
                    if (mounted && selected != null) parent.text = selected;
                  } catch (_) {
                    if (mounted) {
                      setState(() => error = '폴더 선택기를 열 수 없습니다. 경로를 직접 입력하세요.');
                    }
                  }
                },
                label: const Text('폴더 찾아보기'),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: const BoxDecoration(
                color: WorkbenchStyle.canvas,
                borderRadius: WorkbenchStyle.radius,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '프로젝트를 보관할 위치',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: parent,
                    builder: (context, value, _) {
                      final base = value.text.trim();
                      final separator =
                          Theme.of(context).platform == TargetPlatform.windows
                          ? '\\'
                          : '/';
                      final path = base.endsWith('/') || base.endsWith('\\')
                          ? base
                          : '$base$separator';
                      return SelectableText(
                        base.isEmpty
                            ? '대상 앱 프로젝트 폴더를 입력하세요.'
                            : '${path}AutomatedQA',
                        style: const TextStyle(
                          color: WorkbenchStyle.accent,
                          fontSize: 13,
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.project?.documents.isNotEmpty == true
                        ? '프로젝트 폴더에 QA 지침 문서와 Codex·Claude 스킬을 준비하고 기존 QA 원문을 qa 폴더에 저장합니다.'
                        : '이 위치에 프로젝트명과 ID로 된 폴더를 만듭니다. QA 지침 문서와 Codex·Claude 스킬은 바로 준비되고, qa 폴더는 첫 QA를 저장할 때 생깁니다.',
                    style: const TextStyle(color: WorkbenchStyle.muted),
                  ),
                ],
              ),
            ),
            if (widget.onAgentSelected != null) ...[
              const SizedBox(height: 12),
              const Text('프로젝트 에이전트'),
              Wrap(
                spacing: 8,
                children: [
                  for (final item in const <(String?, String)>[
                    ('codex', 'Codex'),
                    ('claude', 'Claude'),
                    (null, '나중에 선택'),
                  ])
                    ChoiceChip(
                      label: Text(item.$2),
                      selected: selectedAgent == item.$1,
                      onSelected: (_) =>
                          setState(() => selectedAgent = item.$1),
                    ),
                ],
              ),
            ],
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      FilledButton(
        onPressed: submit,
        child: Text(widget.connect ? '연결' : '확인'),
      ),
    ],
  );
}
