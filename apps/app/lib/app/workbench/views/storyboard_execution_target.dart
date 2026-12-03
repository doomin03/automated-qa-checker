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
        child: DropdownButtonFormField<String>(
          key: const ValueKey('session-target-platform'),
          initialValue: platform,
          isExpanded: true,
          items: [
            for (final p in const {
              'web': '웹',
              'android': 'Android',
              'ios': 'iOS',
            }.entries)
              DropdownMenuItem(value: p.key, child: Text(p.value)),
          ],
          onChanged: enabled
              ? (v) {
                  if (v != null) onPlatform(v);
                }
              : null,
        ),
      ),
      const SizedBox(height: 8),
      FieldCaption(
        platform == 'web' ? '실행 URL' : '앱 식별자',
        child: TextField(
          key: const ValueKey('session-execution-target'),
          controller: controller,
          enabled: enabled,
          decoration: InputDecoration(
            hintText: platform == 'web'
                ? 'https://app.example.com'
                : 'com.example.app',
          ),
        ),
      ),
    ],
  );
}

class JourneyTargetDialog extends StatefulWidget {
  const JourneyTargetDialog(this.platform, this.target, {super.key});
  final String platform, target;
  @override
  State<JourneyTargetDialog> createState() => _JourneyTargetDialogState();
}

class _JourneyTargetDialogState extends State<JourneyTargetDialog> {
  late String platform = widget.platform;
  late final controller = TextEditingController(text: widget.target);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('준비된 여정 일괄 생성'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: StoryboardExecutionTarget(
          platform: platform,
          controller: controller,
          enabled: true,
          onPlatform: (p) => setState(() {
            platform = p;
            controller.clear();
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
          onPressed: value.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, (platform, value.text.trim())),
          child: const Text('여정별 QA XML 생성'),
        ),
      ),
    ],
  );
}
