import 'package:flutter/material.dart';

import '../../../features/project_workspace/models/workspace.dart';
import '../view_models/project_home_view_model.dart';
import 'project_folder_dialog.dart';

class ReceiveQaDialog extends StatefulWidget {
  const ReceiveQaDialog({
    super.key,
    required this.home,
    required this.source,
    required this.localId,
    required this.title,
    required this.xml,
  });
  final ProjectHomeViewModel home;
  final ReceiptSource source;
  final String localId, title, xml;

  @override
  State<ReceiveQaDialog> createState() => _ReceiveQaDialogState();
}

class _ReceiveQaDialogState extends State<ReceiveQaDialog> {
  late final ws = widget.home.desktop.workspace;
  late String destination = ws.projectId ?? ws.workspace.projects.first.id;
  late String name = widget.title;
  final paths = <String, String>{};

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.home,
    builder: (context, _) {
      final project = ws.workspace.projects
          .where((p) => p.id == destination)
          .firstOrNull;
      final source = widget.source;
      final copies = widget.home.packageCopies(source, destination);
      final folder = ws.repository.projectPath(destination);
      final path = folder == null
          ? null
          : paths.putIfAbsent(
              folder,
              () => ws.repository.sourcePath(
                destination,
                QaDocument(id: widget.localId, name: name, source: widget.xml),
              )!,
            );
      final stale = widget.home.receiptSource != source;
      final conflict = widget.home.receiptConflict(source);
      final valid =
          widget.home.canReceive &&
          project != null &&
          path != null &&
          !stale &&
          !conflict &&
          name.trim().isNotEmpty &&
          name.trim().length <= 512;
      return AlertDialog(
        title: const Text('팀 QA 받기'),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${widget.title} · ${source.package} · ${source.version}'),
              Text('서버 프로젝트 ${source.project}'),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: destination,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '받을 프로젝트'),
                items: [
                  for (final p in ws.workspace.projects)
                    DropdownMenuItem(
                      value: p.id,
                      child: Text(p.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => destination = v);
                },
              ),
              TextFormField(
                key: const Key('home-receive-name'),
                initialValue: name,
                maxLength: 512,
                decoration: const InputDecoration(labelText: '새 QA 이름'),
                onChanged: (value) => setState(() => name = value),
              ),
              if (path != null) ...[
                const Text('새로 저장할 파일'),
                SelectableText(path, key: const Key('home-receive-path')),
              ] else
                TextButton(
                  onPressed: project == null
                      ? null
                      : () => connectProjectFolder(
                          context,
                          ws,
                          destination: destination,
                        ),
                  child: const Text('이 프로젝트의 저장 폴더 연결'),
                ),
              if (project != null) ...[
                for (final r in copies)
                  if (project.documents.where((q) => q.id == r.qaId).firstOrNull
                      case final qa?)
                    Text(
                      '${r.versionId == source.id ? "같은 버전" : "다른 버전"} · ${qa.name} · ${r.version["version"]}${r.matches(qa.source) ? "" : " · 로컬 수정됨"}',
                    ),
                if (project.documents.any((q) => q.name == name.trim()))
                  const Text('같은 이름의 QA가 있습니다. 새 ID로 별도 저장합니다.'),
              ],
              const SizedBox(height: 8),
              Text(
                '새 로컬 사본을 만들고 서버의 내 고정 버전을 ${source.version}으로 설정합니다. 기존 파일과 수정 내용은 보존합니다.',
              ),
              if (stale) const Text('서버 또는 선택한 버전이 바뀌었습니다. 다시 선택하세요.'),
              if (conflict) const Text('같은 게시 버전의 ID 또는 해시가 기존 수신 기록과 다릅니다.'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const Key('home-receive-confirm'),
            onPressed: valid
                ? () => Navigator.pop(context, (
                    project: destination,
                    name: name.trim(),
                  ))
                : null,
            child: const Text('새 QA로 가져오기'),
          ),
        ],
      );
    },
  );
}
