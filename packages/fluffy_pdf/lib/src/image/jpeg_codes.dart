import 'dart:typed_data';

/// The order in which a JPEG file stores the 64 coefficients of a block, with
/// room for damaged files that run past the end.
final Uint8List jpegOrder = Uint8List(80)
  ..setAll(0, const [
    0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, //
    12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28,
    35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51,
    58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63,
  ])
  ..fillRange(64, 80, 63);

/// How many bits the tables look at.
const int codeBits = 11;

/// A Huffman table as tables for the next [codeBits] bits.
final class JpegCodes {
  JpegCodes(this.counts, this.symbols) {
    var code = 0;
    var index = 0;
    for (var size = 1; size <= 16; size++) {
      _firstCode[size] = code;
      _firstIndex[size] = index;
      final count = counts[size - 1];
      for (var i = 0; i < count && index < symbols.length; i++) {
        if (size <= codeBits) {
          final start = code << (codeBits - size);
          final end = start + (1 << (codeBits - size));
          if (end <= 1 << codeBits) {
            entries.fillRange(start, end, (symbols[index] << 5) | size);
          }
        }
        code++;
        index++;
      }
      _lastCode[size] = code;
      code <<= 1;
    }
  }

  /// How many codes there are of each length, and what they stand for.
  final Uint8List counts;
  final Uint8List symbols;

  /// `symbol << 5 | length`, or 0 for a longer code.
  final Uint16List entries = Uint16List(1 << codeBits);
  final Int32List _firstCode = Int32List(17);
  final Int32List _lastCode = Int32List(17);
  final Int32List _firstIndex = Int32List(17);

  /// The entry of a code that is longer than the tables, by the next 16 bits.
  int long(int next) {
    for (var size = codeBits + 1; size <= 16; size++) {
      final code = next >> (16 - size);
      if (code >= _lastCode[size]) continue;
      final index = _firstIndex[size] + code - _firstCode[size];
      if (index < 0 || index >= symbols.length) break;
      return (symbols[index] << 5) | size;
    }
    // Damaged. Ends the block.
    return 16;
  }

  /// Whole coefficients: `value << 9 | run << 5 | length`, or 0 if the code
  /// and its value do not both fit.
  late final Int32List values = _values();

  Int32List _values() {
    final values = Int32List(1 << codeBits);
    for (var next = 0; next < values.length; next++) {
      final entry = entries[next];
      final length = entry & 31;
      final size = (entry >> 5) & 15;
      if (size == 0 || length + size > codeBits) continue;
      final bits = (next >> (codeBits - length - size)) & ((1 << size) - 1);
      final value = extend(bits, size);
      values[next] = (value << 9) | ((entry >> 9) << 5) | (length + size);
    }
    return values;
  }

  /// As many coefficients as fit, to be skipped: whether the block ends after
  /// them in bit 11, how many places they take from bit 4 on, and their bits.
  late final Uint16List skips = _skips();

  static const int skipEnds = 1 << 11;

  Uint16List _skips() {
    final skips = Uint16List(1 << codeBits);
    for (var next = 0; next < skips.length; next++) {
      var used = 0;
      var places = 0;
      var ends = 0;
      while (true) {
        final entry = entries[(next << used) & ((1 << codeBits) - 1)];
        final length = (entry & 31) + ((entry >> 5) & 15);
        if (entry == 0 || used + length > codeBits) break;
        used += length;
        final symbol = entry >> 5;
        if (symbol == 0) {
          ends = skipEnds;
          break;
        }
        places += (symbol >> 4) + 1;
        if (places > 63) break;
      }
      if (places <= 63) skips[next] = ends | (places << 4) | used;
    }
    return skips;
  }

  /// The number that [size] bits stand for.
  @pragma('vm:prefer-inline')
  static int extend(int bits, int size) {
    if (bits >= 1 << (size - 1)) return bits;
    return bits - (1 << size) + 1;
  }
}
