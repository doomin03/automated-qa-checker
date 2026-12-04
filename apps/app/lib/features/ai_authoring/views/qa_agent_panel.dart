import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/ai_request.dart';
import '../services/qa_editor_conversation.dart';
import '../view_models/ai_authoring_view_model.dart';

class QaAgentPanel extends StatefulWidget {
  const QaAgentPanel({
    super.key,
    required this.model,
    required this.projectId,
    required this.qaId,
    required this.projectName,
    required this.qaName,
    required this.sessions,
    required this.selectedNode,
    required this.onSend,
    required this.onApply,
    this.onUndo,
    this.enabled = true,
    this.provider,
    this.modelId,
    this.resolveSettings,
  });
  final AiAuthoringViewModel model;
  final String projectId, qaId, projectName, qaName;
  final Directory sessions;
  final String? selectedNode;
  final Future<void> Function() onSend;
  final bool Function() onApply;
  final VoidCallback? onUndo;
  final bool enabled;
  final String? provider, modelId;
  final Future<AiSettings> Function(String, String)? resolveSettings;

  @override
  State<QaAgentPanel> createState() => _QaAgentPanelState();
}

class _QaAgentPanelState extends State<QaAgentPanel> {
  final composer = TextEditingController();
  final scroll = ScrollController();
  final focus = FocusNode();
  String? threadKey;
  int seenTurns = 0;
  @override
  void initState() {
    super.initState();
    composer.addListener(_typing);
    _bind();
  }

  @override
  void didUpdateWidget(covariant QaAgentPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.model, widget.model)) threadKey = null;
    _bind();
  }

  void _typing() {
    if (mounted) setState(() {});
  }

  void _bind() {
    final settings = widget.model.settings;
    final provider = widget.provider ?? settings.provider;
    final modelId =
        widget.modelId ??
        (provider == settings.provider ? settings.profile.model : '');
    final t = QaEditorConversation(
      widget.sessions,
      widget.projectId,
      widget.qaId,
      widget.projectName,
      widget.qaName,
      provider,
      modelId,
    );
    final key = '${widget.sessions.path}/${t.id}';
    if (threadKey == key) return;
    threadKey = key;
    composer.clear();
    seenTurns = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && threadKey == key) {
        unawaited(widget.model.openConversation(t));
      }
    });
  }

  bool get ready =>
      widget.enabled &&
      !widget.model.busy &&
      !widget.model.sendingMessage &&
      !widget.model.loadingConversation &&
      widget.model.conversation != null &&
      threadKey ==
          '${widget.model.conversation!.sessions.path}/${widget.model.conversation!.id}';
  Future<void> send({String? text, QaEditorTurn? restore}) async {
    final value = (text ?? composer.text).trim();
    if (!ready || value.isEmpty) return;
    if (widget.selectedNode == null && widget.model.scope != AiScope.whole) {
      widget.model.setScope(AiScope.whole);
    }
    if (text == null) composer.clear();
    await widget.model.sendMessage(
      value,
      widget.onSend,
      restore: restore,
      resolveSettings: widget.resolveSettings,
    );
    if (!mounted) return;
    focus.requestFocus();
    _toLast();
  }

  void _toLast() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && scroll.hasClients) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
    }
  });
  @override
  void dispose() {
    composer.removeListener(_typing);
    composer.dispose();
    scroll.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> review(QaEditorTurn turn) async {
    final vm = widget.model;
    if (vm.reviewTurn?.id != turn.id ||
        vm.proposal == null ||
        vm.status != 'review') {
      await send(text: turn.request, restore: turn);
    }
    if (!mounted ||
        vm.reviewTurn?.id != turn.id ||
        vm.proposal == null ||
        vm.status != 'review') {
      return;
    }
    final proposal = vm.proposal!;
    var acknowledged = vm.scope == AiScope.whole;
    var tab = 0;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) {
          final screen = MediaQuery.sizeOf(context);
          return AlertDialog(
            title: const Text('QA 변경 검토'),
            content: SizedBox(
              width: math.min(740, screen.width * .78).toDouble(),
              height: math.min(480, screen.height * .55).toDouble(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    proposal.answer.summary,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 4,
                    children: [
                      for (final (i, label) in [
                        '변경 사항',
                        '현재 원문',
                        '제안 XML',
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
                      child: SelectableText(switch (tab) {
                        1 => proposal.source,
                        2 => proposal.answer.xml,
                        _ => proposal.changes.join('\n'),
                      }),
                    ),
                  ),
                  if (vm.scope != AiScope.whole)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('선택 블록 이외의 변경도 확인했습니다.'),
                      value: acknowledged,
                      onChanged: (v) =>
                          setDialog(() => acknowledged = v == true),
                    ),
                  if (vm.conversationError != null)
                    Text(
                      vm.conversationError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('돌아가기'),
              ),
              TextButton(
                onPressed: () async {
                  await vm.resolveMessageProposal(
                    widget.onApply,
                    accept: false,
                    expectedTurn: turn.id,
                  );
                  if (context.mounted) Navigator.pop(context);
                },
                child: const Text('제안 버리기'),
              ),
              FilledButton(
                key: const Key('qa-agent-apply'),
                onPressed: !acknowledged
                    ? null
                    : () async {
                        await vm.resolveMessageProposal(
                          widget.onApply,
                          accept: true,
                          expectedTurn: turn.id,
                        );
                        if (context.mounted && vm.reviewTurn?.id != turn.id) {
                          Navigator.pop(context);
                        } else if (context.mounted) {
                          setDialog(() {});
                        }
                      },
                child: const Text('편집기에 적용'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget turnCard(QaEditorTurn turn) {
    final theme = Theme.of(context);
    final state = turn.status;
    final label = switch (state) {
      'applied' => '편집기에 적용됨',
      'undone' => '적용을 되돌림',
      'dismissed' => '버린 제안',
      'cancelled' => '중단됨',
      'stale' => '이전 편집본',
      'failed' => '요청 실패',
      'pending' => widget.model.sendingMessage ? '응답 대기 중' : '응답이 끝나지 않았습니다',
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: const EdgeInsets.all(9),
                child: SelectableText(turn.request),
              ),
            ),
          ),
          const SizedBox(height: 7),
          if (turn.reply.isNotEmpty) SelectableText(turn.reply),
          if (label != null) Text(label, style: theme.textTheme.labelSmall),
          if (state == 'proposal')
            OutlinedButton.icon(
              key: ValueKey('review-${turn.id}'),
              onPressed: ready ? () => review(turn) : null,
              icon: const Icon(Icons.difference_outlined, size: 16),
              label: const Text('변경 검토'),
            ),
          if ({'failed', 'stale', 'cancelled'}.contains(state) ||
              state == 'pending' && !widget.model.sendingMessage)
            TextButton(
              onPressed: ready ? () => send(text: turn.request) : null,
              child: const Text('다시 요청'),
            ),
          if (state == 'applied' &&
              widget.onUndo != null &&
              turn.id ==
                  widget.model.turns
                      .where((t) => t.status == 'applied')
                      .lastOrNull
                      ?.id)
            TextButton(
              onPressed: () => widget.model.undoMessage(turn, widget.onUndo!),
              child: const Text('적용 되돌리기'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final vm = widget.model;
      final thread = vm.conversation;
      final valid =
          thread != null && threadKey == '${thread.sessions.path}/${thread.id}';
      final turns = valid ? vm.turns : <QaEditorTurn>[];
      if (turns.length != seenTurns) {
        seenTurns = turns.length;
        _toLast();
      }
      final progress = switch (vm.status) {
        'validating' => 'QA 정의 검증 중',
        'generating' => '에이전트 응답 작성 중',
        'cancelling' => '요청 중단 중',
        _ => '응답 준비 중',
      };
      final content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 10, 6),
            child: Row(
              children: [
                const Icon(Icons.forum_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.qaName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                Text(
                  (widget.provider ?? vm.settings.provider) == 'claude'
                      ? 'Claude'
                      : 'Codex',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: vm.loadingConversation || !valid
                ? const Center(child: Text('대화 불러오는 중…'))
                : ListView(
                    controller: scroll,
                    children: [
                      if (turns.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            '이 QA에 대해 질문하거나 변경할 내용을 입력하세요.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      for (final turn in turns) turnCard(turn),
                    ],
                  ),
          ),
          if (valid && vm.conversationError != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SelectableText(
                vm.conversationError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (valid && (vm.busy || vm.sendingMessage))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  const SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 7),
                  Expanded(child: Text(progress)),
                  if (vm.busy && vm.status != 'cancelling')
                    TextButton(onPressed: vm.cancel, child: const Text('중단')),
                ],
              ),
            ),
          if (widget.selectedNode != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: PopupMenuButton<AiScope>(
                  enabled: ready,
                  tooltip: '요청 범위',
                  initialValue: vm.scope,
                  onSelected: vm.setScope,
                  itemBuilder: (_) => [
                    for (final s in AiScope.values)
                      PopupMenuItem(value: s, child: Text(s.label)),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Text(
                      '${vm.scope.label} · ${widget.selectedNode}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Focus(
              onKeyEvent: (node, event) {
                if (event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.enter &&
                    !HardwareKeyboard.instance.isShiftPressed &&
                    !(composer.value.composing.isValid &&
                        !composer.value.composing.isCollapsed) &&
                    ready) {
                  unawaited(send());
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: TextField(
                key: const Key('ai-request'),
                controller: composer,
                focusNode: focus,
                minLines: 1,
                maxLines: 4,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  hintText: 'QA에 질문하거나 수정 요청',
                  suffixIcon: IconButton(
                    key: const Key('ai-generate'),
                    tooltip: '메시지 보내기',
                    onPressed: ready && composer.text.trim().isNotEmpty
                        ? send
                        : null,
                    icon: const Icon(Icons.arrow_upward),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
      return LayoutBuilder(
        builder: (context, size) => size.hasBoundedHeight
            ? content
            : SizedBox(height: 520, child: content),
      );
    },
  );
}
