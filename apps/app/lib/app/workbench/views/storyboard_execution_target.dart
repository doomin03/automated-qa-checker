import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';

class StoryboardExecutionTarget extends StatelessWidget {
  const StoryboardExecutionTarget({
    required this.platform,
    required this.controller,
    required this.onPlatform,
    required this.enabled,
    super.key,
  });
  final String platform;
  final TextEditingController controller;
  final ValueChanged<String> onPlatform;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FieldCaption(
        '대상 플랫폼',
        child: Wrap(
          key: const ValueKey('session-target-platform'),
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final option in const {
              'web': '웹',
              'android': 'Android',
              'ios': 'iOS',
            }.entries)
              ChoiceChip(
                label: Text(option.value),
                selected: platform == option.key,
                onSelected: enabled
                    ? (selected) {
                        if (selected) onPlatform(option.key);
                      }
                    : null,
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      FieldCaption(
        platform == 'web' ? '실행 URL' : '앱 식별자',
        child: TextField(
          key: const ValueKey('session-execution-target'),
          controller: controller,
          enabled: enabled,
          keyboardType: platform == 'web'
              ? TextInputType.url
              : TextInputType.text,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            hintText: platform == 'web'
                ? 'https://app.example.com'
                : 'com.example.app',
            helperText: switch (platform) {
              'web' => '이 QA에서 처음 열 페이지 주소',
              'android' => '기기에 설치할 앱의 패키지 이름',
              _ => '테스트할 iOS 앱의 번들 ID',
            },
            helperMaxLines: 2,
          ),
        ),
      ),
    ],
  );
}

class JourneyTargetDialog extends StatefulWidget {
  const JourneyTargetDialog(this.platform, this.target, {super.key})
    : _editDefault = false;
  const JourneyTargetDialog.editDefault(this.platform, this.target, {super.key})
    : _editDefault = true;
  final String platform, target;
  final bool _editDefault;
  @override
  State<JourneyTargetDialog> createState() => _JourneyTargetDialogState();
}

class _JourneyTargetDialogState extends State<JourneyTargetDialog> {
  late String platform = widget.platform;
  final drafts = <String, String>{};
  late final controller = TextEditingController(text: widget.target);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void submit() {
    final target = controller.text.trim();
    if (!widget._editDefault && target.isEmpty) return;
    Navigator.pop(context, (platform, target));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget._editDefault ? '테스트 실행 대상' : '준비된 여정 일괄 생성'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: StoryboardExecutionTarget(
          platform: platform,
          controller: controller,
          enabled: true,
          onPlatform: (p) => setState(() {
            drafts[platform] = controller.text;
            platform = p;
            controller.text = drafts[p] ?? '';
          }),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('취소'),
      ),
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) => FilledButton(
          onPressed: !widget._editDefault && value.text.trim().isEmpty
              ? null
              : submit,
          child: Text(widget._editDefault ? '저장' : '여정별 QA XML 생성'),
        ),
      ),
    ],
  );
}
