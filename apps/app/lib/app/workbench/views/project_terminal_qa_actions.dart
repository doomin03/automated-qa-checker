import 'package:flutter/material.dart';

import '../../../features/interactive_terminal/view_models/project_agent_terminal_model.dart';
import '../view_models/desktop_workspace_view_model.dart';
import '../view_models/xml_block_workbench_view_model.dart';
import 'workbench_style.dart';
import '../../../features/run_review/views/journey_media_dialog.dart';

class ProjectTerminalQaActions extends StatefulWidget {
  const ProjectTerminalQaActions({
    super.key,
    required this.desktop,
    required this.blocks,
    required this.session,
    required this.projectId,
    required this.importDraft,
  });
  final DesktopWorkspaceViewModel desktop;
  final XmlBlockWorkbenchViewModel blocks;
  final ProjectAgentTerminalModel session;
  final String projectId;
  final Future<void> Function(BuildContext, ValueChanged<String>) importDraft;
  @override
  State<ProjectTerminalQaActions> createState() =>
      _ProjectTerminalQaActionsState();
}

class _ProjectTerminalQaActionsState extends State<ProjectTerminalQaActions> {
  bool importing = false, executing = false;
  String? note, noteFor;
  DesktopWorkspaceViewModel get vm => widget.desktop;
  XmlBlockWorkbenchViewModel get blocks => widget.blocks;
  bool get sameProject =>
      vm.workspace.projectId == widget.projectId &&
      vm.workspace.repository.projectPath(widget.projectId) ==
          widget.session.projectRoot;
  bool get ready =>
      sameProject &&
      !vm.busy &&
      !blocks.busy &&
      !vm.dirty &&
      !blocks.dirty &&
      !widget.session.busy &&
      !widget.session.service.cleanupUnknown &&
      !(widget.session.service.active && !widget.session.running);
  void tell(String message) {
    if (mounted) {
      setState(() {
        note = message;
        noteFor = vm.workspace.qaId;
      });
    }
  }

  Future<void> chooseDraft() async {
    if (!ready || importing || executing) return;
    setState(() {
      importing = true;
      note = null;
    });
    try {
      await widget.importDraft(context, tell);
    } catch (error) {
      tell('가져오기 오류 · $error');
    } finally {
      if (mounted) setState(() => importing = false);
    }
  }

  Future<void> run() async {
    if (!ready || importing || executing || vm.workspace.qa == null) return;
    final before = vm.stamp;
    final savedSource = vm.workspace.qa!.source;
    final compositionRevision = blocks.revision;
    final mode = blocks.enabled;
    setState(() {
      executing = true;
      note = null;
    });
    try {
      await blocks.validateDocument();
      if (!mounted ||
          !sameProject ||
          vm.stamp.qaId != before.qaId ||
          vm.stamp.selection != before.selection) {
        return;
      }
      if (!ready ||
          vm.workspace.qa?.source != savedSource ||
          (!mode && vm.stamp.document != before.document) ||
          vm.stamp.settings != before.settings ||
          blocks.revision != compositionRevision ||
          blocks.enabled != mode ||
          !blocks.canExecuteDocument) {
        tell(
          '실행 차단 · ${blocks.error ?? vm.work.run.error ?? (vm.dirty || blocks.dirty ? '변경을 저장한 뒤 다시 실행하세요.' : '현재 문서와 실행 설정을 확인하세요.')}',
        );
        return;
      }
      await blocks.executeDocument();
      if (mounted && sameProject && vm.workspace.qaId == before.qaId) {
        final result = vm.work.run;
        final runId = result.result?['runId'];
        final reason =
            runId != null &&
                vm.workspace.qa?.lastRun?.runId != runId &&
                vm.workspace.error != null
            ? '프로젝트 실행 기록 저장 실패 · ${vm.workspace.error}'
            : result.error;
        tell(
          reason == null
              ? WorkbenchStyle.runLabel(result.status)
              : '${WorkbenchStyle.runLabel(result.status)} · $reason',
        );
      }
    } catch (error) {
      if (mounted && sameProject && vm.workspace.qaId == before.qaId) {
        tell('실행 차단 · $error');
      }
    } finally {
      if (mounted) setState(() => executing = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([vm, blocks, widget.session]),
    builder: (context, _) {
      final qa = vm.workspace.qa;
      final canAct = ready && !importing && !executing;
      final selected = sameProject
          ? qa?.name ?? '선택된 QA 없음'
          : '다른 프로젝트가 열려 있습니다.';
      final ownsRun =
          qa != null &&
          vm.resultOwner ==
              '${vm.workspace.project?.name} / ${qa.name} (${qa.id})';
      final last = qa?.lastRun?.outcome;
      final label = !sameProject
          ? null
          : executing || (ownsRun && vm.work.run.running)
          ? WorkbenchStyle.runLabel(vm.work.run.status)
          : importing
          ? '초안 가져오는 중'
          : vm.dirty || blocks.dirty
          ? '실행하려면 변경을 저장하세요.'
          : note != null && noteFor == qa?.id
          ? note
          : last != null
          ? '최근 실행 · ${WorkbenchStyle.runLabel(last)}'
          : null;
      final colors = Theme.of(context).colorScheme;
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          color: colors.surfaceContainer,
          border: Border.all(color: colors.outlineVariant),
          borderRadius: WorkbenchStyle.radius,
        ),
        child: LayoutBuilder(
          builder: (context, bounds) {
            final heading = Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    selected,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                  if (label != null)
                    Tooltip(
                      message: label,
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
            );
            final actions = Wrap(
              spacing: 4,
              alignment: WrapAlignment.end,
              children: [
                if (vm.journeys != null && sameProject && qa != null)
                  IconButton(
                    onPressed: () => showJourneyMedia(
                      context,
                      projectId: widget.projectId,
                      qa: qa,
                    ),
                    tooltip: '영상·사진',
                    icon: const Icon(Icons.perm_media_outlined, size: 18),
                  ),
                TextButton(
                  onPressed: canAct ? chooseDraft : null,
                  child: const Text('작성한 QA 가져오기'),
                ),
                FilledButton.tonalIcon(
                  key: const Key('project-agent-run-qa'),
                  onPressed: canAct && qa != null ? run : null,
                  icon: const Icon(Icons.play_arrow_rounded, size: 16),
                  label: const Text('검증·실행'),
                ),
              ],
            );
            return bounds.maxWidth < 560
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [heading, actions],
                  )
                : Row(
                    children: [
                      Expanded(child: heading),
                      actions,
                    ],
                  );
          },
        ),
      );
    },
  );
}
