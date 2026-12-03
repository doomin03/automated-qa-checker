import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

// The inspector diff uses 128 shades of gray and one pink change marker.
final _palette = Uint8List.fromList([
  for (var gray = 0; gray < 128; gray++) ...[gray, gray, gray],
  255,
  0,
  100,
]);

final _crcTable = Uint32List.fromList(
  List.generate(256, (byte) {
    var value = byte;
    for (var bit = 0; bit < 8; bit++) {
      value = (value >>> 1) ^ (value.isOdd ? 0xedb88320 : 0);
    }
    return value;
  }),
);

/// Writes the four required chunks of an 8-bit indexed PNG. Each scanline
/// already contains its filter byte followed by one palette index per pixel.
Uint8List encodeAndroidGoldenPng(Uint8List scanlines, int width, int height) {
  final output = BytesBuilder(copy: false)
    ..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void addUint32(int value) {
    output.add((ByteData(4)..setUint32(0, value)).buffer.asUint8List());
  }

  void chunk(String name, List<int> payload) {
    final type = ascii.encode(name);
    var crc = 0xffffffff;
    for (final bytes in [type, payload]) {
      for (final byte in bytes) {
        crc = _crcTable[(crc ^ byte) & 255] ^ (crc >>> 8);
      }
    }
    addUint32(payload.length);
    output.add(type);
    output.add(payload);
    addUint32(crc ^ 0xffffffff);
  }

  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 3);
  chunk('IHDR', header.buffer.asUint8List());
  chunk('PLTE', _palette);
  chunk('IDAT', ZLibEncoder(level: 3).convert(scanlines));
  chunk('IEND', const []);
  return output.takeBytes();
}
