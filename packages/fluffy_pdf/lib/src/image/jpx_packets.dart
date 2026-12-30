import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/image/jpx_block.dart';

int ceilDivide(int a, int b) => (a + b - 1) ~/ b;

int ceilShift(int a, int bits) => (a + (1 << bits) - 1) >> bits;

/// Reads the headers of packets, which skip a bit after each full byte.
final class PacketBits {
  PacketBits(this.bytes, this.at, this.end);

  final Uint8List bytes;
  int at;
  final int end;
  int _byte = 0;
  int _left = 0;

  int bit() {
    if (_left == 0) {
      final wasFull = _byte == 0xFF;
      if (at >= end) throw const FormatException('cut');
      _byte = bytes[at++];
      _left = switch (wasFull) {
        true => 7,
        false => 8,
      };
    }
    return (_byte >> --_left) & 1;
  }

  int bits(int count) {
    var value = 0;
    for (var i = 0; i < count; i++) {
      value = value << 1 | bit();
    }
    return value;
  }

  /// Goes to the next whole byte.
  void align() {
    if (_byte == 0xFF && at < end) at++;
    _byte = 0;
    _left = 0;
  }
}

/// Numbers of a grid, written as the least of ever larger squares.
final class TagTree {
  TagTree(int width, int height) {
    var w = width;
    var h = height;
    while (true) {
      _widths.add(w);
      _values.add(Int32List(w * h)..fillRange(0, w * h, 1 << 30));
      _lows.add(Int32List(w * h));
      if (w <= 1 && h <= 1) break;
      w = (w + 1) >> 1;
      h = (h + 1) >> 1;
    }
  }

  final List<int> _widths = [];
  final List<Int32List> _values = [];
  final List<Int32List> _lows = [];

  /// Whether the number at [x], [y] is less than [limit].
  bool isLess(PacketBits bits, int x, int y, int limit) {
    var low = 0;
    for (var level = _widths.length - 1; level >= 0; level--) {
      final at = (y >> level) * _widths[level] + (x >> level);
      final lows = _lows[level];
      final values = _values[level];
      low = math.max(low, lows[at]);
      while (low < limit && low < values[at]) {
        if (bits.bit() == 1) {
          values[at] = low;
        } else {
          low++;
        }
      }
      lows[at] = low;
    }
    return _values[0][y * _widths[0] + x] < limit;
  }
}

/// A rectangle of coefficients that is coded on its own.
final class CodeBlock {
  CodeBlock(this.left, this.top, this.right, this.bottom);

  /// Where it is, in the coordinates of its band.
  final int left;
  final int top;
  final int right;
  final int bottom;

  bool isIncluded = false;
  int zeroPlanes = 0;
  int lengthBits = 3;
  int passes = 0;
  final List<BlockSegment> segments = [];
}

/// The blocks of one band in a precinct.
final class BlockGrid {
  BlockGrid(this.width, this.blocks)
    : inclusion = TagTree(width, blocks.length ~/ math.max(1, width)),
      planes = TagTree(width, blocks.length ~/ math.max(1, width));

  final int width;
  final List<CodeBlock> blocks;
  final TagTree inclusion;
  final TagTree planes;
}

/// The part of a resolution that a packet is about.
final class Precinct {
  Precinct(
    this.component,
    this.level,
    this.index,
    this.x,
    this.y,
    this.grids,
    this.style,
  );

  final int component;
  final int level;
  final int index;

  /// Where it starts in the whole image.
  final int x;
  final int y;
  final List<BlockGrid> grids;

  /// The [BlockStyle] of its blocks.
  final int style;

  /// The next layer to come.
  int layer = 0;

  /// Reads the packet of the next layer from [at] on and returns where it
  /// ends.
  int read(
    Uint8List bytes,
    int at,
    int end, {
    required bool hasEnds,
  }) {
    var from = at;
    if (from + 6 <= end && bytes[from] == 0xFF && bytes[from + 1] == 0x91) {
      from += 6;
    }
    final bits = PacketBits(bytes, from, end);
    final found = <(BlockSegment, int)>[];
    if (bits.bit() == 1) {
      for (final grid in grids) {
        for (final (i, block) in grid.blocks.indexed) {
          _readBlock(bits, grid, block, i % grid.width, i ~/ grid.width, found);
        }
      }
    }
    bits.align();
    from = bits.at;
    if (hasEnds &&
        from + 2 <= end &&
        bytes[from] == 0xFF &&
        bytes[from + 1] == 0x92) {
      from += 2;
    }
    for (final (segment, length) in found) {
      final to = math.min(end, from + length);
      segment.add(bytes, from, to);
      from = to;
    }
    layer++;
    return from;
  }

  void _readBlock(
    PacketBits bits,
    BlockGrid grid,
    CodeBlock block,
    int x,
    int y,
    List<(BlockSegment, int)> found,
  ) {
    if (block.isIncluded) {
      if (bits.bit() == 0) return;
    } else {
      if (!grid.inclusion.isLess(bits, x, y, layer + 1)) return;
      block.isIncluded = true;
      var planes = 0;
      while (!grid.planes.isLess(bits, x, y, planes + 1)) {
        if (++planes > 80) throw const FormatException('planes');
      }
      block.zeroPlanes = planes;
    }
    var passes = _passes(bits);
    while (bits.bit() == 1) {
      if (++block.lengthBits > 32) throw const FormatException('length');
    }
    while (passes > 0) {
      var segment = block.segments.lastOrNull;
      if (segment == null || segment.passes >= segment.limit) {
        segment = BlockSegment(_limit(block.passes));
        block.segments.add(segment);
      }
      final count = math.min(passes, segment.limit - segment.passes);
      final length = bits.bits(block.lengthBits + count.bitLength - 1);
      segment.passes += count;
      block.passes += count;
      passes -= count;
      found.add((segment, length));
    }
  }

  /// How many passes a segment that starts at [pass] can have.
  int _limit(int pass) {
    if (style & BlockStyle.terminate != 0) return 1;
    if (style & BlockStyle.bypass == 0) return 1 << 20;
    if (pass < 10) return 10 - pass;
    return switch ((pass - 10) % 3) {
      0 => 2,
      _ => 1,
    };
  }

  static int _passes(PacketBits bits) {
    if (bits.bit() == 0) return 1;
    if (bits.bit() == 0) return 2;
    final few = bits.bits(2);
    if (few < 3) return 3 + few;
    final some = bits.bits(5);
    if (some < 31) return 6 + some;
    return 37 + bits.bits(7);
  }
}
