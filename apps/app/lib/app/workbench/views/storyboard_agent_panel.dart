import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../features/project_workspace/models/storyboard.dart';
import '../../../features/project_workspace/models/workspace.dart';
import '../view_models/storyboard_agent_thread.dart';
import '../view_models/storyboard_authoring.dart';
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

class _AgentPanel extends StatefulWidget {
  const _AgentPanel(this.thread);
  final StoryboardAgentThread thread;
  @override
  State<_AgentPanel> createState() => _AgentPanelState();
}

class _AgentPanelState extends State<_AgentPanel> {
  final input = TextEditingController(), scroll = ScrollController();
  final turns = <StoryboardAgentTurn>[];
  String status = '', error = '', pending = '';
  bool canceled = false;
  bool get active => mounted && !canceled;
  bool get busy => status.isNotEmpty;
  StoryboardAgentThread get thread => widget.thread;

  @override
  void initState() {
    super.initState();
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
    if (busy || text.isEmpty) return;
    setState(() {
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
      if (mounted) {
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
      await thread.cancel();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> useRequest(String request) async {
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
    if (busy) return;
    setState(() {
      status = 'XML 수정안 검증 중';
      error = '';
      canceled = false;
    });
    try {
      final proposal = await thread.proposeEdit(request, () => active);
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
              child: const Text('편집기에 적용'),
            ),
          ],
        ),
      );
      if (accept == true && active) {
        thread.apply(proposal);
        if (mounted) Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) setState(() => error = canceled ? '요청을 중단했습니다.' : '$e');
    } finally {
      if (mounted) setState(() => status = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final name = thread.provider == 'claude' ? 'Claude Code' : 'Codex';
    final wide = MediaQuery.sizeOf(context).width >= 920;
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 8, 12),
                child: Row(
                  children: [
                    const Icon(Icons.chat_bubble_outline, size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$name · QA 에이전트',
                            style: theme.textTheme.titleMedium,
                          ),
                          Text(
                            [
                              thread.title,
                              if (thread.model.isNotEmpty) thread.model,
                            ].join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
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
                          '이 QA에 추가할 검증이나 변경할 내용을 입력하세요.',
                          style: theme.textTheme.bodyMedium,
                        ),
                      for (final turn in turns) ...[
                        Text('요청', style: theme.textTheme.labelSmall),
                        SelectableText(turn.request),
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
                              if (thread.editing)
                                TextButton.icon(
                                  onPressed: busy
                                      ? null
                                      : () => propose(turn.qaRequest),
                                  icon: const Icon(
                                    Icons.difference_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('현재 XML 수정안 검토'),
                                ),
                              if (thread.author.board != null)
                                TextButton.icon(
                                  onPressed: busy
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
                      if (busy)
                        Text(status, style: theme.textTheme.labelMedium),
                      if (error.isNotEmpty)
                        SelectableText(
                          error,
                          style: TextStyle(color: colors.error),
                        ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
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
                          readOnly: busy,
                          autofocus: true,
                          minLines: 1,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: '추가 요청',
                            hintText: '검토하거나 추가할 QA를 입력하세요',
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (busy)
                      IconButton(
                        tooltip: '요청 중단',
                        onPressed: canceled || status == '대화 불러오는 중'
                            ? null
                            : stop,
                        icon: const Icon(Icons.stop_circle_outlined),
                      )
                    else
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: input,
                        builder: (_, value, _) => IconButton.filled(
                          tooltip: '요청 보내기',
                          onPressed: value.text.trim().isEmpty ? null : send,
                          icon: const Icon(Icons.arrow_upward),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
