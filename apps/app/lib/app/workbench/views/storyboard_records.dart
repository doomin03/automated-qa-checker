import 'package:flutter/material.dart';

import '../../../features/project_workspace/models/storyboard.dart';
import '../view_models/storyboard_authoring.dart';

Future<void> showStoryboardRecords(
  BuildContext context,
  StoryboardAuthoring authoring, {
  StoryState? state,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _RecordsDialog(authoring: authoring, block: state),
);

class _RecordsDialog extends StatefulWidget {
  const _RecordsDialog({required this.authoring, this.block});
  final StoryboardAuthoring authoring;
  final StoryState? block;

  @override
  State<_RecordsDialog> createState() => _RecordsDialogState();
}

class _RecordsDialogState extends State<_RecordsDialog> {
  final note = TextEditingController();
  final search = TextEditingController();
  String? error;
  StorySource? source;
  bool writing = false, busy = false;

  @override
  void dispose() {
    search.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy || note.text.trim().isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.authoring.addPlanningNote(
        note.text,
        () => mounted,
        state: widget.block,
        source: source,
      );
      if (!mounted) return;
      note.clear();
      search.clear();
      setState(() {
        writing = false;
        source = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> selectSource(List<StorySource> sources) async {
    final result = await showDialog<StorySource>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('근거 자료 선택'),
        children: [
          for (final item in sources)
            ListTile(
              selected: item == source,
              title: Text(item.reference),
              onTap: () => Navigator.pop(context, item),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
        ],
      ),
    );
    if (mounted && result != null) setState(() => source = result);
  }

  @override
  Widget build(BuildContext context) {
    final board = widget.authoring.board!;
    final block = widget.block;
    final keys = board.states.map((s) => s.key).toSet();
    final entries = board.records.reversed
        .where((r) => block == null || r.stateKey == block.key)
        .toList();
    final query = search.text.trim().toLowerCase();
    final visible = query.isEmpty
        ? entries
        : entries
              .where(
                (entry) =>
                    [
                      entry.text,
                      entry.kind.label,
                      entry.screen,
                      entry.state,
                      entry.reference,
                    ].whereType<String>().any(
                      (text) => text.toLowerCase().contains(query),
                    ),
              )
              .toList();
    final theme = Theme.of(context);
    return PopScope(
      canPop: !busy,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600, maxHeight: 580),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        block != null
                            ? '블록 기획 기록'
                            : widget.authoring.sessionId == null
                            ? '프로젝트 기획 기록'
                            : '세션 기획 기록',
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      onPressed: busy
                          ? null
                          : () => Navigator.of(context).pop(),
                      tooltip: '닫기',
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                if (block != null)
                  Text(
                    '${block.screen} · ${block.state}',
                    style: theme.textTheme.bodyMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (!writing && entries.length > 1) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: '기록 ${entries.length}개에서 검색',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '검색 지우기',
                              icon: const Icon(Icons.clear),
                              onPressed: () => setState(search.clear),
                            ),
                    ),
                  ),
                ],
                const Divider(height: 24),
                Flexible(
                  child: writing
                      ? SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextField(
                                controller: note,
                                autofocus: true,
                                enabled: !busy,
                                minLines: 3,
                                maxLines: 7,
                                maxLength: 2000,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: '기획 결정',
                                  hintText: '결정한 내용과 이유를 남기세요.',
                                  alignLabelWithHint: true,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 8),
                              if (source != null)
                                SelectableText(source!.reference),
                              Wrap(
                                spacing: 8,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: busy || board.sources.isEmpty
                                        ? null
                                        : () => selectSource(board.sources),
                                    icon: const Icon(Icons.attach_file),
                                    label: Text(
                                      source == null ? '근거 자료 선택' : '근거 자료 변경',
                                    ),
                                  ),
                                  if (source != null)
                                    TextButton(
                                      onPressed: busy
                                          ? null
                                          : () => setState(() => source = null),
                                      child: const Text('자료 연결 해제'),
                                    ),
                                ],
                              ),
                              if (error != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: SelectableText(
                                    error!,
                                    style: TextStyle(
                                      color: theme.colorScheme.error,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        )
                      : (visible.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                child: Text(
                                  entries.isEmpty
                                      ? '아직 기획 기록이 없습니다.'
                                      : '검색어와 일치하는 기록이 없습니다.',
                                ),
                              )
                            : ListView.separated(
                                shrinkWrap: true,
                                itemCount: visible.length,
                                separatorBuilder: (_, _) =>
                                    const Divider(height: 22),
                                itemBuilder: (context, i) => _RecordRow(
                                  entry: visible[i],
                                  archived:
                                      visible[i].stateKey != null &&
                                      !keys.contains(visible[i].stateKey),
                                ),
                              )),
                ),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (writing)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                writing = false;
                                error = null;
                                note.clear();
                                source = null;
                              }),
                        child: const Text('취소'),
                      ),
                    FilledButton.icon(
                      icon: Icon(
                        writing ? Icons.check : Icons.edit_note_outlined,
                      ),
                      label: Text(
                        writing ? (busy ? '저장 중…' : '기록 저장') : '기록 작성',
                      ),
                      onPressed: busy || (writing && note.text.trim().isEmpty)
                          ? null
                          : writing
                          ? save
                          : () => setState(() => writing = true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({required this.entry, required this.archived});
  final StoryRecord entry;
  final bool archived;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = entry.at.toLocal();
    final locale = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          runSpacing: 2,
          children: [
            Text(entry.kind.label, style: theme.textTheme.labelLarge),
            Text(
              '${locale.formatCompactDate(date)} · ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
        Text(
          entry.screen == null
              ? '프로젝트 전체'
              : '${entry.screen} · ${entry.state}${archived ? ' · 이전 블록' : ''}',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 4),
        SelectableText(entry.text),
        if (entry.reference != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.description_outlined, size: 16),
              label: const Text('저장한 근거 보기'),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('저장한 근거'),
                  scrollable: true,
                  content: SelectableText(
                    '${entry.reference}\n버전 ${entry.version!.substring(0, 12)}${entry.quote == null ? '' : '\n${entry.quote}'}',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('닫기'),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
