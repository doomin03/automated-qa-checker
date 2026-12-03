import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'android_golden_png.dart';

typedef AndroidRegion = ({int x, int y, int width, int height});
typedef AndroidDiff = ({int changed, int total, Uint8List png});

class AndroidGoldenService {
  static (int, int) size(Uint8List png) {
    if (png.length < 33) throw const FormatException('PNG 헤더가 손상되었습니다.');
    final data = ByteData.sublistView(png);
    final w = data.getUint32(16), h = data.getUint32(20);
    if (w == 0 || h == 0 || w * h > 16 * 1024 * 1024) {
      throw const FormatException('비교할 화면 크기를 확인하세요.');
    }
    return (w, h);
  }

  static AndroidRegion region(String input, Uint8List png) {
    final (w, h) = size(png);
    if (input.trim().isEmpty) return (x: 0, y: 0, width: w, height: h);
    final parts = input.split(',').map((p) => int.tryParse(p.trim())).toList();
    if (parts.length != 4 || parts.any((p) => p == null)) {
      throw const FormatException('비교 영역을 x,y,너비,높이 픽셀로 입력하세요.');
    }
    final x = parts[0]!, y = parts[1]!, width = parts[2]!, height = parts[3]!;
    if (x < 0 ||
        y < 0 ||
        width < 1 ||
        height < 1 ||
        x + width > w ||
        y + height > h) {
      throw FormatException('비교 영역이 화면 크기($w×$h)를 벗어납니다.');
    }
    return (x: x, y: y, width: width, height: height);
  }

  static Future<Uint8List> _rgba(Uint8List png) async {
    final codec = await ui.instantiateImageCodec(png);
    try {
      final frame = await codec.getNextFrame();
      try {
        final data = await frame.image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        if (data == null) throw const FormatException('실제 픽셀을 읽지 못했습니다.');
        return Uint8List.sublistView(data);
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  static Future<AndroidDiff> compare(
    Uint8List reference,
    Uint8List actual,
    String bounds,
  ) async {
    final dimensions = size(reference);
    if (dimensions != size(actual)) {
      throw const FormatException('기준과 캡처의 해상도가 달라 비교를 보류했습니다.');
    }
    final r = region(bounds, reference);
    final expected = await _rgba(reference), pixels = await _rgba(actual);
    final expectedWords = Uint32List.sublistView(expected);
    final actualWords = Uint32List.sublistView(pixels);
    // Indexed PNG scanlines start with a zero byte for the unfiltered row.
    final scanlines = Uint8List((r.width + 1) * r.height);
    var changed = 0;
    for (var y = 0; y < r.height; y++) {
      final start = (r.y + y) * dimensions.$1 + r.x;
      final row = y * (r.width + 1) + 1;
      for (var x = 0; x < r.width; x++) {
        final pixel = start + x, position = y * r.width + x;
        if (position > 0 && position % 65536 == 0) {
          await Future<void>.delayed(Duration.zero);
        }
        if (expectedWords[pixel] == actualWords[pixel]) {
          final i = pixel * 4;
          final gray =
              (pixels[i] * .21 + pixels[i + 1] * .72 + pixels[i + 2] * .07)
                  .round() ~/
              2;
          scanlines[row + x] = gray;
        } else {
          changed++;
          scanlines[row + x] = 128;
        }
      }
    }
    final total = r.width * r.height;
    final png = total < 65536
        ? encodeAndroidGoldenPng(scanlines, r.width, r.height)
        : await Isolate.run(
            () => encodeAndroidGoldenPng(scanlines, r.width, r.height),
          );
    return (changed: changed, total: total, png: png);
  }
}
