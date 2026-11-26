import 'dart:math';
import 'dart:ui';

class ReferenceRegion {
  const ReferenceRegion(this.id, this.rect, this.sourceHash);
  final String id, sourceHash;
  final Rectangle<int> rect;
  static Rectangle<int> fromDrag(
    Offset start,
    Offset end,
    Size displayed,
    int width,
    int height,
  ) {
    if (displayed.isEmpty || width < 1 || height < 1) {
      throw const FormatException('이미지 크기를 확인하세요.');
    }
    for (final p in [start, end]) {
      if (p.dx < 0 ||
          p.dy < 0 ||
          p.dx > displayed.width ||
          p.dy > displayed.height) {
        throw const FormatException('영역은 이미지 안에 있어야 합니다.');
      }
    }
    final x = (min(start.dx, end.dx) * width / displayed.width).round(),
        y = (min(start.dy, end.dy) * height / displayed.height).round();
    final right = (max(start.dx, end.dx) * width / displayed.width).round(),
        bottom = (max(start.dy, end.dy) * height / displayed.height).round();
    if (right <= x || bottom <= y) {
      throw const FormatException('영역의 너비와 높이가 필요합니다.');
    }
    return Rectangle(x, y, right - x, bottom - y);
  }

  Map<String, num> toCss(double dpr) => {
    'x': rect.left / dpr,
    'y': rect.top / dpr,
    'width': rect.width / dpr,
    'height': rect.height / dpr,
  };
}
