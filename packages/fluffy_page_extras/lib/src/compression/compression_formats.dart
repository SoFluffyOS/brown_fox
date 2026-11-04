import 'dart:typed_data';

import 'package:fluffy_page_extras/src/compression/deflate.dart';
import 'package:fluffy_page_extras/src/compression/inflate.dart';

final List<int> _crcTable = _buildCrcTable();

List<int> _buildCrcTable() {
  final table = List<int>.filled(256, 0);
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
}

/// The CRC-32 gzip stores after the data.
int crc32(Uint8List data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc = _crcTable[(crc ^ byte) & 0xFF] ^ (crc >> 8);
  }
  return crc ^ 0xFFFFFFFF;
}

/// The Adler-32 checksum zlib stores after the data.
int adler32(Uint8List data) {
  var a = 1;
  var b = 0;
  for (final byte in data) {
    a = (a + byte) % 65521;
    b = (b + a) % 65521;
  }
  return (b << 16) | a;
}

/// The formats `CompressionStream` and `DecompressionStream` know.
const Set<String> compressionFormats = {'gzip', 'deflate', 'deflate-raw'};

void _word32(BytesBuilder out, int value, {required bool bigEndian}) {
  final bytes = [
    value & 0xFF,
    (value >> 8) & 0xFF,
    (value >> 16) & 0xFF,
    (value >> 24) & 0xFF,
  ];
  out.add(switch (bigEndian) {
    true => bytes.reversed.toList(),
    false => bytes,
  });
}

int _read32(Uint8List data, int at, {required bool bigEndian}) {
  final bytes = data.sublist(at, at + 4);
  final ordered = switch (bigEndian) {
    true => bytes.reversed.toList(),
    false => bytes,
  };
  return ordered[0] |
      (ordered[1] << 8) |
      (ordered[2] << 16) |
      (ordered[3] << 24);
}

/// Compresses [data] in [format]: `gzip`, `deflate` (zlib) or `deflate-raw`.
Uint8List compressBytes(String format, Uint8List data) {
  final raw = deflateRaw(data);
  final out = BytesBuilder(copy: false);
  switch (format) {
    case 'gzip':
      out.add(const [0x1F, 0x8B, 8, 0, 0, 0, 0, 0, 0, 3]);
      out.add(raw);
      _word32(out, crc32(data), bigEndian: false);
      _word32(out, data.length & 0xFFFFFFFF, bigEndian: false);
    case 'deflate':
      out.add(const [0x78, 0x9C]);
      out.add(raw);
      _word32(out, adler32(data), bigEndian: true);
    default:
      out.add(raw);
  }
  return out.takeBytes();
}

/// Decompresses [data] from [format], or throws an [InflateException].
Uint8List decompressBytes(String format, Uint8List data) {
  switch (format) {
    case 'gzip':
      return _gunzip(data);
    case 'deflate':
      if (data.length < 6) {
        throw const InflateException('unexpected end of compressed data');
      }
      final header = (data[0] << 8) | data[1];
      if (data[0] & 0x0F != 8 || header % 31 != 0 || data[1] & 0x20 != 0) {
        throw const InflateException('incorrect header check');
      }
      final inflated = inflateRaw(data, 2);
      final trailer = 2 + inflated.consumed;
      if (trailer + 4 > data.length) {
        throw const InflateException('unexpected end of compressed data');
      }
      if (_read32(data, trailer, bigEndian: true) != adler32(inflated.bytes)) {
        throw const InflateException('incorrect data check');
      }
      if (trailer + 4 != data.length) {
        throw const InflateException(
          'Junk found after end of compressed data.',
        );
      }
      return inflated.bytes;
    default:
      final inflated = inflateRaw(data);
      if (inflated.consumed != data.length) {
        throw const InflateException(
          'Junk found after end of compressed data.',
        );
      }
      return inflated.bytes;
  }
}

Uint8List _gunzip(Uint8List data) {
  final out = BytesBuilder(copy: false);
  var offset = 0;
  while (offset < data.length) {
    if (data.length - offset < 18 ||
        data[offset] != 0x1F ||
        data[offset + 1] != 0x8B) {
      throw InflateException(switch (offset == 0) {
        true => 'incorrect header check',
        false => 'Junk found after end of compressed data.',
      });
    }
    if (data[offset + 2] != 8) {
      throw const InflateException('unknown compression method');
    }
    final flags = data[offset + 3];
    var cursor = offset + 10;
    if (flags & 4 != 0) {
      cursor += 2 + (data[cursor] | (data[cursor + 1] << 8));
    }
    for (final bit in const [8, 16]) {
      if (flags & bit == 0) continue;
      while (cursor < data.length && data[cursor] != 0) {
        cursor++;
      }
      cursor++;
    }
    if (flags & 2 != 0) cursor += 2;
    if (cursor >= data.length) {
      throw const InflateException('unexpected end of compressed data');
    }
    final inflated = inflateRaw(data, cursor);
    final trailer = cursor + inflated.consumed;
    if (trailer + 8 > data.length) {
      throw const InflateException('unexpected end of compressed data');
    }
    if (_read32(data, trailer, bigEndian: false) != crc32(inflated.bytes)) {
      throw const InflateException('incorrect data check');
    }
    if (_read32(data, trailer + 4, bigEndian: false) !=
        inflated.bytes.length & 0xFFFFFFFF) {
      throw const InflateException('incorrect length check');
    }
    out.add(inflated.bytes);
    offset = trailer + 8;
  }
  return out.takeBytes();
}
