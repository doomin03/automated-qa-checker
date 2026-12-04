import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Redraws cards and controls in their observed positions and approximate
/// colours. Text and artwork are reduced locally without copying glyphs.
Future<ui.Image> maskedDeviceFrame(ui.Image sample) async {
  final bytes = await sample.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (bytes == null) throw const FormatException('기기 화면을 읽을 수 없습니다.');
  final width = sample.width, height = sample.height;
  final classes = Uint8List(width * height);
  final frequencies = List<int>.filled(5, 0);
  final sums = Uint32List(15);
  for (var i = 0; i < classes.length; i++) {
    final r = bytes.getUint8(i * 4);
    final g = bytes.getUint8(i * 4 + 1);
    final b = bytes.getUint8(i * 4 + 2);
    final light = (r * 2 + g * 5 + b) ~/ 8;
    final chroma = math.max(r, math.max(g, b)) - math.min(r, math.min(g, b));
    final tone = light < 62
        ? 0
        : chroma > 45
        ? 1
        : light < 150
        ? 2
        : light < 218
        ? 3
        : 4;
    classes[i] = tone;
    frequencies[tone]++;
    sums[tone * 3] += r;
    sums[tone * 3 + 1] += g;
    sums[tone * 3 + 2] += b;
  }
  ui.Color pooled(int r, int g, int b, int count) {
    int channel(int total) => (total ~/ count ~/ 24) * 24 + 12;
    return ui.Color.fromARGB(255, channel(r), channel(g), channel(b));
  }

  final background = frequencies.indexOf(frequencies.reduce(math.max));
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  const scale = 3.0;
  canvas.scale(scale);
  final k = background * 3;
  canvas.drawColor(
    pooled(sums[k], sums[k + 1], sums[k + 2], frequencies[background]),
    ui.BlendMode.src,
  );
  final paint = ui.Paint();
  final seen = Uint8List(classes.length);
  final queue = Int32List(classes.length);
  final regions = <({ui.Rect rect, ui.Color color, double fill})>[];
  for (var start = 0; start < classes.length; start++) {
    final tone = classes[start];
    if (seen[start] != 0) continue;
    var head = 0, tail = 0;
    int left = width, right = 0, top = height, bottom = 0;
    void visit(int i) {
      if (seen[i] != 0 || classes[i] != tone) return;
      seen[i] = 1;
      queue[tail++] = i;
    }

    visit(start);
    while (head < tail) {
      final i = queue[head++];
      final x = i % width, y = i ~/ width;
      left = math.min(left, x);
      right = math.max(right, x + 1);
      top = math.min(top, y);
      bottom = math.max(bottom, y + 1);
      if (x > 0) visit(i - 1);
      if (x + 1 < width) visit(i + 1);
      if (y > 0) visit(i - width);
      if (y + 1 < height) visit(i + width);
    }
    final w = right - left, h = bottom - top;
    if (tone == background &&
        (left == 0 || top == 0 || right == width || bottom == height)) {
      continue;
    }
    // Discard glyph-sized marks. Replace each remaining connected shape
    // with a single regular rectangle, regardless of its original outline.
    if (w < math.max(4, width * .08) || h < 2 || tail < 12) continue;
    if (w > width * .94 && h > height * .94) continue;
    final fill = tail / (w * h);
    if (fill < .15) continue;
    var red = 0, green = 0, blue = 0;
    for (var j = 0; j < tail; j++) {
      final i = queue[j] * 4;
      red += bytes.getUint8(i);
      green += bytes.getUint8(i + 1);
      blue += bytes.getUint8(i + 2);
    }
    regions.add((
      rect: ui.Rect.fromLTRB(
        left.toDouble(),
        top.toDouble(),
        right.toDouble(),
        bottom.toDouble(),
      ),
      color: pooled(red, green, blue, tail),
      fill: fill,
    ));
  }
  double area(ui.Rect r) => r.width * r.height;
  regions.sort((a, b) => area(b.rect).compareTo(area(a.rect)));
  for (final reg in regions.take(28)) {
    final rect = reg.rect;
    final radius = math.min(2.5, rect.height / 3);
    paint.color = reg.color;
    final shape = ui.RRect.fromRectAndRadius(rect, ui.Radius.circular(radius));
    canvas.drawRRect(shape, paint);
    // Pool artwork into at most twelve colour samples per region, preserving
    // the original surface transition without resolving a face or lettering.
    if (reg.fill < .70 &&
        rect.width >= width * .18 &&
        rect.height >= height * .06) {
      canvas.save();
      canvas.clipRRect(shape);
      final dy = (rect.height / 3).ceil(), dx = (rect.width / 4).ceil();
      for (var y = rect.top.toInt(); y < rect.bottom; y += dy) {
        for (var x = rect.left.toInt(); x < rect.right; x += dx) {
          final endX = math.min(x + dx, rect.right.toInt());
          final endY = math.min(y + dy, rect.bottom.toInt());
          var red = 0, green = 0, blue = 0;
          for (var row = y; row < endY; row++) {
            for (var col = x; col < endX; col++) {
              final i = (row * width + col) * 4;
              red += bytes.getUint8(i);
              green += bytes.getUint8(i + 1);
              blue += bytes.getUint8(i + 2);
            }
          }
          paint.color = pooled(red, green, blue, (endX - x) * (endY - y));
          canvas.drawRect(
            ui.Rect.fromLTRB(
              x.toDouble(),
              y.toDouble(),
              endX.toDouble(),
              endY.toDouble(),
            ),
            paint,
          );
        }
      }
      canvas.restore();
    }
  }
  // Preserve the rhythm of list rows and labels. Adjacent high-contrast
  // marks describe a text line, but never preserve glyph or word boundaries.
  double lastLine = -10;
  for (var y = 2; y < height - 2; y++) {
    var transitions = 0, first = width, last = 0;
    for (var x = 1; x < width; x++) {
      final i = y * width + x;
      final before = classes[i - 1], after = classes[i];
      if (before == after || (before - after).abs() < 2) continue;
      transitions++;
      first = math.min(first, x);
      last = x;
    }
    if (transitions < 6 || last - first < width * .15 || y - lastLine < 4) {
      continue;
    }
    final length = last - first;
    final slots = length < width * .28
        ? 3
        : length < width * .58
        ? 5
        : 8;
    final unit = width / 12;
    final lineWidth = slots * unit;
    final left = ((first / unit).round() * unit).clamp(1.0, width - lineWidth);
    final rect = ui.Rect.fromLTWH(left, y.toDouble(), lineWidth, 1.3);
    final base = classes[y * width + math.max(0, first - 2)];
    paint.color = base < 2
        ? const ui.Color(0xffd2dfe0)
        : const ui.Color(0xff9aacb1);
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(rect, const ui.Radius.circular(.65)),
      paint,
    );
    lastLine = y.toDouble();
  }
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(
      (width * scale).round(),
      (height * scale).round(),
    );
  } finally {
    picture.dispose();
  }
}
