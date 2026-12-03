import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';

class StoryboardAgentFields extends StatelessWidget {
  const StoryboardAgentFields({
    required this.provider,
    required this.savedModel,
    required this.custom,
    required this.controller,
    required this.busy,
    required this.onProvider,
    required this.onModel,
    super.key,
  });

  final String provider, savedModel;
  final bool custom, busy;
  final TextEditingController controller;
  final ValueChanged<String> onProvider, onModel;

  @override
  Widget build(BuildContext context) {
    final agent = FieldCaption(
      '작성 에이전트',
      child: DropdownButtonFormField<String>(
        key: ValueKey('tc-provider-$provider'),
        initialValue: provider,
        isExpanded: true,
        items: const [
          DropdownMenuItem(value: 'claude', child: Text('Claude Code')),
          DropdownMenuItem(value: 'codex', child: Text('Codex')),
        ],
        onChanged: busy
            ? null
            : (value) {
                if (value != null) onProvider(value);
              },
      ),
    );
    final model = FieldCaption(
      '모델',
      child: DropdownButtonFormField<String>(
        key: ValueKey((provider, savedModel, custom, controller.text.isEmpty)),
        initialValue: custom
            ? 'custom'
            : controller.text.isEmpty
            ? 'default'
            : 'saved',
        isExpanded: true,
        items: [
          const DropdownMenuItem(value: 'default', child: Text('CLI 기본 모델')),
          if (savedModel.isNotEmpty)
            DropdownMenuItem(
              value: 'saved',
              child: Text(savedModel, overflow: TextOverflow.ellipsis),
            ),
          const DropdownMenuItem(value: 'custom', child: Text('모델 ID 직접 입력')),
        ],
        onChanged: busy
            ? null
            : (value) {
                if (value != null) onModel(value);
              },
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) =>
              box.maxWidth >= 500 * MediaQuery.textScalerOf(context).scale(1)
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: agent),
                    const SizedBox(width: 16),
                    Expanded(child: model),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [agent, const SizedBox(height: 12), model],
                ),
        ),
        if (custom) ...[
          const SizedBox(height: 8),
          FieldCaption(
            '모델 ID',
            child: TextField(
              key: const ValueKey('story-model-input'),
              controller: controller,
              enabled: !busy,
              decoration: const InputDecoration(
                hintText: '이 에이전트에서 사용하는 모델 ID',
              ),
            ),
          ),
        ],
      ],
    );
  }
}
