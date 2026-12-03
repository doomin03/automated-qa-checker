import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/widgets/field_caption.dart';

String agentName(String provider) =>
    provider == 'claude' ? 'Claude Code' : 'Codex';

class AuthoringAgentIcon extends StatelessWidget {
  const AuthoringAgentIcon(this.provider, {this.size = 40, super.key});

  final String provider;
  final double size;

  @override
  Widget build(BuildContext context) {
    final claude = provider == 'claude';
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * .20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .27),
        color: claude ? const Color(0xfffae9dc) : const Color(0xffdaede5),
      ),
      child: CustomPaint(painter: _AgentMark(claude)),
    );
  }
}

class _AgentMark extends CustomPainter {
  const _AgentMark(this.claude);
  final bool claude;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 32, size.height / 32);
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 2.5
      ..color = claude ? const Color(0xffad532d) : const Color(0xff256750);
    if (claude) {
      for (var i = 0; i < 12; i++) {
        final angle = i * math.pi / 6 + .1;
        final radial = Offset(math.cos(angle), math.sin(angle));
        canvas.drawLine(
          const Offset(16, 16) + radial * 2,
          const Offset(16, 16) + radial * (i.isEven ? 13 : 10),
          ink,
        );
      }
    } else {
      canvas.drawPath(
        Path()
          ..moveTo(5, 10)
          ..lineTo(12, 16)
          ..lineTo(5, 22),
        ink,
      );
      canvas.drawLine(const Offset(16, 22), const Offset(26, 22), ink);
    }
  }

  @override
  bool shouldRepaint(_AgentMark oldDelegate) => oldDelegate.claude != claude;
}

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

  Widget card(BuildContext context, String choice) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final selected = provider == choice;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(
        color: selected ? colors.primary : colors.outlineVariant,
        width: selected ? 1.6 : 1,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? Color.alphaBlend(
                colors.primary.withValues(alpha: .045),
                colors.surface,
              )
            : colors.surface,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('choose-agent-$choice'),
          onTap: busy ? null : () => onProvider(choice),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
            child: Row(
              children: [
                AuthoringAgentIcon(choice),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    agentName(choice),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  selected ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 19,
                  color: selected ? colors.primary : colors.outlineVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LayoutBuilder(
        builder: (context, limits) {
          final narrow =
              limits.maxWidth < 450 * MediaQuery.textScalerOf(context).scale(1);
          return narrow
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    card(context, 'claude'),
                    const SizedBox(height: 8),
                    card(context, 'codex'),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: card(context, 'claude')),
                    const SizedBox(width: 12),
                    Expanded(child: card(context, 'codex')),
                  ],
                );
        },
      ),
      const SizedBox(height: 22),
      FieldCaption(
        '모델',
        child: DropdownButtonFormField<String>(
          key: ValueKey((
            provider,
            savedModel,
            custom,
            controller.text.isEmpty,
          )),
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
              : (v) {
                  if (v != null) onModel(v);
                },
        ),
      ),
      if (custom) ...[
        const SizedBox(height: 12),
        FieldCaption(
          '모델 ID',
          child: TextField(
            key: const ValueKey('story-model-input'),
            controller: controller,
            enabled: !busy,
            decoration: const InputDecoration(hintText: '이 에이전트에서 사용하는 모델 ID'),
          ),
        ),
      ],
    ],
  );
}
