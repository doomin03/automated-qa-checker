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
) {
  final rows = [
    for (final root in sources.roots) '탐색 폴더 · $root',
    ...sources.documents.keys,
    ...sources.skipped,
    for (final file in sources.excludedAccountFiles) '계정 자료 제외 · $file',
  ];
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('자료 목록'),
      content: SizedBox(
        width: 560,
        height: MediaQuery.sizeOf(context).height * 0.5,
        child: ListView.builder(
          itemCount: 1 + rows.length,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '본문 ${sources.documents.length}개 · 제외 ${sources.skippedCount}개',
                  ),
                  if (sources.folderScanLimited)
                    const Text('폴더 자료 중 수집 한도까지 확인한 본문을 표시합니다.'),
                  if (sources.skippedCount > sources.skipped.length)
                    Text('제외 사유는 처음 ${sources.skipped.length}개까지 표시합니다.'),
                  const Divider(),
                ],
              );
            }
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: SelectableText(rows[index - 1]),
            );
          },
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
