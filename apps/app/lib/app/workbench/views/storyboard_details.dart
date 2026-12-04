import 'package:flutter/material.dart';

import '../../../core/widgets/item_picker.dart';
import '../../../features/project_workspace/models/storyboard.dart';

class StoryboardDetailTile extends StatelessWidget {
  const StoryboardDetailTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.highlighted = false,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool highlighted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      enabled: onTap != null,
      contentPadding: EdgeInsets.symmetric(horizontal: highlighted ? 12 : 6),
      tileColor: highlighted ? theme.colorScheme.primaryContainer : null,
      horizontalTitleGap: 12,
      leading: Icon(
        icon,
        size: 20,
        color: highlighted
            ? theme.colorScheme.onPrimaryContainer
            : theme.colorScheme.onSurfaceVariant,
      ),
      title: Text(title, style: theme.textTheme.titleSmall),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              maxLines: highlighted ? 3 : 2,
              overflow: TextOverflow.ellipsis,
            ),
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
}) => showDetailsDialog<T>(
  context,
  title: title,
  subtitle: subtitle,
  builder: builder,
);

typedef StoryboardReviewDecision = ({int? choice});

Future<int?> pickStoryboardItem(
  BuildContext context, {
  required String title,
  required List<String> labels,
  required int selected,
}) => pickListItem(context, title: title, labels: labels, selected: selected);

Future<StoryboardReviewDecision?> showStoryboardEvidence(
  BuildContext context,
  Storyboard board,
  StoryState state,
) => showStoryboardDetails<StoryboardReviewDecision>(
  context,
  title: '기대 결과와 근거',
  subtitle: '${state.screen} · ${state.state}',
  builder: (context) => StoryboardEvidenceOptions(
    board: board,
    state: state,
    onReview: (choice) =>
        Navigator.pop<StoryboardReviewDecision>(context, (choice: choice)),
  ),
);

class StoryboardEvidenceOptions extends StatelessWidget {
  const StoryboardEvidenceOptions({
    required this.board,
    required this.state,
    required this.onReview,
    super.key,
  });
  final Storyboard board;
  final StoryState state;
  final ValueChanged<int?>? onReview;

  @override
  Widget build(BuildContext context) {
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
                      onPressed: onReview == null
                          ? null
                          : () =>
                                onReview!(state.choice == index ? null : index),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}
