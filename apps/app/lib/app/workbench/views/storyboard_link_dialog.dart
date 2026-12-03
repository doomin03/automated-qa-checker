import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';
import '../../../features/project_workspace/services/project_story_sources.dart';

class StoryboardLinkDialog extends StatefulWidget {
  const StoryboardLinkDialog({this.initial, super.key});
  final StoryLinkInput? initial;
  @override
  State<StoryboardLinkDialog> createState() => _StoryboardLinkDialogState();
}

class _StoryboardLinkDialogState extends State<StoryboardLinkDialog> {
  late final address = TextEditingController(text: widget.initial?.url);
  late final excerpt = TextEditingController(text: widget.initial?.excerpt);
  late String category = widget.initial?.category ?? 'plan';
  String? error;

  @override
  void dispose() {
    address.dispose();
    excerpt.dispose();
    super.dispose();
  }

  void submit() {
    final url = address.text.trim();
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      setState(() => error = 'http 또는 https 링크를 입력하세요.');
      return;
    }
    Navigator.pop(
      context,
      StoryLinkInput(url, category: category, excerpt: excerpt.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.initial == null ? '링크 추가' : '링크 편집'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            FieldCaption(
              '자료 링크',
              child: TextField(
                key: const ValueKey('story-link-url'),
                autofocus: true,
                controller: address,
                decoration: InputDecoration(
                  hintText: 'https://',
                  errorText: error,
                ),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: address,
              builder: (context, value, _) {
                final host = Uri.tryParse(value.text.trim())?.host
                    .toLowerCase();
                if (host != 'figma.com' &&
                    host?.endsWith('.figma.com') != true) {
                  return const SizedBox.shrink();
                }
                return Text(
                  'Figma 링크는 출처로 저장됩니다. AI에 제공할 발췌문에 프레임에서 내보낸 텍스트를 붙여넣으세요.',
                  style: Theme.of(context).textTheme.bodySmall,
                );
              },
            ),
            FieldCaption(
              '자료 종류',
              child: DropdownButtonFormField<String>(
                initialValue: category,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(value: 'plan', child: Text('기획')),
                  DropdownMenuItem(value: 'mockup', child: Text('목업·화면설계')),
                  DropdownMenuItem(value: 'code', child: Text('코드')),
                  DropdownMenuItem(value: 'tc', child: Text('원본 TC')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => category = v);
                },
              ),
            ),
            FieldCaption(
              'AI에 제공할 발췌문',
              child: TextField(
                key: const ValueKey('story-link-excerpt'),
                controller: excerpt,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                  hintText: '요구사항이나 화면 설명을 붙여넣으세요. 비워두면 링크만 기록합니다.',
                  hintMaxLines: 3,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      FilledButton(onPressed: submit, child: const Text('적용')),
    ],
  );
}
