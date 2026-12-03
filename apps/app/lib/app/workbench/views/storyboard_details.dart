import 'package:flutter/material.dart';

import '../../../features/project_workspace/models/storyboard.dart';

class StoryboardDetailTile extends StatelessWidget {
  const StoryboardDetailTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      enabled: onTap != null,
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      horizontalTitleGap: 12,
      leading: Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
      title: Text(title, style: theme.textTheme.titleSmall),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right, size: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      onTap: onTap,
    );
  }
}

Future<T?> showStoryboardDetails<T>(
  BuildContext context, {
  required String title,
  String? subtitle,
  required WidgetBuilder builder,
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
              child: SingleChildScrollView(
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

typedef StoryboardReviewDecision = ({int? choice});

Future<StoryboardReviewDecision?> showStoryboardEvidence(
  BuildContext context,
  Storyboard board,
  StoryState state,
) => showStoryboardDetails<StoryboardReviewDecision>(
  context,
  title: '기대 결과와 근거',
  subtitle: '${state.screen} · ${state.state}',
  builder: (context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mapping = state.mapping;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (mapping != null) ...[
          Text(
            mapping.uncertain ? '기능 매핑 · 확인 필요' : '기능 매핑',
            style: theme.textTheme.labelLarge,
          ),
          SelectableText(mapping.feature, style: theme.textTheme.titleMedium),
          SelectableText(mapping.quote),
          SelectableText(mapping.reference, style: theme.textTheme.bodySmall),
          const Divider(),
        ],
        for (final (index, option) in state.options.indexed)
          Builder(
            builder: (context) {
              final source = board.sourceFor(option);
              return Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                decoration: BoxDecoration(
                  color: state.choice == index
                      ? colors.primaryContainer
                      : colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      option.expected,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    SelectableText(option.quote),
                    const SizedBox(height: 4),
                    SelectableText(
                      source.reference,
                      style: theme.textTheme.bodySmall,
                    ),
                    Text(
                      '${source.role} · ${source.version.substring(0, 12)}',
                      style: theme.textTheme.labelSmall,
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      key: ValueKey('story-review-option-$index'),
                      icon: Icon(
                        state.choice == index
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        size: 18,
                      ),
                      label: Text(
                        state.choice == index ? '채택됨 · 보류하기' : '이 근거 채택',
                      ),
                      onPressed: () => Navigator.pop<StoryboardReviewDecision>(
                        context,
                        (choice: state.choice == index ? null : index),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  },
);
