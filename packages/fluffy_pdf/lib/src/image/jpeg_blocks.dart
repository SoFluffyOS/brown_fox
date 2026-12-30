import 'dart:math' as math;
import 'dart:typed_data';

/// Turns the coefficients of a block into [size] by [size] pixels.
///
/// A smaller block than 8 by 8 is made from the low frequencies alone, which
/// is an image of that size of its own: nothing is decoded to be thrown away.
abstract final class BlockTransform {
  factory BlockTransform(int size) => switch (size) {
    8 => _Full(),
    4 => _Half(),
    2 => _Quarter(),
    1 => _Point(),
    _ => _AnySize(size),
  };

  BlockTransform._(this.size);

  final int size;

  /// Writes the pixels of [block] to [out] from [at] on. The last coefficient
  /// that is not zero was number [last] in the order of the file.
  void write(Int32List block, int last, Uint8List out, int at, int stride);

  /// A block of one level.
  void fill(int level, Uint8List out, int at, int stride) {
    final value = jpegClamp[(((level + 4) >> 3) + 128 + 512) & 2047];
    final end = at + stride * size;
    for (var row = at; row < end; row += stride) {
      for (var x = 0; x < size; x++) {
        out[row + x] = value;
      }
    }
  }
}

/// Bytes for the numbers from -512 to 1535, as damaged files have any.
final Uint8List jpegClamp = Uint8List(2048)
  ..setAll(512, [for (var i = 0; i < 256; i++) i])
  ..fillRange(768, 2048, 255);

final class _Point extends BlockTransform {
  _Point() : super._(1);

  @override
  void write(Int32List block, int last, Uint8List out, int at, int stride) =>
      out[at] = jpegClamp[(((block[0] + 4) >> 3) + 640) & 2047];
}

final class _Quarter extends BlockTransform {
  _Quarter() : super._(2);

  @override
  void write(Int32List block, int last, Uint8List out, int at, int stride) {
    final left = block[0] + block[8];
    final right = block[1] + block[9];
    final left2 = block[0] - block[8];
    final right2 = block[1] - block[9];
    out[at] = jpegClamp[(((left + right + 4) >> 3) + 640) & 2047];
    out[at + 1] = jpegClamp[(((left - right + 4) >> 3) + 640) & 2047];
    out[at + stride] = jpegClamp[(((left2 + right2 + 4) >> 3) + 640) & 2047];
    out[at + stride + 1] =
        jpegClamp[(((left2 - right2 + 4) >> 3) + 640) & 2047];
  }
}

final class _Half extends BlockTransform {
  _Half() : super._(4);

  final Int32List _middle = Int32List(16);

  // Cosines, times 4096: of the even terms, and of the odd ones.
  static const int _even = 1448;
  static const int _odd1 = 1892;
  static const int _odd3 = 784;

  @override
  void write(Int32List block, int last, Uint8List out, int at, int stride) {
    final middle = _middle;
    for (var x = 0; x < 4; x++) {
      final a = block[x];
      final b = block[x + 8];
      final c = block[x + 16];
      final d = block[x + 24];
      final sum = (a + c) * _even;
      final difference = (a - c) * _even;
      final outer = b * _odd1 + d * _odd3;
      final inner = b * _odd3 - d * _odd1;
      middle[x] = (sum + outer) >> 6;
      middle[x + 4] = (difference + inner) >> 6;
      middle[x + 8] = (difference - inner) >> 6;
      middle[x + 12] = (sum - outer) >> 6;
    }
    var to = at;
    for (var row = 0; row < 16; row += 4, to += stride) {
      final a = middle[row];
      final b = middle[row + 1];
      final c = middle[row + 2];
      final d = middle[row + 3];
      final sum = (a + c) * _even + _center;
      final difference = (a - c) * _even + _center;
      final outer = b * _odd1 + d * _odd3;
      final inner = b * _odd3 - d * _odd1;
      out[to] = jpegClamp[((sum + outer) >> 18) & 2047];
      out[to + 1] = jpegClamp[((difference + inner) >> 18) & 2047];
      out[to + 2] = jpegClamp[((difference - inner) >> 18) & 2047];
      out[to + 3] = jpegClamp[((sum - outer) >> 18) & 2047];
    }
  }

  /// Half a step for rounding, and the middle level of [jpegClamp].
  static const int _center = (1 << 17) + (640 << 18);
}

final class _Full extends BlockTransform {
  _Full() : super._(8);

  final Int32List _middle = Int32List(64);

  static const int _center = (1 << 16) + (640 << 17);

  // The transform of Loeffler, Ligtenberg and Moschytz with 11
  // multiplications, which libjpeg uses too. The numbers are times 4096.
  @override
  void write(Int32List block, int last, Uint8List out, int at, int stride) {
    final middle = _middle;
    for (var x = 0; x < 8; x++) {
      final s0 = block[x];
      final s1 = block[x + 8];
      final s2 = block[x + 16];
      final s3 = block[x + 24];
      final s4 = block[x + 32];
      final s5 = block[x + 40];
      final s6 = block[x + 48];
      final s7 = block[x + 56];
      if (s1 | s2 | s3 | s4 | s5 | s6 | s7 == 0) {
        final level = s0 << 2;
        middle[x] = level;
        middle[x + 8] = level;
        middle[x + 16] = level;
        middle[x + 24] = level;
        middle[x + 32] = level;
        middle[x + 40] = level;
        middle[x + 48] = level;
        middle[x + 56] = level;
        continue;
      }
      final e = (s2 + s6) * 2217;
      final e2 = e - s6 * 7567;
      final e3 = e + s2 * 3135;
      final e0 = (s0 + s4) << 12;
      final e1 = (s0 - s4) << 12;
      final x0 = e0 + e3 + 512;
      final x3 = e0 - e3 + 512;
      final x1 = e1 + e2 + 512;
      final x2 = e1 - e2 + 512;
      final p5 = (s7 + s3 + s5 + s1) * 4816;
      final p1 = p5 - (s7 + s1) * 3685;
      final p2 = p5 - (s5 + s3) * 10497;
      final p3 = (s7 + s3) * -8034;
      final p4 = (s5 + s1) * -1597;
      final t3 = s1 * 6149 + p1 + p4;
      final t2 = s3 * 12586 + p2 + p3;
      final t1 = s5 * 8410 + p2 + p4;
      final t0 = s7 * 1223 + p1 + p3;
      middle[x] = (x0 + t3) >> 10;
      middle[x + 56] = (x0 - t3) >> 10;
      middle[x + 8] = (x1 + t2) >> 10;
      middle[x + 48] = (x1 - t2) >> 10;
      middle[x + 16] = (x2 + t1) >> 10;
      middle[x + 40] = (x2 - t1) >> 10;
      middle[x + 24] = (x3 + t0) >> 10;
      middle[x + 32] = (x3 - t0) >> 10;
    }
    final clamp = jpegClamp;
    var to = at;
    for (var row = 0; row < 64; row += 8, to += stride) {
      final s0 = middle[row];
      final s1 = middle[row + 1];
      final s2 = middle[row + 2];
      final s3 = middle[row + 3];
      final s4 = middle[row + 4];
      final s5 = middle[row + 5];
      final s6 = middle[row + 6];
      final s7 = middle[row + 7];
      final e = (s2 + s6) * 2217;
      final e2 = e - s6 * 7567;
      final e3 = e + s2 * 3135;
      final e0 = ((s0 + s4) << 12) + _center;
      final e1 = ((s0 - s4) << 12) + _center;
      final x0 = e0 + e3;
      final x3 = e0 - e3;
      final x1 = e1 + e2;
      final x2 = e1 - e2;
      final p5 = (s7 + s3 + s5 + s1) * 4816;
      final p1 = p5 - (s7 + s1) * 3685;
      final p2 = p5 - (s5 + s3) * 10497;
      final p3 = (s7 + s3) * -8034;
      final p4 = (s5 + s1) * -1597;
      final t3 = s1 * 6149 + p1 + p4;
      final t2 = s3 * 12586 + p2 + p3;
      final t1 = s5 * 8410 + p2 + p4;
      final t0 = s7 * 1223 + p1 + p3;
      out[to + 7] = clamp[((x0 - t3) >> 17) & 2047];
      out[to] = clamp[((x0 + t3) >> 17) & 2047];
      out[to + 1] = clamp[((x1 + t2) >> 17) & 2047];
      out[to + 6] = clamp[((x1 - t2) >> 17) & 2047];
      out[to + 2] = clamp[((x2 + t1) >> 17) & 2047];
      out[to + 5] = clamp[((x2 - t1) >> 17) & 2047];
      out[to + 3] = clamp[((x3 + t0) >> 17) & 2047];
      out[to + 4] = clamp[((x3 - t0) >> 17) & 2047];
    }
  }
}

/// The sizes that have no shortcut: 3, 5, 6 and 7.
final class _AnySize extends BlockTransform {
  _AnySize(super.size) : super._() {
    for (var x = 0; x < size; x++) {
      for (var u = 0; u < size; u++) {
        final weight = switch (u) {
          0 => math.sqrt(1 / 8),
          _ => 0.5,
        };
        _cosines[x * size + u] =
            (weight * math.cos((2 * x + 1) * u * math.pi / (2 * size)) * 4096)
                .round();
      }
    }
  }

  final Int32List _cosines = Int32List(64);
  final Int32List _middle = Int32List(64);

  @override
  void write(Int32List block, int last, Uint8List out, int at, int stride) {
    final size = this.size;
    final cosines = _cosines;
    final middle = _middle;
    for (var y = 0; y < size; y++) {
      for (var u = 0; u < size; u++) {
        var sum = 32;
        for (var v = 0; v < size; v++) {
          sum += block[v * 8 + u] * cosines[y * size + v];
        }
        middle[y * size + u] = sum >> 6;
      }
    }
    for (var y = 0; y < size; y++) {
      final to = at + y * stride;
      for (var x = 0; x < size; x++) {
        var sum = _Half._center;
        for (var u = 0; u < size; u++) {
          sum += middle[y * size + u] * cosines[x * size + u];
        }
        out[to + x] = jpegClamp[(sum >> 18) & 2047];
      }
    }
  }
}
