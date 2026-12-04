import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../view_models/project_home_view_model.dart';
import '../view_models/desktop_workspace_view_model.dart';
import '../view_models/xml_block_workbench_view_model.dart';
import '../../../features/project_workspace/models/workspace.dart';
import 'adaptive_workbench.dart';
import 'storyboard_agent_fields.dart';
import 'project_folder_dialog.dart';
import 'workbench_style.dart';
import 'receive_qa_dialog.dart';
import '../../../features/run_review/services/android_inspector_service.dart';
import '../../../features/run_review/view_models/android_inspector_view_model.dart';
import '../../../features/run_review/views/android_inspector_dialog.dart';
import '../../../features/run_review/views/journey_media_dialog.dart';

Future<bool> showProjectAndroidInspector(
  BuildContext context,
  DesktopWorkspaceViewModel desktop,
) async {
  final ws = desktop.workspace;
  final id = ws.projectId;
  if (id == null) return false;
  if (ws.repository.projectPath(id) == null &&
      !await connectProjectFolder(context, ws, destination: id)) {
    return false;
  }
  if (!context.mounted || ws.projectId != id) return false;
  final service = context.read<AndroidInspectorService>();
  final blocks = context.read<XmlBlockWorkbenchViewModel?>();
  final inspector = AndroidInspectorViewModel(service, ws.repository, id);
  final recording = desktop.journeys;
  bool hasManual() =>
      recording?.occupied == true &&
      recording?.automatic == false &&
      recording?.target?.projectId == id;
  void checkTarget() {
    final target = recording?.target;
    if (hasManual() &&
        (ws.projectId != id ||
            inspector.serial != target!.serial ||
            inspector.package.trim() != target.package)) {
      unawaited(recording!.stop(outcome: 'interrupted'));
    }
  }

  inspector.addListener(checkTarget);
  ws.addListener(checkTarget);
  unawaited(inspector.refresh());
  try {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ChangeNotifierProvider.value(
        value: inspector,
        child: AndroidInspectorDialog(
          create: (name, source, config) async {
            if (ws.projectId != id ||
                desktop.dirty ||
                desktop.busy ||
                blocks?.dirty == true ||
                blocks?.busy == true) {
              return false;
            }
            return desktop.createQaFromSource(
              name,
              source,
              appiumConfig: config,
            );
          },
        ),
      ),
    );
    return created == true;
  } finally {
    inspector.removeListener(checkTarget);
    ws.removeListener(checkTarget);
    if (hasManual()) await recording!.stop(outcome: 'completed');
    inspector.dispose();
  }
}

class ProjectHome extends StatelessWidget {
  const ProjectHome({
    super.key,
    required this.onCreate,
    required this.onStoryboard,
    this.onNewSession,
    this.onWebQa,
    this.onSession,
    required this.onOpen,
    required this.onReceived,
  });
  final Future<void> Function(bool project) onCreate;
  final Future<void> Function(String? project, String? qa) onOpen;
  final VoidCallback onReceived;
  final VoidCallback onStoryboard;
  final VoidCallback? onNewSession;
  final VoidCallback? onWebQa;
  final ValueChanged<String>? onSession;
  @override
  Widget build(BuildContext context) {
    final home = context.watch<ProjectHomeViewModel>();
    final desktop = context.watch<DesktopWorkspaceViewModel>(),
        ws = desktop.workspace;
    final locked = home.busy || desktop.busy || !ws.ready;

    return LayoutBuilder(
      builder: (context, bounds) {
        final compact =
            bounds.maxWidth < 1000 ||
            MediaQuery.textScalerOf(context).scale(13) > 16;
        return Column(
          children: [
            ColoredBox(
              color: Theme.of(context).colorScheme.surface,
              child: SizedBox(
                height: workbenchLineHeight(context, 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Icon(
                        Icons.dashboard_outlined,
                        size: 18,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        '작업 공간',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (ws.project != null && home.section == 'projects') ...[
                        const Text('  /  '),
                        Flexible(
                          child: Text(
                            ws.project!.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                      const Spacer(),
                      if (!compact) ...[
                        Icon(
                          home.shared.connected
                              ? Icons.cloud_done_outlined
                              : Icons.cloud_off_outlined,
                          size: 16,
                          color: home.shared.connected
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          home.shared.connected
                              ? (home.localMode ? '로컬 테스트 서버' : '서버 연결됨')
                              : '서버 연결 안 됨',
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(width: 10),
                      TextButton(
                        key: const Key('home-connect'),
                        onPressed: locked
                            ? null
                            : () => _connection(context, home),
                        child: const Text('서버 연결'),
                      ),
                      if (home.shared.connected)
                        TextButton(
                          onPressed: home.disconnect,
                          child: const Text('연결 해제'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            if (compact)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: DropdownButton<String>(
                  key: const Key('home-sections'),
                  value: home.section,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(value: 'projects', child: Text('내 프로젝트')),
                    DropdownMenuItem(
                      value: 'available',
                      child: Text('서버에서 받기'),
                    ),
                    DropdownMenuItem(value: 'received', child: Text('가져온 QA')),
                  ],
                  onChanged: locked
                      ? null
                      : (v) {
                          if (v != null) home.navigate(v);
                        },
                ),
              ),
            if (home.busy) const LinearProgressIndicator(minHeight: 2),
            if (ws.error != null)
              Text(
                ws.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (home.error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  home.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!compact)
                    SizedBox(
                      width: 206,
                      child: Material(
                        color: Theme.of(context).colorScheme.surface,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 16,
                          ),
                          child: ListView(
                            children: [
                              for (final item in [
                                ('projects', '내 프로젝트'),
                                ('available', '서버에서 받기'),
                                ('received', '가져온 QA'),
                              ])
                                ListTile(
                                  dense: true,
                                  selected: home.section == item.$1,
                                  shape: const RoundedRectangleBorder(
                                    borderRadius: WorkbenchStyle.radius,
                                  ),
                                  selectedTileColor: Theme.of(context)
                                      .colorScheme
                                      .primaryContainer,
                                  selectedColor: Theme.of(context)
                                      .colorScheme
                                      .primary,
                                  leading: Icon(switch (item.$1) {
                                    'projects' => Icons.folder_outlined,
                                    'available' =>
                                      Icons.cloud_download_outlined,
                                    _ => Icons.move_to_inbox_outlined,
                                  }, size: 19),
                                  title: Text(item.$2),
                                  onTap: locked
                                      ? null
                                      : () => home.navigate(item.$1),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (!compact) const VerticalDivider(width: 1),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 14 : 26,
                        vertical: compact ? 12 : 20,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Builder(
                            builder: (context) {
                              final actions = Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                children: [
                                  Text(
                                    {
                                      'projects': ws.project == null
                                          ? '프로젝트'
                                          : ws.project!.name,
                                      'available': '받을 수 있는 QA',
                                      'received': '가져온 QA',
                                    }[home.section]!,
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (home.section == 'projects') ...[
                                    if (ws.projectId != null &&
                                        home.desktop.journeys != null)
                                      IconButton(
                                        onPressed: locked
                                            ? null
                                            : () => showJourneyMedia(
                                                context,
                                                projectId: ws.projectId!,
                                              ),
                                        tooltip: '프로젝트 여정 영상·사진',
                                        icon: const Icon(
                                          Icons.video_library_outlined,
                                        ),
                                      ),
                                    if (ws.project != null)
                                      OutlinedButton.icon(
                                        onPressed: locked
                                            ? null
                                            : () =>
                                                  openProjectAgent(context, ws),
                                        icon: const Icon(
                                          Icons.forum_outlined,
                                          size: 17,
                                        ),
                                        label: const Text('프로젝트 에이전트'),
                                      ),
                                    if (ws.project != null && onWebQa != null)
                                      OutlinedButton.icon(
                                        onPressed: locked ? null : onWebQa,
                                        icon: const Icon(
                                          Icons.language,
                                          size: 17,
                                        ),
                                        label: const Text('웹 QA'),
                                      ),
                                    if (ws.project != null)
                                      OutlinedButton.icon(
                                        onPressed: locked
                                            ? null
                                            : () =>
                                                  showProjectAndroidInspector(
                                                    context,
                                                    desktop,
                                                  ).then((created) {
                                                    if (created) onReceived();
                                                  }),
                                        icon: const Icon(
                                          Icons.phone_android,
                                          size: 17,
                                        ),
                                        label: const Text('Android 앱 검사'),
                                      ),
                                    if (ws.project != null)
                                      TextButton(
                                        onPressed: locked
                                            ? null
                                            : () => showProjectFiles(
                                                context,
                                                ws,
                                                ws.project!.documents
                                                        .where(
                                                          (q) =>
                                                              q.id ==
                                                              home.selectedLocalQa,
                                                        )
                                                        .firstOrNull ??
                                                    ws.qa,
                                              ),
                                        child: Text(
                                          ws.repository.projectPath(
                                                    ws.projectId!,
                                                  ) ==
                                                  null
                                              ? '기존 내부 저장 · 폴더 연결'
                                              : '프로젝트 파일',
                                        ),
                                      ),
                                    if (ws.project != null)
                                      OutlinedButton(
                                        onPressed: locked
                                            ? null
                                            : () => onCreate(false),
                                        child: const Text('빈 QA 직접 작성'),
                                      ),
                                    if (ws.project?.storyboard != null)
                                      OutlinedButton(
                                        onPressed: locked ? null : onStoryboard,
                                        child: const Text('스토리보드'),
                                      ),
                                    if (ws.project != null)
                                      TextButton(
                                        onPressed: locked
                                            ? null
                                            : () => onOpen(null, null),
                                        child: const Text('모든 프로젝트'),
                                      ),
                                    FilledButton.icon(
                                      icon: const Icon(Icons.add, size: 16),
                                      onPressed: locked
                                          ? null
                                          : ws.project == null
                                          ? () => onCreate(true)
                                          : (onNewSession ?? onStoryboard),
                                      label: Text(
                                        ws.project == null ? '새 프로젝트' : '새 QA',
                                      ),
                                    ),
                                  ],
                                ],
                              );
                              if (compact && bounds.maxHeight < 550) {
                                return SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: actions,
                                );
                              }
                              return actions;
                            },
                          ),
                          if (home.section == 'projects') ...[
                            const SizedBox(height: 6),
                            Builder(
                              builder: (context) {
                                final project = ws.project;
                                final caption = project == null
                                    ? '이 컴퓨터의 프로젝트 ${ws.workspace.projects.length}개'
                                    : (ws.repository.projectPath(project.id) ??
                                          '기존 내부 저장 · 폴더를 연결하면 QA 버전과 작성 지침을 확인할 수 있습니다.');
                                return Tooltip(
                                  message: caption,
                                  child: Text(
                                    caption,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                          const SizedBox(height: 12),
                          TextFormField(
                            key: ValueKey(
                              'home-search-${home.queryResetRevision}',
                            ),
                            initialValue: home.query,
                            onChanged: home.search,
                            decoration: InputDecoration(
                              isDense: true,
                              border: const OutlineInputBorder(),
                              hintText: home.section == 'available'
                                  ? '불러온 목록에서 검색'
                                  : '이름으로 검색',
                              prefixIcon: const Icon(Icons.search, size: 18),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Expanded(
                            child: home.section == 'available'
                                ? _available(context, home)
                                : home.section == 'received'
                                ? _received(context, home)
                                : _local(context, home),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      home.message.isEmpty
                          ? '프로젝트에서 QA를 열거나 서버에서 게시된 QA를 가져오세요.'
                          : home.message,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  if (home.shared.connected)
                    const Text('수신 시 실행하지 않음', style: TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _empty(BuildContext context, String text, [Widget? action]) => Center(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.folder_open_outlined,
            color: Theme.of(context).colorScheme.primary,
            size: 32,
          ),
          const SizedBox(height: 10),
          Text(text, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 12), action],
        ],
      ),
    ),
  );
  Widget _local(BuildContext context, ProjectHomeViewModel home) {
    final ws = home.desktop.workspace,
        disabled = home.busy || home.desktop.busy;
    if (ws.project == null) {
      final projects = ws.workspace.projects
          .where((p) => home.matches(p.name))
          .toList();
      if (projects.isEmpty) {
        return _empty(
          context,
          ws.workspace.projects.isEmpty
              ? '새 프로젝트에서 앱 폴더를 선택하면 QA와 작성 지침을 함께 관리할 수 있습니다.'
              : '검색 결과가 없습니다.',
        );
      }
      return ListView.separated(
        itemCount: projects.length,
        separatorBuilder: (_, _) => const SizedBox(height: 7),
        itemBuilder: (context, index) {
          final p = projects[index];
          final location = ws.repository.projectPath(p.id);
          return ListTile(
            key: Key('home-project-${p.id}'),
            shape: RoundedRectangleBorder(
              borderRadius: WorkbenchStyle.radius,
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            tileColor: Theme.of(context).colorScheme.surface,
            leading: Icon(
              Icons.folder_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
            title: Text(
              p.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              location ?? '기존 내부 저장',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Text(
              'QA ${p.documents.length}개  ›',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            onTap: disabled ? null : () => onOpen(p.id, null),
          );
        },
      );
    }
    final project = ws.project!;
    final docs = project.documents.where((q) => home.matches(q.name)).toList();
    final sessions = project.sessions.reversed
        .where(
          (s) =>
              home.matches(s.title) ||
              home.matches('QA 세션 ${s.number}') ||
              home.matches(agentName(s.profile.provider)),
        )
        .toList();
    final selected = docs
        .where((q) => q.id == home.selectedLocalQa)
        .firstOrNull;
    return WorkbenchMasterDetail(
      primary: docs.isEmpty && sessions.isEmpty
          ? _empty(
              context,
              project.documents.isEmpty && project.sessions.isEmpty
                  ? '아직 QA가 없습니다. 새 QA를 만들거나 서버에서 가져오세요.'
                  : '검색 결과가 없습니다.',
            )
          : ListView.builder(
              itemCount: sessions.length + docs.length,
              itemBuilder: (_, i) {
                if (i >= sessions.length) {
                  return _qaRow(
                    context,
                    home,
                    project,
                    docs[i - sessions.length],
                    disabled,
                  );
                }
                final session = sessions[i];
                return ListTile(
                  key: ValueKey('open-session-${session.id}'),
                  leading: AuthoringAgentIcon(
                    session.profile.provider,
                    size: 34,
                  ),
                  title: Text(
                    session.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      if (session.board != null) 'QA 세션 ${session.number}',
                      agentName(session.profile.provider),
                      session.board == null ? '자료 입력 중' : '스토리보드',
                    ].join(' · '),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: disabled || onSession == null
                      ? null
                      : () => onSession!(session.id),
                );
              },
            ),
      detail: selected == null
          ? null
          : _localDetail(home, ws.project!, selected, disabled),
    );
  }

  Widget _qaRow(
    BuildContext context,
    ProjectHomeViewModel home,
    QaProject p,
    QaDocument q,
    bool disabled,
  ) {
    final r = home.receipt(p.id, q.id);
    return ListTile(
      key: Key('home-qa-${q.id}'),
      selected: home.selectedLocalQa == q.id,
      selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
      selectedColor: Theme.of(context).colorScheme.primary,
      leading: Icon(
        r == null ? Icons.description_outlined : Icons.move_to_inbox_outlined,
        size: 21,
      ),
      title: Text(q.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${r == null ? '로컬 작성' : r.label}  ·  ${_outcome(q.lastRun?.outcome)}\n${_date(q.updatedAt)}',
      ),
      isThreeLine: true,
      trailing: TextButton(
        onPressed: disabled ? null : () => onOpen(p.id, q.id),
        child: const Text('열기'),
      ),
      onTap: disabled ? null : () => home.chooseLocalQa(q.id),
    );
  }

  Widget _localDetail(
    ProjectHomeViewModel home,
    QaProject p,
    QaDocument q,
    bool disabled,
  ) {
    final r = home.receipt(p.id, q.id);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            q.name,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          Text('프로젝트  ${p.name}'),
          const SizedBox(height: 8),
          Text('최근 수정  ${_date(q.updatedAt)}'),
          const SizedBox(height: 8),
          Text('최근 실행  ${_outcome(q.lastRun?.outcome)}'),
          if (q.lastRun case final last?) ...[
            SelectableText('실행 ID  ${last.runId}'),
            SelectableText('보고서  ${last.reportDirectory}'),
          ],
          if (home.desktop.journeys != null)
            Builder(
              builder: (context) => Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () =>
                      showJourneyMedia(context, projectId: p.id, qa: q),
                  icon: const Icon(Icons.perm_media_outlined),
                  label: const Text('영상·사진'),
                ),
              ),
            ),
          const Divider(height: 30),
          if (r != null) ...[
            const Text('받은 원본', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(r.label),
            Text(r.matches(q.source) ? '원본과 같음' : '로컬 수정됨'),
            Text('받은 날짜  ${_date(r.receivedAt)}'),
            if (r.suite != null)
              Text('Suite  ${r.suite!['packageId']} ${r.suite!['version']}'),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('출처 상세'),
              children: [
                SelectableText(
                  '${r.origin}\n서버 프로젝트 ${r.serverProjectId}\n버전 ${r.versionId}\nSHA-256 ${r.hash}',
                ),
              ],
            ),
          ] else
            const Text('이 컴퓨터에서 작성한 QA'),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: disabled ? null : () => onOpen(p.id, q.id),
            child: const Text('작업실에서 열기'),
          ),
        ],
      ),
    );
  }

  Widget _received(BuildContext context, ProjectHomeViewModel home) {
    final values = <({QaProject p, QaDocument q})>[];
    for (final p in home.desktop.workspace.workspace.projects) {
      for (final q in p.documents) {
        if (home.receipt(p.id, q.id) != null &&
            home.matches(
              '${p.name} ${q.name} ${home.receipt(p.id, q.id)!.label}',
            )) {
          values.add((p: p, q: q));
        }
      }
    }
    final selected = values
        .where((v) => v.q.id == home.selectedLocalQa)
        .firstOrNull;
    if (values.isEmpty) {
      return _empty(
        context,
        '가져온 QA가 없습니다.',
        TextButton(
          onPressed: home.busy ? null : () => home.navigate('available'),
          child: const Text('서버에서 받기'),
        ),
      );
    }
    return WorkbenchMasterDetail(
      primary: ListView.builder(
        itemCount: values.length,
        itemBuilder: (_, i) => _qaRow(
          context,
          home,
          values[i].p,
          values[i].q,
          home.busy || home.desktop.busy,
        ),
      ),
      detail: selected == null
          ? null
          : _localDetail(
              home,
              selected.p,
              selected.q,
              home.busy || home.desktop.busy,
            ),
    );
  }

  Widget _available(BuildContext context, ProjectHomeViewModel home) {
    final shared = home.shared;
    if (home.projects.isEmpty) {
      return _empty(
        context,
        '서버에 연결하면 게시된 QA와 Suite를 볼 수 있습니다.',
        FilledButton(
          onPressed: home.busy ? null : () => _connection(context, home),
          child: const Text('서버 연결'),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                key: const Key('home-server-project'),
                initialValue: home.serverProject,
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: '서버 프로젝트',
                  border: OutlineInputBorder(),
                ),
                items: home.projects
                    .map(
                      (p) => DropdownMenuItem<String>(
                        value: p['id'] as String,
                        child: Text(
                          p['name'] as String,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: home.busy
                    ? null
                    : (v) {
                        if (v != null) home.connectProject(v);
                      },
              ),
            ),
            const SizedBox(width: 10),
            TextButton(
              onPressed: home.busy || home.serverProject == null
                  ? null
                  : () => home.connectProject(home.serverProject!),
              child: const Text('새로 고침'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (shared.projectContext != null)
          Text(
            '역할: ${shared.projectContext!.role.value} · 서버 ${shared.projectContext!.engine.engineVersion} / ${shared.projectContext!.engine.contractVersion}',
            key: const Key('home-project-context'),
            style: const TextStyle(fontSize: 12),
          ),
        if (shared.incompatibility != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              shared.incompatibility!,
              key: const Key('home-runtime-compatibility'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
        const Text(
          '게시된 공용 QA입니다. 개인 담당 업무 목록과 다릅니다.',
          style: TextStyle(fontSize: 12, color: Color(0xffbbbbbb)),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: !shared.connected
              ? _empty(context, '서버 프로젝트를 선택하세요.')
              : WorkbenchMasterDetail(
                  primary: ListView(
                    children: [
                      const Text(
                        'QA 버전',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (shared.versions.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('게시된 QA가 없습니다.'),
                        ),
                      for (final v in shared.versions.where(
                        (v) => home.matches(
                          '${v['title']} ${v['packageId']} ${v['version']}',
                        ),
                      ))
                        ListTile(
                          key: Key('home-version-${v['id']}'),
                          dense: true,
                          selected: shared.preview?['id'] == v['id'],
                          selectedTileColor: const Color(0xff414141),
                          title: Text(
                            (v['title'] ?? v['packageId']) as String,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text('버전 ${v['version']}'),
                          onTap: home.busy
                              ? null
                              : () => shared.select(v['id']),
                        ),
                      if (shared.nextCursor != null)
                        TextButton(
                          onPressed: home.busy ? null : shared.more,
                          child: const Text('QA 더 보기'),
                        ),
                      const Divider(height: 24),
                      const Text(
                        '고정한 Suite',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      for (final pin in shared.suitePins)
                        ListTile(
                          dense: true,
                          title: Text(pin['packageId'] as String),
                          subtitle: Text(pin['versionId'] as String),
                          key: Key('home-suite-pin-${pin['versionId']}'),
                          onTap: home.busy
                              ? null
                              : () => shared.openSuitePin(pin),
                        ),
                      if (shared.pinCursor != null)
                        TextButton(
                          onPressed: home.busy
                              ? null
                              : () => shared.loadSuitePins(more: true),
                          child: const Text('고정 Suite 더 보기'),
                        ),
                      if (shared.suitePins.isEmpty)
                        const Text(
                          '고정한 Suite가 없습니다.',
                          style: TextStyle(fontSize: 12),
                        ),
                      const Divider(height: 16),
                      const Text(
                        'Suite',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (shared.suites.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('게시된 Suite가 없습니다.'),
                        ),
                      for (final s in shared.suites.where(
                        (s) => home.matches(
                          '${s['title']} ${s['packageId']} ${s['version']}',
                        ),
                      ))
                        ListTile(
                          dense: true,
                          title: Text(
                            (s['title'] ?? s['packageId']) as String,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text('버전 ${s['version']}'),
                          selected: shared.selectedSuite?['id'] == s['id'],
                          onTap: home.busy
                              ? null
                              : () => shared.selectSuite(s['id']),
                        ),
                      if (shared.suiteCursor != null)
                        TextButton(
                          onPressed: home.busy
                              ? null
                              : () => shared.loadSuites(more: true),
                          child: const Text('Suite 더 보기'),
                        ),
                    ],
                  ),
                  detailLabel: '선택 QA / Suite 받기',
                  detail: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (shared.selectedSuite != null) ...[
                          Text(
                            'Suite ${shared.selectedSuite!['packageId']}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text('버전 ${shared.selectedSuite!['version']}'),
                          TextButton(
                            onPressed:
                                home.busy ||
                                    shared.suitePinned ||
                                    !shared.allows('pinVersions')
                                ? null
                                : shared.pinSelectedSuite,
                            child: Text(
                              shared.suitePinned
                                  ? 'Suite 버전 고정됨'
                                  : 'Suite 버전 고정',
                            ),
                          ),
                          for (final dynamic m
                              in shared.selectedSuite!['cases'] as List)
                            TextButton(
                              onPressed: home.busy || !shared.suitePinned
                                  ? null
                                  : () => shared.selectSuiteCase(
                                      Map<String, dynamic>.from(m as Map),
                                    ),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text('QA ${m['caseId']}'),
                              ),
                            ),
                          const Text(
                            '선택한 case를 개별 수신합니다. 전체 Suite 실행은 사용자 웹에서 요청하세요.',
                            style: TextStyle(fontSize: 12),
                          ),
                          const Divider(height: 24),
                        ],
                        if (shared.preview == null)
                          const Text('목록에서 QA 버전을 선택하세요.')
                        else ...[
                          Text(
                            (shared.preview!['title'] ??
                                    shared.preview!['packageId'])
                                as String,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text('고정 버전  ${shared.preview!['version']}'),
                          const SizedBox(height: 10),
                          const Text(
                            '선택한 프로젝트에 새 로컬 QA로 받습니다. 원본은 보존되며 자동 실행하지 않습니다.',
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            key: const Key('home-receive'),
                            onPressed: home.canReceive
                                ? () => _receive(context, home)
                                : null,
                            child: const Text('프로젝트로 가져오기'),
                          ),
                          if (home.duplicates.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            const Text('이미 가져온 사본'),
                            for (final r in home.duplicates)
                              TextButton(
                                onPressed: home.busy
                                    ? null
                                    : () => onOpen(r.projectId, r.qaId),
                                child: Text(
                                  home.desktop.workspace.workspace.projects
                                      .where((p) => p.id == r.projectId)
                                      .first
                                      .documents
                                      .where((q) => q.id == r.qaId)
                                      .first
                                      .name,
                                ),
                              ),
                          ],
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: const Text('원본 XML 보기'),
                            children: [
                              SelectableText(
                                shared.preview!['xml'] as String,
                                style: const TextStyle(
                                  fontFamily: 'Consolas',
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 12),
                        Text(
                          shared.message,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xffbbbbbb),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Future<void> _receive(BuildContext context, ProjectHomeViewModel home) async {
    final source = home.receiptSource;
    final preview = home.shared.preview;
    if (source == null || preview == null) return;
    final ws = home.desktop.workspace;
    if (ws.workspace.projects.isEmpty) {
      await onCreate(true);
      if (!context.mounted || ws.workspace.projects.isEmpty) return;
    }
    final loaded = await home.refreshReceipts();
    if (!context.mounted || !loaded || source != home.receiptSource) return;
    final localId = ws.newReceiptId();
    final messenger = ScaffoldMessenger.of(context);
    final selection = await showDialog<({String project, String name})>(
      context: context,
      builder: (_) => ReceiveQaDialog(
        home: home,
        source: source,
        localId: localId,
        title: (preview['title'] ?? source.package) as String,
        xml: preview['xml'] as String,
      ),
    );
    if (selection == null || !context.mounted) return;
    final saved = await home.receive(
      selection.project,
      selection.name,
      localId: localId,
      reviewed: source,
    );
    if (saved) {
      if (messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: SelectableText(home.message)));
      }
      onReceived();
    }
  }

  Future<void> _connection(
    BuildContext context,
    ProjectHomeViewModel home,
  ) async {
    final address = TextEditingController(
          text: home.origin.isEmpty ? 'http://127.0.0.1:4319' : home.origin,
        ),
        token = TextEditingController();
    final mode = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('공유 서버 연결'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const Key('home-server-address'),
                  controller: address,
                  decoration: const InputDecoration(labelText: '서버 주소'),
                ),
                const SizedBox(height: 12),
                const Text('조직 로그인을 마치면 접근 가능한 프로젝트를 선택할 수 있습니다.'),
                if (home.auth.identity != null)
                  Text('현재 로그인: ${home.auth.identity!.userId}'),
                ExpansionTile(
                  title: const Text('개발 연결 설정'),
                  children: [
                    TextField(
                      key: const Key('home-local-token'),
                      controller: token,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: '로컬 테스트 토큰 · 저장하지 않음',
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(c, 'local'),
                      child: const Text('로컬 테스트 연결'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (home.auth.identity != null)
            TextButton(
              onPressed: () {
                Navigator.pop(c);
                home.logout();
              },
              child: const Text('로그아웃'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              c,
              home.auth.identity == null ? 'login' : 'session',
            ),
            child: Text(home.auth.identity == null ? '조직 로그인' : '현재 로그인으로 연결'),
          ),
        ],
      ),
    );
    final server = address.text.trim(), credential = token.text.trim();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    address.dispose();
    token.dispose();
    if (mode != null && context.mounted) {
      await home.discover(
        server,
        token: credential,
        organization: mode == 'login',
      );
    }
  }

  String _date(String value) => value.isEmpty
      ? '아직 저장한 수정 없음'
      : value.replaceFirst('T', ' ').split('.').first.replaceAll('Z', '');
  String _outcome(String? value) =>
      WorkbenchStyle.runLabel(value ?? 'not_started');
}
