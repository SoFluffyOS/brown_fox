import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Encodes straight RGBA bytes as a PNG file.
Uint8List encodePng(Uint8List rgba, int width, int height) {
  final stride = width * 4;
  final raw = Uint8List(height * (stride + 1));
  for (var y = 0; y < height; y++) {
    final to = y * (stride + 1);
    raw[to] = 0;
    raw.setRange(to + 1, to + 1 + stride, rgba, y * stride);
  }
  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  final out = BytesBuilder(copy: false)
    ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  _chunk(out, 'IHDR', header.buffer.asUint8List());
  _chunk(out, 'IDAT', Uint8List.fromList(ZLibCodec().encode(raw)));
  _chunk(out, 'IEND', Uint8List(0));
  return out.toBytes();
}

/// `data:image/png;base64,...` for [rgba].
String pngDataUrl(Uint8List rgba, int width, int height) =>
    'data:image/png;base64,${base64Encode(encodePng(rgba, width, height))}';

void _chunk(BytesBuilder out, String type, Uint8List data) {
  final length = ByteData(4)..setUint32(0, data.length);
  final typed = Uint8List.fromList([...type.codeUnits, ...data]);
  final crc = ByteData(4)..setUint32(0, _crc32(typed));
  out
    ..add(length.buffer.asUint8List())
    ..add(typed)
    ..add(crc.buffer.asUint8List());
}

final Uint32List _table = () {
  final table = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = switch (c & 1) {
        1 => 0xEDB88320 ^ (c >> 1),
        _ => c >> 1,
      };
    }
    table[n] = c;
  }
  return table;
}();

int _crc32(Uint8List bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc = _table[(crc ^ byte) & 0xFF] ^ (crc >> 8);
  }
  return crc ^ 0xFFFFFFFF;
}
