import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/widgets/item_picker.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import '../../../features/project_workspace/models/workspace.dart';
import '../view_models/desktop_workspace_view_model.dart';
import '../view_models/storyboard_authoring.dart';
import '../view_models/xml_block_workbench_view_model.dart';

/// Review files written by the CLI before they enter workspace state.
class TerminalAuthoringReview extends StatefulWidget {
  const TerminalAuthoringReview({
    super.key,
    required this.desktop,
    required this.blocks,
    required this.author,
    required this.scope,
    required this.request,
    this.document,
    this.sources,
  });
  final DesktopWorkspaceViewModel desktop;
  final XmlBlockWorkbenchViewModel blocks;
  final StoryboardAuthoring author;
  final String scope, request;
  final QaDocument? document;
  final List<StorySource>? sources;
  @override
  State<TerminalAuthoringReview> createState() =>
      _TerminalAuthoringReviewState();
}

class _TerminalAuthoringReviewState extends State<TerminalAuthoringReview> {
  bool busy = false;
  String message = '';
  Future<bool> confirm(
    String title,
    String summary,
    String before,
    String after,
  ) async {
    var tab = 0;
    return await showDialog<bool>(
          context: context,
          builder: (dialog) => StatefulBuilder(
            builder: (context, setDialog) => AlertDialog(
              title: Text(title),
              content: SizedBox(
                width: 740,
                height: 390,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final (i, label) in [
                          '변경 사항',
                          '현재 원문',
                          '제안 원문',
                        ].indexed)
                          ChoiceChip(
                            label: Text(label),
                            selected: tab == i,
                            onSelected: (_) => setDialog(() => tab = i),
                          ),
                      ],
                    ),
                    const Divider(),
                    Expanded(
                      child: SingleChildScrollView(
                        child: SelectableText([summary, before, after][tab]),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: const Text('취소'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: Text(title == 'QA 변경 검토' ? '편집기에 적용' : '스토리보드에 적용'),
                ),
              ],
            ),
          ),
        ) ??
        false;
  }

  Future<void> review({required bool board}) async {
    if (busy) return;
    final vm = widget.desktop,
        author = widget.author,
        doc = widget.document,
        ws = vm.workspace;
    final pid = author.projectId;
    bool current() =>
        mounted &&
        ws.projectId == pid &&
        (board ||
            (doc != null &&
                ws.qaId == doc.id &&
                !vm.busy &&
                !widget.blocks.busy &&
                !widget.blocks.dirty));
    if (!mounted) return;
    if (!current()) {
      setState(() {
        message = !board && widget.blocks.dirty
            ? '편집한 블록을 저장한 뒤 QA 수정 파일을 다시 검토하세요.'
            : vm.busy || widget.blocks.busy
            ? '진행 중인 작업이 끝난 뒤 다시 검토하세요.'
            : '프로젝트 또는 QA가 바뀌었습니다. 현재 편집기에서 터미널을 다시 여세요.';
      });
      return;
    }
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final files = (await ws.repository.agentDraftNames(pid))
          .where((name) => !board || name.toLowerCase().endsWith('.json'))
          .toList();
      if (!mounted || !current()) return;
      if (files.isEmpty) {
        setState(
          () => message = board
              ? 'drafts 폴더에 스토리보드 JSON을 먼저 작성하세요.'
              : 'drafts 폴더에 수정한 QA 파일을 먼저 작성하세요.',
        );
        return;
      }
      final index = await pickListItem(
        context,
        title: board ? '스토리보드 초안 선택' : 'QA 수정 파일 선택',
        labels: files,
        selected: -1,
        searchLabel: '초안 파일 검색',
      );
      if (index == null || !current()) return;
      if (board) {
        final candidate = await author.reviewTerminalBoard(
          files[index],
          sources: widget.sources,
        );
        if (!mounted || !current()) return;
        String outline(Storyboard? b) => b == null
            ? '현재 스토리보드 없음'
            : const JsonEncoder.withIndent('  ').convert({
                'states': [for (final state in b.states) state.toJson()],
                if (b.plan != null) 'projectPlan': b.plan!.toJson(),
              });
        final accepted = await confirm(
          '스토리보드 변경 검토',
          '화면 상태 ${author.board?.states.length ?? 0}개 → ${candidate.board.states.length}개\n여정 ${author.board?.plan?.journeys.length ?? 0}개 → ${candidate.board.plan?.journeys.length ?? 0}개',
          outline(author.board),
          outline(candidate.board),
        );
        if (!accepted || !current()) return;
        await author.applyTerminalBoard(candidate);
        if (mounted) setState(() => message = '스토리보드를 저장했습니다.');
      } else {
        final proposal = await vm.reviewTerminalDraft(files[index]);
        if (!mounted || !current()) return;
        final accepted = await confirm(
          'QA 변경 검토',
          proposal.changes.join('\n'),
          proposal.source,
          proposal.answer.xml,
        );
        if (!accepted || !current()) return;
        if (!vm.applyTerminalDraft(proposal)) {
          throw StateError('문서가 바뀌었습니다. 최신 원문으로 다시 검토하세요.');
        }
        if (widget.blocks.enabled) widget.blocks.setEnabled(false);
        setState(() => message = '편집기에 적용했습니다. 원문을 확인한 뒤 저장하세요.');
      }
    } catch (e) {
      if (mounted) setState(() => message = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(widget.scope, style: Theme.of(context).textTheme.labelLarge),
          if (widget.request.isNotEmpty)
            TextButton.icon(
              icon: const Icon(Icons.copy_outlined, size: 15),
              label: const Text('작업 문맥'),
              onPressed: () async {
                final copy = await showDialog<bool>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: const Text('터미널 작업 문맥'),
                    content: SizedBox(
                      width: 620,
                      child: SingleChildScrollView(
                        child: SelectableText(widget.request),
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog, false),
                        child: const Text('닫기'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(dialog, true),
                        child: const Text('문맥 복사'),
                      ),
                    ],
                  ),
                );
                if (copy != true || !mounted) return;
                await Clipboard.setData(ClipboardData(text: widget.request));
                if (mounted) {
                  setState(() => message = '터미널에 붙여넣고 확인한 뒤 Enter를 누르세요.');
                }
              },
            ),
          if (widget.document != null)
            TextButton(
              onPressed: busy ? null : () => review(board: false),
              child: const Text('QA 수정 파일 검토'),
            ),
          if (widget.document != null && widget.desktop.canUndoAi)
            TextButton(
              onPressed: busy
                  ? null
                  : () {
                      widget.desktop.undoAi();
                      setState(() => message = '이전 편집기 원문을 복원했습니다.');
                    },
              child: const Text('적용 되돌리기'),
            ),
          if (widget.author.board != null || widget.sources?.isNotEmpty == true)
            TextButton(
              onPressed: busy ? null : () => review(board: true),
              child: const Text('스토리보드 파일 검토'),
            ),
        ],
      ),
      if (message.isNotEmpty) SelectableText(message),
    ],
  );
}

Future<void> importLinkedTerminalQa(
  BuildContext context,
  StoryboardAuthoring author, {
  StoryState? row,
  String? journeyName,
  String? kind,
  String? expectedPlatform,
  String? expectedTarget,
  required ValueChanged<String> feedback,
}) async {
  final ws = author.desktop.workspace, project = author.projectId;
  try {
    final files = await ws.repository.agentDraftNames(project);
    if (!context.mounted || ws.projectId != project) return;
    if (files.isEmpty) {
      feedback('drafts 폴더에 작성한 QA XML 또는 JSON이 없습니다.');
      return;
    }
    final i = await pickListItem(
      context,
      title: '작성한 QA 가져오기',
      labels: files,
      selected: -1,
      searchLabel: 'QA 파일 검색',
    );
    if (i == null || !context.mounted || ws.projectId != project) return;
    final name = files[i],
        source = await ws.repository.agentDraftSource(project, name);
    if (!context.mounted || ws.projectId != project) return;
    final accept = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(name),
        content: SizedBox(
          width: 690,
          height: 340,
          child: SingleChildScrollView(child: SelectableText(source)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('검증하고 가져오기'),
          ),
        ],
      ),
    );
    if (accept != true || !context.mounted || ws.projectId != project) return;
    await author.importTerminalQa(
      name,
      row: row,
      journeyName: journeyName,
      kind: kind,
      expectedTarget: expectedTarget,
      expectedPlatform: expectedPlatform,
      expectedSource: source,
    );
    if (context.mounted) feedback('검증한 QA를 이 프로젝트에 저장했습니다.');
  } catch (e) {
    if (context.mounted) feedback(e.toString());
  }
}
