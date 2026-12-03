import 'dart:math';

import 'package:flutter/material.dart';

import '../models/reference_region.dart';
import '../services/reference_crop.dart';

class ReferenceRegionEditor extends StatefulWidget {
  const ReferenceRegionEditor(
    this.preview, {
    required this.onChanged,
    super.key,
  });
  final ReferencePreview preview;
  final ValueChanged<Rectangle<int>?> onChanged;
  @override
  State<ReferenceRegionEditor> createState() => _RegionState();
}

class _RegionState extends State<ReferenceRegionEditor> {
  Offset? start, end;
  void clear() {
    start = null;
    end = null;
    widget.onChanged(null);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final p = widget.preview,
          scale = min(bounds.maxWidth / p.width, 300 / p.height);
      final size = Size(p.width * scale, p.height * scale);
      return Align(
        alignment: Alignment.center,
        child: SizedBox.fromSize(
          size: size,
          child: GestureDetector(
            key: const Key('reference-region-canvas'),
            behavior: HitTestBehavior.opaque,
            onPanStart: (d) => setState(() {
              clear();
              start = d.localPosition;
              end = start;
            }),
            onPanUpdate: (d) => setState(() => end = d.localPosition),
            onPanCancel: () => setState(clear),
            onPanEnd: (_) {
              if (start == null || end == null) return;
              try {
                widget.onChanged(
                  ReferenceRegion.fromDrag(
                    start!,
                    end!,
                    size,
                    p.width,
                    p.height,
                  ),
                );
              } on FormatException {
                setState(clear);
              }
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.memory(p.bytes, fit: BoxFit.fill),
                if (start != null && end != null)
                  Positioned.fromRect(
                    rect: Rect.fromPoints(start!, end!),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.amber, width: 2),
                        color: Colors.amber.withValues(alpha: 0.16),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
