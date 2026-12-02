import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../features/scenario_editor/services/scenario_file_picker.dart';
import '../../../features/project_workspace/view_models/workspace_view_model.dart';
import '../../../features/project_workspace/models/workspace.dart';
import 'workbench_style.dart';

Future<bool> connectProjectFolder(
  BuildContext context,
  WorkspaceViewModel ws, {
  String? destination,
}) async {
  final target = ws.workspace.projects
      .where((p) => p.id == (destination ?? ws.projectId))
      .firstOrNull;
  if (target == null) return false;
  final result = await showDialog<(String, String)>(
    context: context,
    builder: (_) => ProjectFolderDialog(
      defaultParent: ws.repository.defaultParent,
      connect: true,
      project: target,
    ),
  );
  return result != null &&
      await ws.connectFolder(result.$2, destination: destination);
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
                '두 문서를 펼쳐 다음 후보 요청과 새 터미널에 전달할 내용을 확인하세요.',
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
  });
  final String defaultParent;
  final bool connect;
  final QaProject? project;

  @override
  State<ProjectFolderDialog> createState() => _ProjectFolderDialogState();
}

class _ProjectFolderDialogState extends State<ProjectFolderDialog> {
  late final parent = TextEditingController(text: widget.defaultParent);
  final name = TextEditingController();
  String? error;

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
                        ? '프로젝트별 폴더에 docs/PROJECT.md와 docs/QA-XML.md를 만들고, 기존 QA의 현재 원문을 qa 폴더에 저장합니다.'
                        : '이 위치에 프로젝트명과 ID로 된 폴더를 만듭니다. docs/PROJECT.md와 docs/QA-XML.md는 바로 생성되고, qa 폴더는 첫 QA를 저장할 때 생깁니다.',
                    style: const TextStyle(color: WorkbenchStyle.muted),
                  ),
                ],
              ),
            ),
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
