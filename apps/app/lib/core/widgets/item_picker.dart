import 'package:flutter/material.dart';

Future<T?> showDetailsDialog<T>(
  BuildContext context, {
  required String title,
  String? subtitle,
  required WidgetBuilder builder,
  bool scrollable = true,
}) => showDialog<T>(
  context: context,
  builder: (dialogContext) {
    final theme = Theme.of(dialogContext);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600, maxHeight: 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          namesRoute: true,
                          header: true,
                          child: Text(title, style: theme.textTheme.titleLarge),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '닫기',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(dialogContext),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: scrollable
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                      child: builder(dialogContext),
                    )
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                      child: builder(dialogContext),
                    ),
            ),
          ],
        ),
      ),
    );
  },
);

Future<int?> pickListItem(
  BuildContext context, {
  required String title,
  required List<String> labels,
  required int selected,
  String searchLabel = '목록 검색',
  bool alwaysSearch = false,
}) {
  var query = '';
  return showDetailsDialog<int>(
    context,
    title: title,
    scrollable: false,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, refresh) {
        final entries = labels.indexed
            .where((item) => item.$2.toLowerCase().contains(query))
            .toList();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (alwaysSearch || labels.length > 8)
              TextField(
                decoration: InputDecoration(
                  labelText: searchLabel,
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (value) => refresh(() {
                  query = value.trim().toLowerCase();
                }),
              ),
            if (entries.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('검색 결과가 없습니다.'),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: entries.length,
                  itemBuilder: (context, i) {
                    final (index, label) = entries[i];
                    return ListTile(
                      title: Tooltip(
                        message: label,
                        excludeFromSemantics: true,
                        child: Text(
                          label,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      selected: selected == index,
                      trailing: selected == index
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () => Navigator.pop(dialogContext, index),
                    );
                  },
                ),
              ),
          ],
        );
      },
    ),
  );
}
