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
        child: SegmentedButton<String>(
          key: const ValueKey('session-target-platform'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'web', label: Text('웹')),
            ButtonSegment(value: 'android', label: Text('Android')),
            ButtonSegment(value: 'ios', label: Text('iOS')),
          ],
          selected: {platform},
          onSelectionChanged: enabled
              ? (values) {
                  if (values.single != platform) onPlatform(values.single);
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
          onPressed: !widget._editDefault && value.text.trim().isEmpty
              ? null
              : submit,
          child: Text(widget._editDefault ? '저장' : '여정별 QA XML 생성'),
        ),
      ),
    ],
  );
}
