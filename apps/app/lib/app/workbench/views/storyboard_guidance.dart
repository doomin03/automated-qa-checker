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

  Future<bool?> preview(
    String mode,
    String reference,
    String content, {
    required bool confirm,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(labels[mode]!),
        scrollable: true,
        content: SizedBox(
          width: 540,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SelectableText(
                reference,
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const Divider(),
              SelectableText(content),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(confirm ? '취소' : '닫기'),
          ),
          if (confirm)
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('이 지침 적용'),
            ),
        ],
      ),
    );
  }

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
        final accepted = await preview(
          mode,
          source.$1,
          source.$2,
          confirm: true,
        );
        if (!mounted || accepted != true) return;
        await vm.saveGuidance(mode, reference: source.$1, content: source.$2);
      }
    } catch (e) {
      if (mounted) setState(() => error = StoryboardAuthoring.errorMessage(e));
    } finally {
      if (mounted) widget.onBusy(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final guide = widget.authoring.session!.guidance;
    return Column(
      key: const ValueKey('session-guidance'),
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text('작성 지침', style: Theme.of(context).textTheme.titleMedium),
        Text(
          guide.mode == 'none'
              ? '지침 없이 진행'
              : '${labels[guide.mode]} · ${guide.reference}',
        ),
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
            if (guide.mode != 'none') ...[
              TextButton(
                onPressed: widget.busy
                    ? null
                    : () => preview(
                        guide.mode,
                        guide.reference,
                        guide.content,
                        confirm: false,
                      ),
                child: const Text('적용된 지침 보기'),
              ),
              TextButton(
                onPressed: widget.busy ? null : () => choose('none'),
                child: const Text('적용 해제'),
              ),
            ],
          ],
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
