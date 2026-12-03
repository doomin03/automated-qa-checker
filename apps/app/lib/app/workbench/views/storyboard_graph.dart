import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/widgets/qa_brand.dart';

import '../../../features/project_workspace/models/storyboard.dart';

class StoryboardGraph extends StatefulWidget {
  const StoryboardGraph({
    required this.groups,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
    super.key,
  });
  final Map<String, List<StoryState>> groups;
  final StoryState selected;
  final ValueChanged<StoryState> onSelect, onOpen;
  @override
  State<StoryboardGraph> createState() => _StoryboardGraphState();
}

class _StoryboardGraphState extends State<StoryboardGraph> {
  final transform = TransformationController();
  String? focusedKey;
  @override
  void dispose() {
    transform.dispose();
    super.dispose();
  }

  void zoom(double factor, Size viewport) {
    final scale = transform.value.getMaxScaleOnAxis();
    final next = (scale * factor).clamp(.08, 2.5);
    final center = viewport.center(Offset.zero), at = transform.toScene(center);
    transform.value = Matrix4.identity()
      ..translateByDouble(
        center.dx - at.dx * next,
        center.dy - at.dy * next,
        0,
        1,
      )
      ..scaleByDouble(next, next, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    final names = widget.groups.keys.toList();
    final scheme = _canvas.colorScheme;
    final row = math.max(
      44.0,
      MediaQuery.textScalerOf(context).scale(16) * 2.25,
    );
    const width = 216.0, head = 52.0;
    final boxes = <String, Rect>{};
    double top = 32, maxX = 0;
    // Pack each row according to its tallest screen, including every state.
    for (var i = 0; i < names.length; i += 3) {
      double bottom = top;
      for (var j = i; j < math.min(i + 3, names.length); j++) {
        final name = names[j],
            r = Rect.fromLTWH(
              32 + (j - i) * 282.0,
              top,
              width,
              head + row * widget.groups[name]!.length + 4,
            );
        boxes[name] = r;
        bottom = math.max(bottom, r.bottom);
        maxX = math.max(maxX, r.right);
      }
      top = bottom + 66;
    }
    final extent = Size(maxX + 54, top);
    return LayoutBuilder(
      builder: (context, b) {
        final viewport = Size(b.maxWidth, b.maxHeight);
        if (focusedKey != widget.selected.key) {
          focusedKey = widget.selected.key;
          final state = widget.selected, slot = boxes[state.screen]!;
          final index = widget.groups[state.screen]!.indexWhere(
            (s) => s.key == state.key,
          );
          final center = Offset(
            slot.center.dx,
            slot.top + head + (index + .5) * row,
          );
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || focusedKey != state.key) return;
            final matrix = transform.value;
            if ((Offset.zero & viewport).contains(
              MatrixUtils.transformPoint(matrix, center),
            )) {
              return;
            }
            final scale = matrix.getMaxScaleOnAxis();
            transform.value = Matrix4.identity()
              ..translateByDouble(
                viewport.width / 2 - center.dx * scale,
                viewport.height / 2 - center.dy * scale,
                0,
                1,
              )
              ..scaleByDouble(scale, scale, 1, 1);
          });
        }
        return Theme(
          data: _canvas,
          child: CustomPaint(
            painter: const BpGrid(),
            child: Stack(
              children: [
                Positioned.fill(
                  child: InteractiveViewer(
                    transformationController: transform,
                    constrained: false,
                    minScale: .08,
                    maxScale: 2.5,
                    boundaryMargin: const EdgeInsets.all(100),
                    child: SizedBox.fromSize(
                      size: extent,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _Links(
                                boxes,
                                widget.groups,
                                head,
                                row,
                                Bp.wire,
                              ),
                            ),
                          ),
                          for (final name in names)
                            Positioned.fromRect(
                              rect: boxes[name]!,
                              child: Material(
                                color: scheme.surface,
                                clipBehavior: Clip.antiAlias,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: BorderSide(
                                    color: name == widget.selected.screen
                                        ? scheme.primary
                                        : scheme.outlineVariant,
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    SizedBox(
                                      height: head,
                                      child: ListTile(
                                        tileColor: const Color(0xff313a4a),
                                        textColor: Colors.white,
                                        dense: true,
                                        leading: const Icon(
                                          Icons.web_asset,
                                          size: 19,
                                        ),
                                        title: Text(
                                          name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        onTap: () => widget.onSelect(
                                          widget.groups[name]!.first,
                                        ),
                                      ),
                                    ),
                                    for (final state in widget.groups[name]!)
                                      SizedBox(
                                        height: row,
                                        child: InkWell(
                                          key: ValueKey(
                                            'graph-state-${state.key}',
                                          ),
                                          onTap: () => widget.onSelect(state),
                                          child: ColoredBox(
                                            color:
                                                state.key == widget.selected.key
                                                ? scheme.primaryContainer
                                                : Colors.transparent,
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                  ),
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    state.choice == null
                                                        ? Icons
                                                              .radio_button_unchecked
                                                        : Icons
                                                              .check_circle_outline,
                                                    size: 15,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: Text(
                                                      state.state,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                  if (state.nextScreen != null)
                                                    const Icon(
                                                      Icons.arrow_forward,
                                                      size: 15,
                                                    ),
                                                  IconButton(
                                                    tooltip: '상태 QA 열기',
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    onPressed: () =>
                                                        widget.onOpen(state),
                                                    icon: const Icon(
                                                      Icons.chevron_right,
                                                      size: 18,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 12,
                  right: 12,
                  child: Material(
                    color: scheme.surface,
                    elevation: 1,
                    borderRadius: BorderRadius.circular(8),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: '축소',
                          onPressed: () => zoom(.8, viewport),
                          icon: const Icon(Icons.remove),
                        ),
                        IconButton(
                          tooltip: '확대',
                          onPressed: () => zoom(1.25, viewport),
                          icon: const Icon(Icons.add),
                        ),
                        IconButton(
                          tooltip: '전체 화면 맞춤',
                          onPressed: () {
                            final scale = math
                                .min(
                                  viewport.width / extent.width,
                                  viewport.height / extent.height,
                                )
                                .clamp(.08, 1.0);
                            transform.value = Matrix4.identity()
                              ..scaleByDouble(scale, scale, 1, 1);
                          },
                          icon: const Icon(Icons.fit_screen_outlined),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// 스토리보드 캔버스: 테마와 관계없이 어두운 격자 위 어두운 화면 노드(ux-v2 bp-nodes.css .sb-node).
final _canvas = ThemeData(
  colorScheme: const ColorScheme.dark(
    surface: Bp.node,
    onSurface: Bp.text,
    onSurfaceVariant: Bp.muted,
    primary: Bp.select,
    primaryContainer: Color(0x1affffff),
    outlineVariant: Bp.nodeEdge,
  ),
  fontFamily: 'Pretendard',
  fontFamilyFallback: const ['Malgun Gothic', 'Segoe UI'],
  visualDensity: VisualDensity.compact,
);

class _Links extends CustomPainter {
  const _Links(this.boxes, this.groups, this.head, this.row, this.color);
  final Map<String, Rect> boxes;
  final Map<String, List<StoryState>> groups;
  final double head, row;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color.withValues(alpha: .7)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    for (final entry in groups.entries) {
      final from = boxes[entry.key]!;
      for (final (i, s) in entry.value.indexed) {
        final to = boxes[s.nextScreen];
        if (to == null) continue;
        final start = Offset(from.right, from.top + head + (i + .5) * row);
        final end = Offset(to.left, to.top + head / 2);
        final path = Path()..moveTo(start.dx, start.dy);
        if (end.dx > start.dx) {
          final mid = (end.dx + start.dx) / 2;
          path.cubicTo(mid, start.dy, mid, end.dy, end.dx, end.dy);
        } else {
          final lane = math.max(from.bottom, to.bottom) + 20;
          path.lineTo(start.dx + 12, start.dy);
          path.lineTo(start.dx + 12, lane);
          path.lineTo(end.dx - 14, lane);
          path.lineTo(end.dx - 14, end.dy);
          path.lineTo(end.dx, end.dy);
        }
        canvas.drawPath(path, pen);
        canvas.drawLine(end, end + const Offset(-6, -4), pen);
        canvas.drawLine(end, end + const Offset(-6, 4), pen);
      }
    }
  }

  @override
  bool shouldRepaint(_Links old) =>
      old.groups != groups || old.color != color || old.row != row;
}
