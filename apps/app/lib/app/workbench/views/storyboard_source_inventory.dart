import 'package:flutter/material.dart';

import '../../../features/project_workspace/services/project_story_sources.dart';

class StoryAccountExclusion extends StatelessWidget {
  const StoryAccountExclusion(this.files, {super.key});

  final List<String> files;

  @override
  Widget build(BuildContext context) {
    final summary = files.take(3).join(', ');
    final remainder = files.length > 3 ? ' 외 ${files.length - 3}개' : '';
    return Text('계정 자료는 AI 작성에서 제외했습니다. $summary$remainder');
  }
}

Future<void> showStorySourceInventory(
  BuildContext context,
  ProjectStorySources sources,
) => showDialog<void>(
  context: context,
  builder: (_) => _SourceInventoryDialog(sources),
);

class _SourceInventoryDialog extends StatefulWidget {
  const _SourceInventoryDialog(this.sources);
  final ProjectStorySources sources;

  @override
  State<_SourceInventoryDialog> createState() => _SourceInventoryDialogState();
}

class _SourceInventoryDialogState extends State<_SourceInventoryDialog> {
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sources = widget.sources;
    final theme = Theme.of(context);
    final query = search.text.trim().toLowerCase();
    final groups = [
      ('수집한 본문', Icons.description_outlined, sources.documents.keys),
      ('탐색 폴더', Icons.folder_open_outlined, sources.roots),
      ('제외 사유', Icons.info_outline, sources.skipped),
      ('제외한 계정 자료', Icons.lock_outline, sources.excludedAccountFiles),
    ];
    final rows = <({String text, IconData? section})>[];
    for (final (title, icon, paths) in groups) {
      final matches = paths
          .where((path) => path.toLowerCase().contains(query))
          .toList();
      if (matches.isEmpty) continue;
      rows.add((text: '$title · ${matches.length}개', section: icon));
      for (final path in matches) {
        rows.add((text: path, section: null));
      }
    }
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600, maxHeight: 600),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('자료 목록', style: theme.textTheme.titleLarge),
                  ),
                  IconButton(
                    tooltip: '닫기',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              Text(
                '본문 ${sources.documents.length}개 · 제외 ${sources.skippedCount}개',
                style: theme.textTheme.bodyMedium,
              ),
              if (sources.folderScanLimited)
                const Text('폴더 자료 중 수집 한도까지 확인한 본문을 표시합니다.'),
              if (sources.skippedCount > sources.skipped.length)
                Text('제외 사유는 처음 ${sources.skipped.length}개까지 표시합니다.'),
              const SizedBox(height: 12),
              TextField(
                controller: search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: '파일명·경로 또는 제외 사유 검색',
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
              const SizedBox(height: 8),
              Expanded(
                child: rows.isEmpty
                    ? Center(
                        child: Text(
                          query.isEmpty ? '표시할 자료가 없습니다.' : '일치하는 자료가 없습니다.',
                        ),
                      )
                    : ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (_, i) {
                          final row = rows[i];
                          if (row.section case final icon?) {
                            return Padding(
                              padding: const EdgeInsets.only(
                                top: 14,
                                bottom: 5,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    icon,
                                    size: 17,
                                    color: theme.colorScheme.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      row.text,
                                      style: theme.textTheme.titleSmall,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 5,
                            ),
                            child: SelectableText(row.text),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
