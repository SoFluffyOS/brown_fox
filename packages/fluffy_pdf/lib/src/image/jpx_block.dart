import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/image/arithmetic_decoder.dart';

/// How the bits of a code block are written. ITU-T T.800, table A.19.
abstract final class BlockStyle {
  static const int bypass = 1;
  static const int reset = 2;
  static const int terminate = 4;
  static const int causal = 8;
  static const int symbols = 32;
}

/// Coded bytes of some passes of a block that are decoded in one go.
final class BlockSegment {
  BlockSegment(this.limit);

  /// The most passes it can hold.
  final int limit;
  int passes = 0;

  /// The bytes from [start] to [end] of [bytes].
  Uint8List bytes = Uint8List(0);
  int start = 0;
  int end = 0;

  void add(Uint8List source, int from, int to) {
    if (from >= to) return;
    if (start == end) {
      bytes = source;
      start = from;
      end = to;
      return;
    }
    final joined = Uint8List(end - start + to - from)
      ..setRange(0, end - start, bytes, start)
      ..setRange(end - start, end - start + to - from, source, from);
    bytes = joined;
    start = 0;
    end = joined.length;
  }
}

// What is known about a coefficient: which neighbours have a value, which of
// those are negative, and what happened to itself.
const int _northEast = 1;
const int _southEast = 2;
const int _southWest = 4;
const int _northWest = 8;
const int _north = 16;
const int _east = 32;
const int _south = 64;
const int _west = 128;
const int _northMinus = 256;
const int _eastMinus = 512;
const int _southMinus = 1024;
const int _westMinus = 2048;
const int _found = 4096;
const int _refined = 8192;
const int _visited = 16384;

const int _around = 255;
const int _notBelow = ~(_south | _southEast | _southWest | _southMinus);

const int _signContext = 9;
const int _refineContext = 14;
const int _runContext = 17;
const int _evenContext = 18;

int _count(int flags, int a, int b) =>
    switch (flags & a) {
      0 => 0,
      _ => 1,
    } +
    switch (flags & b) {
      0 => 0,
      _ => 1,
    };

/// The context of a coefficient without a value by its neighbours, for each of
/// the bands LL, HL, LH and HH. Table D.1.
final Uint8List _zeroContexts = () {
  final table = Uint8List(1024);
  for (var flags = 0; flags < 256; flags++) {
    final across = _count(flags, _west, _east);
    final down = _count(flags, _north, _south);
    final diagonal =
        _count(flags, _northEast, _southEast) +
        _count(flags, _northWest, _southWest);
    int straight(int h, int v) => switch ((h, v, diagonal)) {
      (2, _, _) => 8,
      (1, > 0, _) => 7,
      (1, _, > 0) => 6,
      (1, _, _) => 5,
      (_, 2, _) => 4,
      (_, 1, _) => 3,
      (_, _, > 1) => 2,
      _ => diagonal,
    };
    table[flags] = table[512 + flags] = straight(across, down);
    table[256 + flags] = straight(down, across);
    final sum = across + down;
    table[768 + flags] = switch (diagonal) {
      > 2 => 8,
      2 when sum > 0 => 7,
      2 => 6,
      1 when sum > 1 => 5,
      1 => 3 + sum,
      _ when sum > 1 => 2,
      _ => sum,
    };
  }
  return table;
}();

/// The context of a sign by bits 4 to 11 of the flags, and in the top bit
/// whether the sign is turned around. Table D.3.
final Uint8List _signContexts = () {
  final table = Uint8List(256);
  for (var bits = 0; bits < 256; bits++) {
    final flags = bits << 4;
    int sign(int has, int isMinus) {
      if (flags & has == 0) return 0;
      if (flags & isMinus == 0) return 1;
      return -1;
    }

    final h = (sign(_west, _westMinus) + sign(_east, _eastMinus)).clamp(-1, 1);
    final v = (sign(_north, _northMinus) + sign(_south, _southMinus)).clamp(
      -1,
      1,
    );
    table[bits] = switch ((h, v)) {
      (1, 1) => 4,
      (1, 0) => 3,
      (1, -1) => 2,
      (0, 1) => 1,
      (0, 0) => 0,
      (0, -1) => 1 | 128,
      (-1, 1) => 2 | 128,
      (-1, 0) => 3 | 128,
      _ => 4 | 128,
    };
  }
  return table;
}();

/// Decodes the coefficients of code blocks, a bit plane at a time.
final class BlockDecoder {
  Int32List _values = Int32List(4096);
  Uint16List _flags = Uint16List(66 * 66);
  final Uint8List _contexts = Uint8List(19);
  int _width = 0;
  int _height = 0;
  int _stride = 0;
  int _band = 0;
  int _style = 0;

  // Bits that were written as they are.
  Uint8List _raw = Uint8List(0);
  int _rawAt = 0;
  int _rawEnd = 0;
  int _rawByte = 0;
  int _rawLeft = 0;

  void _resetContexts() {
    _contexts
      ..fillRange(0, 19, 0)
      ..[0] = 4 << 1
      ..[_runContext] = 3 << 1
      ..[_evenContext] = 46 << 1;
  }

  /// Decodes a block of [width] by [height] coefficients in a band of the kind
  /// [band]: 0 for LL, 1 for HL, 2 for LH and 3 for HH. [planes] are the bit
  /// planes that are not all zeros.
  ///
  /// The values are twice what they stand for, so that there is room for the
  /// half of what was cut off. They are good until the next call.
  Int32List decode(
    List<BlockSegment> segments, {
    required int width,
    required int height,
    required int band,
    required int planes,
    required int style,
  }) {
    _width = width;
    _height = height;
    _stride = width + 2;
    _band = band << 8;
    _style = style;
    final size = width * height;
    if (_values.length < size) _values = Int32List(size);
    _values.fillRange(0, size, 0);
    final flagCount = _stride * (height + 2);
    if (_flags.length < flagCount) _flags = Uint16List(flagCount);
    _flags.fillRange(0, flagCount, 0);
    _resetContexts();
    var plane = planes;
    var kind = 2;
    for (final segment in segments) {
      if (segment.passes == 0) continue;
      final isRaw =
          style & BlockStyle.bypass != 0 && plane <= planes - 4 && kind < 2;
      final bits = ArithmeticDecoder(
        segment.bytes,
        segment.start,
        segment.end,
      );
      if (isRaw) {
        _raw = segment.bytes;
        _rawAt = segment.start;
        _rawEnd = segment.end;
        _rawByte = 0;
        _rawLeft = 0;
      }
      for (var pass = 0; pass < segment.passes; pass++) {
        if (plane < 1) return _values;
        final one = 1 << plane;
        switch (kind) {
          case 0:
            _spread(bits, one, isRaw: isRaw);
          case 1:
            _refine(bits, one, isRaw: isRaw);
          default:
            _clean(bits, one);
            if (style & BlockStyle.symbols != 0) {
              for (var i = 0; i < 4; i++) {
                bits.bit(_contexts, _evenContext);
              }
            }
        }
        if (style & BlockStyle.reset != 0) _resetContexts();
        if (++kind == 3) {
          kind = 0;
          plane--;
        }
      }
    }
    return _values;
  }

  int _rawBit() {
    if (_rawLeft == 0) {
      final before = _rawByte;
      _rawByte = 0xFF;
      if (_rawAt < _rawEnd) _rawByte = _raw[_rawAt++];
      _rawLeft = switch (before) {
        0xFF => 7,
        _ => 8,
      };
    }
    return (_rawByte >> --_rawLeft) & 1;
  }

  /// Gives the coefficient at [at], whose flags are at [f], its first bit.
  void _find(int at, int f, int value, int isMinus) {
    final flags = _flags;
    final stride = _stride;
    flags[f - stride - 1] |= _southEast;
    flags[f - stride + 1] |= _southWest;
    flags[f + stride - 1] |= _northEast;
    flags[f + stride + 1] |= _northWest;
    if (isMinus == 0) {
      _values[at] = value;
      flags[f - stride] |= _south;
      flags[f + stride] |= _north;
      flags[f - 1] |= _east;
      flags[f + 1] |= _west;
    } else {
      _values[at] = -value;
      flags[f - stride] |= _south | _southMinus;
      flags[f + stride] |= _north | _northMinus;
      flags[f - 1] |= _east | _eastMinus;
      flags[f + 1] |= _west | _westMinus;
    }
    flags[f] |= _found;
  }

  @pragma('vm:prefer-inline')
  int _sign(ArithmeticDecoder bits, int flags) {
    final context = _signContexts[(flags >> 4) & 255];
    final bit = bits.bit(_contexts, _signContext + (context & 127));
    return bit ^ (context >> 7);
  }

  /// Reads the bit of what has no value yet but neighbours that do.
  void _spread(ArithmeticDecoder bits, int one, {required bool isRaw}) {
    final flags = _flags;
    final contexts = _contexts;
    final zero = _zeroContexts;
    final isCausal = _style & BlockStyle.causal != 0;
    final value = one | (one >> 1);
    for (var top = 0; top < _height; top += 4) {
      final end = math.min(top + 4, _height);
      for (var x = 0; x < _width; x++) {
        for (var y = top; y < end; y++) {
          final f = (y + 1) * _stride + x + 1;
          var known = flags[f];
          if (isCausal && y == top + 3) known &= _notBelow;
          if (known & _around == 0 || known & _found != 0) continue;
          final int bit;
          if (isRaw) {
            bit = _rawBit();
          } else {
            bit = bits.bit(contexts, zero[_band + (known & _around)]);
          }
          if (bit == 1) {
            final int sign;
            if (isRaw) {
              sign = _rawBit();
            } else {
              sign = _sign(bits, known);
            }
            _find(y * _width + x, f, value, sign);
          }
          flags[f] |= _visited;
        }
      }
    }
  }

  /// Reads one more bit of what has a value already.
  void _refine(ArithmeticDecoder bits, int one, {required bool isRaw}) {
    final flags = _flags;
    final values = _values;
    final isCausal = _style & BlockStyle.causal != 0;
    final half = one >> 1;
    for (var top = 0; top < _height; top += 4) {
      final end = math.min(top + 4, _height);
      for (var x = 0; x < _width; x++) {
        for (var y = top; y < end; y++) {
          final f = (y + 1) * _stride + x + 1;
          var known = flags[f];
          if (known & (_found | _visited) != _found) continue;
          if (isCausal && y == top + 3) known &= _notBelow;
          final int bit;
          if (isRaw) {
            bit = _rawBit();
          } else {
            var context = _refineContext;
            if (known & _refined != 0) {
              context += 2;
            } else if (known & _around != 0) {
              context++;
            }
            bit = bits.bit(_contexts, context);
          }
          final at = y * _width + x;
          final value = values[at];
          if ((bit == 1) == (value > 0)) {
            values[at] = value + half;
          } else {
            values[at] = value - half;
          }
          flags[f] |= _refined;
        }
      }
    }
  }

  /// Reads the bits that the other passes left out.
  void _clean(ArithmeticDecoder bits, int one) {
    final flags = _flags;
    final contexts = _contexts;
    final zero = _zeroContexts;
    final stride = _stride;
    final isCausal = _style & BlockStyle.causal != 0;
    final value = one | (one >> 1);
    const busy = _found | _visited | _around;
    for (var top = 0; top < _height; top += 4) {
      final end = math.min(top + 4, _height);
      for (var x = 0; x < _width; x++) {
        var y = top;
        var f = (y + 1) * stride + x + 1;
        var isKnown = false;
        if (end - top == 4) {
          var last = flags[f + 3 * stride];
          if (isCausal) last &= _notBelow;
          final any =
              flags[f] | flags[f + stride] | flags[f + 2 * stride] | last;
          if (any & busy == 0) {
            // Four quiet ones in a row are one bit most of the time.
            if (bits.bit(contexts, _runContext) == 0) continue;
            final skip =
                bits.bit(contexts, _evenContext) * 2 +
                bits.bit(contexts, _evenContext);
            y += skip;
            f += skip * stride;
            isKnown = true;
          }
        }
        for (; y < end; y++, f += stride) {
          var known = flags[f];
          if (known & (_found | _visited) == 0) {
            if (isCausal && y == top + 3) known &= _notBelow;
            final isFound =
                isKnown ||
                bits.bit(contexts, zero[_band + (known & _around)]) == 1;
            isKnown = false;
            if (isFound) {
              _find(y * _width + x, f, value, _sign(bits, known));
            }
          }
          flags[f] &= ~_visited;
        }
      }
    }
  }
}
