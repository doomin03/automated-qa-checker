import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/widgets/qa_brand.dart';
import '../../../features/project_workspace/models/storyboard.dart';
import 'storyboard_flow.dart';

final _numberedStep = RegExp(r'^\d+\.\d+단계$');

extension on StoryState {
  // Imported TC steps keep an ordinal in their persisted key. Use the source
  // action as the node title so neighboring steps are recognizable at a glance.
  String get diagramTitle =>
      _numberedStep.hasMatch(state) && transition.isNotEmpty
      ? transition
      : state;
}

class StoryboardDiagram extends StatefulWidget {
  const StoryboardDiagram({
    required this.board,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
    this.onStart,
    this.journey,
    super.key,
  });
  final Storyboard board;
  final StoryState? selected;
  final QaJourney? journey;
  final ValueChanged<StoryState> onSelect, onOpen;
  final VoidCallback? onStart;
  @override
  State<StoryboardDiagram> createState() => _StoryboardDiagramState();
}

class _StoryboardDiagramState extends State<StoryboardDiagram>
    with SingleTickerProviderStateMixin {
  final transform = TransformationController();
  Matrix4Tween? cameraPath;
  late final AnimationController camera =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 230),
      )..addListener(() {
        final path = cameraPath;
        if (path != null) {
          transform.value = path.transform(
            Curves.easeOutCubic.transform(camera.value),
          );
        }
      });
  late StoryboardFlow graph = StoryboardFlow.fromBoard(
    widget.board,
    journey: widget.journey,
  );
  StoryFlowLayout? layout;
  Size? previousViewport;
  bool? wasVertical;
  Size? previousBlockSize;
  String? lastSelected;
  bool overview = true;

  @override
  void didUpdateWidget(StoryboardDiagram old) {
    super.didUpdateWidget(old);
    if (widget.board != old.board || widget.journey != old.journey) {
      graph = StoryboardFlow.fromBoard(widget.board, journey: widget.journey);
      layout = null;
    }
  }

  @override
  void dispose() {
    camera.dispose();
    transform.dispose();
    super.dispose();
  }

  double fitScale(Size view, Size extent) => math
      .min(1, math.min(view.width / extent.width, view.height / extent.height))
      .clamp(.001, 1)
      .toDouble();
  void place(double scale, Offset subject, Offset at, {bool animate = false}) {
    camera.stop();
    final destination = Matrix4.identity()
      ..translateByDouble(
        at.dx - subject.dx * scale,
        at.dy - subject.dy * scale,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, scale, 1);
    if (animate && !MediaQuery.disableAnimationsOf(context)) {
      cameraPath = Matrix4Tween(begin: transform.value, end: destination);
      camera.forward(from: 0);
    } else {
      transform.value = destination;
    }
  }

  void fit(Size view, StoryFlowLayout drawing) {
    overview = true;
    place(
      fitScale(view, drawing.extent),
      drawing.extent.center(Offset.zero),
      view.center(Offset.zero),
    );
  }

  void zoom(double factor, Size view) {
    overview = false;
    final at = view.center(Offset.zero),
        scale = transform.value.getMaxScaleOnAxis();
    place(
      (scale * factor).clamp(
        math.min(.15, fitScale(view, layout!.extent)),
        2.5,
      ),
      transform.toScene(at),
      at,
    );
  }

  Future<void> findBlock([String? screen]) async {
    final result = await showDialog<StoryState>(
      context: context,
      builder: (_) => _FindBlock(
        states: graph.blocks.values
            .map((b) => b.state)
            .whereType<StoryState>()
            .where((s) => screen == null || s.screen == screen)
            .toList(),
        screen: screen,
      ),
    );
    if (!mounted || result == null) return;
    final state = graph.blocks[result.key]?.state;
    if (state != null) {
      final view = previousViewport, box = layout?.boxes[state.key];
      if (view != null && box != null) {
        overview = false;
        place(1, box.center, view.center(Offset.zero));
      }
      widget.onSelect(state);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final view = Size(bounds.maxWidth, bounds.maxHeight);
        if (view.isEmpty) return const SizedBox.shrink();
        final vertical = view.width < 570;
        final blockSize = Size(
          vertical ? math.min(math.max(175.0, view.width * .55), 242.0) : 200.0,
          38 + text.scale(14) * 1.45 + text.scale(12) * 1.45,
        );
        final newLayout =
            layout == null ||
            wasVertical != vertical ||
            blockSize != previousBlockSize;
        if (newLayout) {
          layout = StoryFlowLayout(
            graph,
            vertical: vertical,
            blockSize: blockSize,
          );
          previousBlockSize = blockSize;
          wasVertical = vertical;
        }
        final drawing = layout!, selected = widget.selected?.key;
        final first = previousViewport == null;
        final sizeChanged = view != previousViewport;
        final selectionChanged = selected != lastSelected;
        previousViewport = view;
        lastSelected = selected;
        if (first || sizeChanged || selectionChanged || newLayout) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted ||
                drawing != layout ||
                view != previousViewport ||
                selected != lastSelected) {
              return;
            }
            if (drawing.boxes.isEmpty) return;
            final box = drawing.boxes[selected] ?? drawing.boxes.values.first;
            if (first || (overview && (sizeChanged || newLayout))) {
              final scale = fitScale(view, drawing.extent);
              if (scale >= .7) {
                fit(view, drawing);
              } else {
                overview = false;
                place(1, box.center, view.center(Offset.zero));
              }
              return;
            }
            if (selected != null) {
              final at = MatrixUtils.transformRect(transform.value, box);
              final scale = transform.value.getMaxScaleOnAxis();
              final unreadable = overview && scale < .55;
              if (unreadable ||
                  at.left < 0 ||
                  at.top < 0 ||
                  at.right > view.width ||
                  at.bottom > view.height) {
                place(
                  unreadable ? 1 : scale,
                  box.center,
                  view.center(Offset.zero),
                  animate: selectionChanged,
                );
                overview = false;
              }
            }
          });
        }
        return CustomPaint(
          painter: const BpGrid(),
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  transformationController: transform,
                  constrained: false,
                  alignment: Alignment.topLeft,
                  boundaryMargin: const EdgeInsets.all(double.infinity),
                  minScale: math.min(.15, fitScale(view, drawing.extent)),
                  maxScale: 2.5,
                  onInteractionStart: (_) => camera.stop(),
                  onInteractionUpdate: (details) {
                    if (details.scale != 1 ||
                        details.focalPointDelta != Offset.zero) {
                      overview = false;
                    }
                  },
                  child: SizedBox.fromSize(
                    size: drawing.extent,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _Wires(graph, drawing, selected),
                            ),
                          ),
                        ),
                        for (final node in graph.blocks.values)
                          Positioned.fromRect(
                            rect: drawing.boxes[node.key]!,
                            child: _StateBlock(
                              node: node,
                              selected: selected == node.key,
                              vertical: vertical,
                              incoming:
                                  graph.predecessors[node.key]?.isNotEmpty ==
                                  true,
                              outgoing:
                                  graph.successors[node.key]?.isNotEmpty ==
                                  true,
                              onTap: () => node.state == null
                                  ? findBlock(node.screen)
                                  : widget.onSelect(node.state!),
                              onOpen: node.state == null
                                  ? null
                                  : () => widget.onOpen(node.state!),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 8,
                bottom: 8,
                child: Material(
                  color: Bp.node,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                    side: const BorderSide(color: Bp.fieldEdge),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final item in <(String, IconData, VoidCallback)>[
                        if (widget.selected == null && widget.onStart != null)
                          ('첫 단계 열기', Icons.first_page, widget.onStart!),
                        ('블록 찾기', Icons.search, () => findBlock()),
                        ('축소', Icons.remove, () => zoom(1 / 1.25, view)),
                        ('확대', Icons.add, () => zoom(1.25, view)),
                        (
                          '전체 보기',
                          Icons.fit_screen_outlined,
                          () => fit(view, drawing),
                        ),
                      ])
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          iconSize: 18,
                          color: Bp.text,
                          tooltip: item.$1,
                          icon: Icon(item.$2),
                          onPressed: item.$3,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StateBlock extends StatelessWidget {
  const _StateBlock({
    required this.node,
    required this.selected,
    required this.vertical,
    required this.incoming,
    required this.outgoing,
    required this.onTap,
    this.onOpen,
  });
  final StoryFlowBlock node;
  final bool selected, vertical, incoming, outgoing;
  final VoidCallback onTap;
  final VoidCallback? onOpen;
  @override
  Widget build(BuildContext context) {
    final state = node.state,
        pending =
            state?.choice == null &&
            (state?.mapping?.uncertain == true ||
                (state?.options.length ?? 0) > 1);
    final line = selected ? Bp.select : Bp.fieldEdge;
    final icon = state == null
        ? Icons.folder_open_outlined
        : Icons.layers_outlined;
    final label = state?.diagramTitle ?? '도착 상태 선택';
    final theme = Theme.of(context).textTheme;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: Semantics(
            button: true,
            selected: selected,
            child: Material(
              color: Bp.node,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: line, width: selected ? 2 : 1),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('graph-state-${node.key}'),
                onTap: onTap,
                child: Column(
                  children: [
                    Expanded(
                      child: Ink(
                        color: Color.lerp(
                          Bp.node,
                          Bp.head({
                            'type': state == null ? 'branch' : 'action',
                          }),
                          .48,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          children: [
                            Icon(icon, size: 15, color: Bp.text),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                node.screen,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.bodySmall?.copyWith(
                                  color: Bp.text,
                                ),
                              ),
                            ),
                            if (pending)
                              const Tooltip(
                                message: '근거 검토 필요',
                                child: Icon(
                                  Icons.pending_outlined,
                                  size: 15,
                                  color: Bp.infra,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Tooltip(
                                message: label,
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.titleSmall?.copyWith(
                                    color: Bp.text,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            if (selected && onOpen != null)
                              IconButton(
                                constraints: const BoxConstraints.tightFor(
                                  width: 32,
                                  height: 32,
                                ),
                                padding: EdgeInsets.zero,
                                tooltip: '상태 QA 열기',
                                onPressed: onOpen,
                                icon: const Icon(
                                  Icons.open_in_new,
                                  color: Bp.text,
                                  size: 16,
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
        ),
        for (final input in [if (incoming) true, if (outgoing) false])
          Align(
            alignment: vertical
                ? (input ? Alignment.topCenter : Alignment.bottomCenter)
                : (input ? Alignment.centerLeft : Alignment.centerRight),
            child: IgnorePointer(
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: selected ? Bp.select : Bp.wire,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Wires extends CustomPainter {
  _Wires(this.graph, this.layout, this.selected);
  final StoryboardFlow graph;
  final StoryFlowLayout layout;
  final String? selected;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.round;
    final vertical = layout.vertical;
    Offset orient(double along, double across) =>
        vertical ? Offset(across, along) : Offset(along, across);
    for (final highlight in [false, true]) {
      if (highlight && selected == null) break;
      for (final entry in graph.successors.entries) {
        final from = layout.boxes[entry.key]!;
        final a = vertical ? from.bottom : from.right,
            b = vertical ? from.center.dx : from.center.dy;
        for (final id in entry.value) {
          final active = entry.key == selected || id == selected;
          if (active != highlight) continue;
          final rect = layout.boxes[id]!;
          final x = vertical ? rect.top : rect.left,
              y = vertical ? rect.center.dx : rect.center.dy;
          final path = Path(), start = orient(a, b), end = orient(x, y);
          path.moveTo(start.dx, start.dy);
          if (layout.layers[id] == layout.layers[entry.key]! + 1) {
            final c1 = orient((a + x) / 2, b), c2 = orient((a + x) / 2, y);
            path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
          } else {
            final lane =
                layout.gutters[entry.key]! +
                (layout.layers[entry.key]! % 4) * 5;
            for (final point in [
              orient(a + 14, b),
              orient(a + 14, lane),
              orient(x - 14, lane),
              orient(x - 14, y),
              end,
            ]) {
              path.lineTo(point.dx, point.dy);
            }
          }
          pen.color = active ? Bp.select : Bp.wire.withValues(alpha: .65);
          pen.strokeWidth = active ? 2.4 : 1.5;
          canvas.drawPath(path, pen);
          canvas.drawLine(end, orient(x - 7, y - 4), pen);
          canvas.drawLine(end, orient(x - 7, y + 4), pen);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_Wires old) =>
      old.graph != graph || old.layout != layout || old.selected != selected;
}

class _FindBlock extends StatefulWidget {
  const _FindBlock({required this.states, this.screen});
  final List<StoryState> states;
  final String? screen;
  @override
  State<_FindBlock> createState() => _FindBlockState();
}

class _FindBlockState extends State<_FindBlock> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final matches = widget.states
        .where(
          (s) => '${s.screen} ${s.state} ${s.diagramTitle}'
              .toLowerCase()
              .contains(query.trim().toLowerCase()),
        )
        .toList();
    return AlertDialog(
      title: Text(widget.screen == null ? '블록 찾기' : '${widget.screen} · 상태 선택'),
      content: SizedBox(
        width: 360,
        height: 300,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: '화면, 상태 또는 단계 동작',
              ),
              onChanged: (v) => setState(() => query = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: matches.isEmpty
                  ? const Center(child: Text('검색 결과가 없습니다.'))
                  : ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (context, i) {
                        final s = matches[i];
                        return ListTile(
                          title: Text(
                            s.diagramTitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            s.diagramTitle == s.state
                                ? s.screen
                                : '${s.screen} · ${s.state}',
                          ),
                          onTap: () => Navigator.pop(context, s),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('닫기'),
        ),
      ],
    );
  }
}
