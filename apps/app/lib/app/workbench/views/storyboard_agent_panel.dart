import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../features/project_workspace/models/storyboard.dart';
import '../../../features/project_workspace/models/workspace.dart';
import '../view_models/storyboard_agent_thread.dart';
import '../view_models/storyboard_authoring.dart';
import 'storyboard_agent_fields.dart';
import 'storyboard_details.dart';
import 'storyboard_dialog.dart';

Future<void> showStoryboardAgent(
  BuildContext context,
  StoryboardAuthoring author, {
  StoryState? state,
  QaDocument? document,
}) {
  final row =
      state ??
      (document == null
          ? null
          : author.board?.states
                .where((s) => s.key == document.storyboardStateKey)
                .firstOrNull);
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black26,
    builder: (_) => _AgentPanel(
      StoryboardAgentThread(author, state: row, document: document),
    ),
  );
}

class StoryboardAgentWorkspace extends StatefulWidget {
  const StoryboardAgentWorkspace({
    required this.thread,
    required this.child,
    required this.blocked,
    required this.onBusy,
    super.key,
  });
  final StoryboardAgentThread thread;
  final Widget child;
  final bool blocked;
  final ValueChanged<bool> onBusy;
  @override
  State<StoryboardAgentWorkspace> createState() =>
      _StoryboardAgentWorkspaceState();
}

class _StoryboardAgentWorkspaceState extends State<StoryboardAgentWorkspace> {
  final drafts = <String, String>{};
  bool chat = false, working = false;

  void setWorking(bool value) {
    if (working == value) return;
    setState(() => working = value);
    widget.onBusy(value);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final colors = Theme.of(context).colorScheme;
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final wide = box.maxWidth >= 1120 * scale;
      final panelWidth = (box.maxWidth * .29).clamp(300.0, 418.0);
      final compactEditor = !wide && !chat;
      final tabBar = !wide ? 48.0 * scale.clamp(1.0, 1.5) : 0.0;
      final inputHeight = (78.0 * scale).clamp(
        64.0,
        (box.maxHeight - tabBar).clamp(64.0, 160.0),
      );
      final panel = _AgentPanel(
        widget.thread,
        key: ValueKey(widget.thread.threadId),
        embedded: true,
        composerOnly: compactEditor,
        enabled: !widget.blocked,
        drafts: drafts,
        onBusy: setWorking,
        onShowConversation: wide || chat
            ? null
            : () => setState(() => chat = true),
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: tabBar,
            left: 0,
            right: wide ? panelWidth + 1 : 0,
            bottom: compactEditor ? inputHeight : 0,
            child: Offstage(
              offstage: !wide && chat,
              child: IgnorePointer(
                ignoring: working,
                child: ExcludeFocus(excluding: working, child: widget.child),
              ),
            ),
          ),
          if (wide)
            Positioned(
              right: panelWidth,
              top: 0,
              bottom: 0,
              child: VerticalDivider(width: 1, color: colors.outlineVariant),
            ),
          if (!wide)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: tabBar,
              child: Material(
                color: colors.surfaceContainerLow,
                child: Row(
                  children: [
                    for (final (label, page, icon) in const [
                      ('세션', false, Icons.view_quilt_outlined),
                      ('에이전트', true, Icons.chat_bubble_outline),
                    ])
                      Expanded(
                        child: Semantics(
                          selected: chat == page,
                          child: TextButton.icon(
                            key: ValueKey(
                              page ? 'session-agent-tab' : 'session-board-tab',
                            ),
                            onPressed: () => setState(() => chat = page),
                            style: TextButton.styleFrom(
                              foregroundColor: chat == page
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                            ),
                            icon: Icon(icon, size: 17),
                            label: Text(label),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          Positioned(
            top: wide
                ? 0
                : compactEditor
                ? (box.maxHeight - inputHeight).clamp(tabBar, double.infinity)
                : tabBar,
            right: 0,
            width: wide ? panelWidth : box.maxWidth,
            bottom: 0,
            child: panel,
          ),
        ],
      );
    },
  );
}

class _AgentPanel extends StatefulWidget {
  const _AgentPanel(
    this.thread, {
    this.embedded = false,
    this.composerOnly = false,
    this.enabled = true,
    this.drafts,
    this.onBusy,
    this.onShowConversation,
    super.key,
  });
  final StoryboardAgentThread thread;
  final bool embedded, composerOnly, enabled;
  final Map<String, String>? drafts;
  final ValueChanged<bool>? onBusy;
  final VoidCallback? onShowConversation;
  @override
  State<_AgentPanel> createState() => _AgentPanelState();
}

class _AgentPanelState extends State<_AgentPanel> {
  final input = TextEditingController(), scroll = ScrollController();
  final turns = <StoryboardAgentTurn>[];
  String status = '', error = '', pending = '', notice = '';
  StoryboardAgentThread? operation;

  bool canceled = false;
  bool get active => mounted && !canceled;
  bool get busy => status.isNotEmpty;
  late final StoryboardAgentThread thread = widget.thread;
  void cacheDraft() {
    final drafts = widget.drafts;
    if (drafts == null) return;
    if (input.text.isEmpty) {
      drafts.remove(thread.threadId);
    } else {
      drafts[thread.threadId] = input.text;
    }
  }

  @override
  void initState() {
    super.initState();
    input.text = widget.drafts?[thread.threadId] ?? '';
    input.addListener(cacheDraft);
    status = '대화 불러오는 중';
    load();
  }

  Future<void> load() async {
    try {
      final history = await thread.history();
      if (mounted) setState(() => turns.addAll(history));
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => status = '');
    }
    toEnd();
  }

  @override
  void dispose() {
    canceled = true;
    final owned = operation;
    if (owned != null) unawaited(owned.cancel().catchError((Object _) {}));
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && scroll.hasClients) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
    }
  });
  Future<void> send() async {
    final text = input.text.trim();
    if (busy || !widget.enabled || text.isEmpty) return;
    widget.onShowConversation?.call();
    widget.onBusy?.call(true);
    operation = thread;
    setState(() {
      notice = '';
      status = '답변 작성 중';
      error = '';
      canceled = false;
      pending = text;
    });
    toEnd();
    try {
      final turn = await thread.ask(text, () => active);
      if (active) {
        setState(() {
          turns.add(turn);
          input.clear();
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = canceled ? '요청을 중단했습니다.' : '$e');
    } finally {
      operation = null;
      if (mounted) {
        widget.onBusy?.call(false);
        setState(() {
          status = '';
          pending = '';
        });
      }
      toEnd();
    }
  }

  Future<void> stop() async {
    if (canceled) return;
    setState(() => canceled = true);
    try {
      await operation?.cancel();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> useRequest(String request) async {
    if (busy || !widget.enabled) return;
    final rows = thread.author.board?.states;
    if (rows == null || rows.isEmpty) return;
    final row =
        thread.state ??
        await showStoryboardDetails<StoryState>(
          context,
          title: '추가 QA를 작성할 행',
          builder: (dialogContext) => Column(
            children: [
              for (final state in rows)
                StoryboardDetailTile(
                  icon: Icons.account_tree_outlined,
                  title: '${state.screen} · ${state.state}',
                  subtitle: state.transition,
                  onTap: () => Navigator.pop(dialogContext, state),
                ),
            ],
          ),
        );
    if (!mounted || row == null) return;
    final key = row.key;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StoryboardDialog(
        thread.author,
        stateKey: key,
        initialRequest: request,
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> propose(String request) async {
    if (busy || !widget.enabled) return;
    final targets = thread.linkedDocuments;
    if (targets.isEmpty) return;
    final target = targets.length == 1
        ? targets.single
        : await showStoryboardDetails<QaDocument>(
            context,
            title: '수정할 QA',
            builder: (dialogContext) => Column(
              children: [
                for (final qa in targets)
                  StoryboardDetailTile(
                    icon: Icons.description_outlined,
                    title: qa.name,
                    onTap: () => Navigator.pop(dialogContext, qa),
                  ),
              ],
            ),
          );
    if (!mounted || target == null) return;
    final reviewer = target.id == thread.document?.id
        ? thread
        : StoryboardAgentThread(
            thread.author,
            state: thread.state,
            document: target,
          );
    final saveToProject = widget.embedded || thread.document == null;
    widget.onBusy?.call(true);
    operation = reviewer;
    setState(() {
      status = 'XML 수정안 검증 중';
      notice = '';
      error = '';
      canceled = false;
    });
    try {
      final proposal = await reviewer.proposeEdit(
        request,
        () => active,
        savedTarget: saveToProject,
      );
      if (!mounted || canceled) return;
      final accept = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('QA XML 수정안 검토'),
          content: SizedBox(
            width: 640,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(
                  target.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                SelectableText(proposal.answer.summary),
                for (final change in proposal.changes) Text(change),
                const Divider(),
                SelectableText(
                  proposal.answer.xml,
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(saveToProject ? '프로젝트에 적용하고 저장' : '편집기에 적용'),
            ),
          ],
        ),
      );
      if (accept == true && active) {
        if (saveToProject) {
          await reviewer.applyToProject(proposal);
          if (mounted) setState(() => notice = '${target.name} 수정안을 저장했습니다.');
        } else {
          reviewer.apply(proposal);
          if (mounted) Navigator.pop(context);
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = canceled ? '요청을 중단했습니다.' : '$e');
    } finally {
      operation = null;
      if (mounted) {
        widget.onBusy?.call(false);
        setState(() => status = '');
        toEnd();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final name = thread.provider == 'claude' ? 'Claude Code' : 'Codex';
    final wide = MediaQuery.sizeOf(context).width >= 920;
    final session = thread.author.session;
    final contextLabel = [
      if (session != null) 'QA 세션 ${session.number}',
      if (thread.state != null ||
          session == null ||
          session.title != 'QA 세션 ${session.number}')
        thread.title,
      if (thread.model.isNotEmpty) thread.model,
    ].join(' · ');
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: widget.composerOnly ? MainAxisSize.min : MainAxisSize.max,
      children: [
        if (!widget.composerOnly) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
            child: Row(
              children: [
                AuthoringAgentIcon(thread.provider, size: 29),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$name · QA 에이전트',
                        style: theme.textTheme.titleSmall,
                      ),
                      Tooltip(
                        message: contextLabel,
                        child: Text(
                          contextLabel,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!widget.embedded)
                  IconButton(
                    tooltip: '닫기',
                    onPressed: busy ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ColoredBox(
              color: colors.surfaceContainerLowest,
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.all(16),
                children: [
                  if (turns.isEmpty && !busy && error.isEmpty)
                    Text(
                      thread.author.board == null
                          ? '현재 프로젝트의 QA나 준비할 자료에 대해 질문하세요.'
                          : '현재 단계의 기대 결과를 묻거나, 추가할 검증과 바꿀 내용을 요청하세요.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  for (final turn in turns) ...[
                    Align(
                      alignment: Alignment.centerRight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.primaryContainer.withValues(alpha: .45),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          child: SelectableText(
                            turn.request,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      name,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.primary,
                      ),
                    ),
                    SelectableText(turn.reply),
                    if (turn.qaRequest.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      SelectableText(
                        turn.qaRequest,
                        style: theme.textTheme.bodySmall,
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (thread.editing ||
                              thread.linkedDocuments.isNotEmpty)
                            TextButton.icon(
                              onPressed: busy
                                  ? null
                                  : () => propose(turn.qaRequest),
                              icon: const Icon(
                                Icons.difference_outlined,
                                size: 16,
                              ),
                              label: Text(
                                thread.editing
                                    ? '현재 XML 수정안 검토'
                                    : '저장된 QA 수정안 검토',
                              ),
                            ),
                          if (thread.author.board != null)
                            TextButton.icon(
                              onPressed: busy || !widget.enabled
                                  ? null
                                  : () => useRequest(turn.qaRequest),
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text('새 QA 작성에 사용'),
                            ),
                        ],
                      ),
                    ],
                    const Divider(height: 30),
                  ],
                  if (pending.isNotEmpty) SelectableText(pending),
                  if (notice.isNotEmpty) SelectableText(notice),
                  if (busy) Text(status, style: theme.textTheme.labelMedium),
                  if (error.isNotEmpty)
                    SelectableText(
                      error,
                      style: TextStyle(color: colors.error),
                    ),
                ],
              ),
            ),
          ),
        ],
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(
                      LogicalKeyboardKey.enter,
                      control: true,
                    ): send,
                  },
                  child: TextField(
                    key: const ValueKey('story-agent-input'),
                    controller: input,
                    readOnly: busy || !widget.enabled,
                    autofocus: !widget.embedded,
                    minLines: 1,
                    maxLines: widget.composerOnly ? 1 : 3,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: widget.composerOnly ? '$name에게 요청' : '추가 요청',
                      hintText: widget.enabled
                          ? '질문 또는 QA 변경 요청'
                          : '진행 중인 작업을 기다려 주세요',
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (busy)
                IconButton(
                  tooltip: '요청 중단',
                  onPressed: canceled || status == '대화 불러오는 중' ? null : stop,
                  icon: const Icon(Icons.stop_circle_outlined),
                )
              else
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: input,
                  builder: (_, value, _) => IconButton.filled(
                    tooltip: '요청 보내기',
                    onPressed: !widget.enabled || value.text.trim().isEmpty
                        ? null
                        : send,
                    icon: const Icon(Icons.arrow_upward),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    if (widget.embedded) return Material(color: colors.surface, child: content);
    return PopScope(
      canPop: !busy,
      child: Dialog(
        alignment: wide ? Alignment.centerRight : Alignment.center,
        insetPadding: wide
            ? const EdgeInsets.fromLTRB(16, 12, 12, 12)
            : const EdgeInsets.all(8),
        child: SizedBox(
          width: wide ? 500 : double.maxFinite,
          height: double.maxFinite,
          child: content,
        ),
      ),
    );
  }
}
