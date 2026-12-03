import 'package:flutter/material.dart';

import '../view_models/storyboard_authoring.dart';

class StoryboardGuidance extends StatefulWidget {
  const StoryboardGuidance(
    this.authoring, {
    required this.busy,
    required this.beforeSave,
    required this.onBusy,
    super.key,
  });

  final StoryboardAuthoring authoring;
  final bool busy;
  final Future<void> Function() beforeSave;
  final ValueChanged<bool> onBusy;

  @override
  State<StoryboardGuidance> createState() => _StoryboardGuidanceState();
}

class _StoryboardGuidanceState extends State<StoryboardGuidance> {
  String error = '';
  static const labels = {
    'none': '지침 없이 진행',
    'internal': '프로젝트 지침',
    'external': '외부 지침서',
  };

  Future<void> choose(String mode) async {
    if (widget.busy) return;
    widget.onBusy(true);
    setState(() => error = '');
    try {
      await widget.beforeSave();
      if (!mounted) return;
      final vm = widget.authoring;
      if (mode == 'none') {
        await vm.saveGuidance('none');
      } else {
        final source = mode == 'internal'
            ? await vm.readInternalGuidance()
            : await vm.pickExternalGuidance();
        if (!mounted) return;
        if (source == null) {
          if (mode == 'internal') {
            setState(() => error = '이 프로젝트에 저장된 지침이 없습니다.');
          }
          return;
        }
        final accepted = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(labels[mode]!),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SelectableText(
                      source.$1,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const Divider(),
                    SelectableText(source.$2),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('이 지침 적용'),
              ),
            ],
          ),
        );
        if (!mounted || accepted != true) return;
        await vm.saveGuidance(mode, reference: source.$1, content: source.$2);
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) widget.onBusy(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final guide = widget.authoring.session!.guidance;
    return ExpansionTile(
      key: const ValueKey('session-guidance'),
      title: const Text('작성 지침'),
      subtitle: Text(
        guide.mode == 'none'
            ? '지침 없이 진행'
            : '${labels[guide.mode]} · ${guide.reference}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      childrenPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: widget.busy ? null : () => choose('internal'),
              icon: const Icon(Icons.menu_book_outlined, size: 17),
              label: const Text('프로젝트 지침'),
            ),
            OutlinedButton.icon(
              onPressed: widget.busy ? null : () => choose('external'),
              icon: const Icon(Icons.upload_file_outlined, size: 17),
              label: const Text('외부 지침서 선택'),
            ),
            if (guide.mode != 'none')
              TextButton(
                onPressed: widget.busy ? null : () => choose('none'),
                child: const Text('적용 해제'),
              ),
          ],
        ),
        if (guide.content.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 160),
              child: SingleChildScrollView(
                child: SelectableText(guide.content),
              ),
            ),
          ),
        if (error.isNotEmpty)
          SelectableText(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}
