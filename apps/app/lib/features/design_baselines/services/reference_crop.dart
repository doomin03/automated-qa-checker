import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';

import '../models/reference_region.dart';

class ReferencePreview {
  const ReferencePreview(this.bytes, this.width, this.height, this.hash);
  final Uint8List bytes;
  final int width, height;
  final String hash;
  factory ReferencePreview.png(List<int> raw) {
    if (raw.length < 33 ||
        ![
          137,
          80,
          78,
          71,
          13,
          10,
          26,
          10,
          0,
          0,
          0,
          13,
          73,
          72,
          68,
          82,
        ].asMap().entries.every((e) => raw[e.key] == e.value)) {
      throw const FormatException('PNG 헤더가 올바르지 않습니다.');
    }
    final bytes = raw is Uint8List ? raw : Uint8List.fromList(raw);
    final view = ByteData.sublistView(bytes);
    final w = view.getUint32(16), h = view.getUint32(20);
    if (w < 1 || h < 1 || w * h > 16777216) {
      throw const FormatException('지원하는 PNG 픽셀 수를 초과했습니다.');
    }
    return ReferencePreview(bytes, w, h, sha256.convert(bytes).toString());
  }

  Future<({String path, String hash})> crop(
    String root,
    ReferenceRegion region,
  ) async {
    final r = region.rect;
    if (region.sourceHash != hash ||
        r.left < 0 ||
        r.top < 0 ||
        r.width < 1 ||
        r.height < 1 ||
        r.right > width ||
        r.bottom > height) {
      throw const FormatException('PNG가 변경되었거나 선택 영역이 유효하지 않습니다.');
    }
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      if (codec.frameCount != 1) {
        throw const FormatException('단일 프레임 PNG를 사용하세요.');
      }
      final frame = await codec.getNextFrame();
      try {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawImage(
          frame.image,
          ui.Offset(-r.left.toDouble(), -r.top.toDouble()),
          ui.Paint()..filterQuality = ui.FilterQuality.none,
        );
        final picture = recorder.endRecording();
        try {
          final crop = await picture.toImage(r.width, r.height);
          try {
            final data = await crop.toByteData(format: ui.ImageByteFormat.png);
            if (data == null) {
              throw const FormatException('영역 PNG를 추출할 수 없습니다.');
            }
            final output = Uint8List.sublistView(data),
                digest = sha256.convert(output).toString(),
                name = 'qa-roi-$digest.png';
            final file = File('$root/$name');
            if (await FileSystemEntity.type(file.path, followLinks: false) ==
                FileSystemEntityType.notFound) {
              final stage = await Directory(root).createTemp('.qa-roi-');
              try {
                final tmp = File('${stage.path}/crop.png');
                await tmp.writeAsBytes(output, flush: true);
                await tmp.rename(file.path);
              } finally {
                await stage.delete(recursive: true);
              }
            }
            if (await FileSystemEntity.type(file.path, followLinks: false) !=
                    FileSystemEntityType.file ||
                await file.length() != output.length ||
                (await sha256.bind(file.openRead()).first).toString() !=
                    digest) {
              throw const FormatException('영역 PNG 해시가 다릅니다.');
            }
            return (path: name, hash: digest);
          } finally {
            crop.dispose();
          }
        } finally {
          picture.dispose();
        }
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }
}
