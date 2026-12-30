import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/image/arithmetic_decoder.dart';

/// Pixels of 0 and 1, a byte each. There are two empty rows above and eight
/// empty columns on the right, so contexts can be read without checks.
final class Jbig2Bitmap {
  factory Jbig2Bitmap(int width, int height) {
    if (width < 0 || height < 0 || width * height > 1 << 27) {
      throw const FormatException('JBIG2 bitmap too large');
    }
    return Jbig2Bitmap._(width, height, Uint8List((width + 8) * (height + 2)));
  }

  Jbig2Bitmap._(this.width, this.height, this.pixels);

  final int width;
  final int height;
  final Uint8List pixels;

  int get stride => width + 8;

  /// Where the row [y] starts in [pixels].
  int row(int y) => (y + 2) * stride;

  int at(int x, int y) {
    if (x < 0 || y < 0 || x >= width || y >= height) return 0;
    return pixels[row(y) + x];
  }

  void fill(int value) {
    for (var y = 0; y < height; y++) {
      pixels.fillRange(row(y), row(y) + width, value);
    }
  }

  /// Puts [other] at ([x], [y]). [operator] is 0 for or, 1 for and, 2 for
  /// exclusive or, 3 for its opposite and 4 to replace.
  void combine(Jbig2Bitmap other, int x, int y, int operator) {
    final left = math.max(0, -x);
    final right = math.min(other.width, width - x);
    final bottom = math.min(other.height, height - y);
    for (var from = math.max(0, -y); from < bottom; from++) {
      final source = other.row(from);
      final target = row(y + from) + x;
      for (var i = left; i < right; i++) {
        final value = other.pixels[source + i];
        final old = pixels[target + i];
        pixels[target + i] = switch (operator) {
          0 => old | value,
          1 => old & value,
          2 => old ^ value,
          3 => 1 - (old ^ value),
          _ => value,
        };
      }
    }
  }

  Jbig2Bitmap crop(int x, int y, int width, int height) =>
      Jbig2Bitmap(width, height)..combine(this, -x, -y, 4);
}

/// Where a template finds the pixels of its context: how many are left of the
/// pixel, then the lowest bit and the rightmost column of the row above and
/// of the one above that. The movable pixels are where they usually are.
const List<({int left, int near, int nearTo, int far, int farTo, int size})>
_shapes = [
  (left: 4, near: 4, nearTo: 3, far: 11, farTo: 2, size: 16),
  (left: 3, near: 3, nearTo: 3, far: 9, farTo: 2, size: 13),
  (left: 2, near: 2, nearTo: 2, far: 7, farTo: 1, size: 10),
  (left: 4, near: 4, nearTo: 2, far: 10, farTo: -1, size: 10),
];

/// The usual places of the movable pixels, x and y, and their bits.
const List<List<int>> usualPlaces = [
  [3, -1, -3, -1, 2, -2, -2, -2],
  [3, -1],
  [2, -1],
  [2, -1],
];
const List<List<int>> _movableBits = [
  [4, 10, 11, 15],
  [3],
  [2],
  [4],
];
const List<int> _sameRowContexts = [0x9B25, 0x0795, 0x00E5, 0x0195];

/// Decodes the pixels of a generic region. ITU-T T.88, 6.2.
Jbig2Bitmap decodeGeneric(
  ArithmeticDecoder decoder,
  Uint8List contexts, {
  required int width,
  required int height,
  required int template,
  required List<int> places,
  bool repeatsRows = false,
  Jbig2Bitmap? skip,
}) {
  final bitmap = Jbig2Bitmap(width, height);
  final pixels = bitmap.pixels;
  final shape = _shapes[template];
  final nearBit = shape.near;
  final nearTo = shape.nearTo;
  final farBit = shape.far;
  final farTo = shape.farTo;
  final hasFar = farTo >= 0;
  final keep =
      ((1 << shape.size) - 1) &
      ~(1 << (shape.left - 1)) &
      ~(1 << (farBit - 1)) &
      ~(1 << (shape.size - 1));
  final usual = usualPlaces[template];
  final moved = <(int, int, int)>[];
  var fixed = -1;
  for (final (i, bit) in _movableBits[template].indexed) {
    final x = places[i * 2];
    final y = places[i * 2 + 1];
    if (x == usual[i * 2] && y == usual[i * 2 + 1]) continue;
    moved.add((x, y, bit));
    fixed &= ~(1 << bit);
  }

  var isRepeated = false;
  for (var y = 0; y < height; y++) {
    final row = bitmap.row(y);
    final near = row - bitmap.stride;
    final far = near - bitmap.stride;
    if (repeatsRows) {
      if (decoder.bit(contexts, _sameRowContexts[template]) == 1) {
        isRepeated = !isRepeated;
      }
      if (isRepeated) {
        pixels.setRange(row, row + width, pixels, near);
        continue;
      }
    }
    var context = 0;
    for (var x = 0; x <= nearTo; x++) {
      context |= pixels[near + x] << (nearBit + nearTo - x);
    }
    for (var x = 0; x <= farTo; x++) {
      context |= pixels[far + x] << (farBit + farTo - x);
    }
    final isPlain = moved.isEmpty && skip == null;
    for (var x = 0; x < width; x++) {
      var pixel = 0;
      if (isPlain) {
        pixel = decoder.bit(contexts, context);
      } else if (skip == null || skip.at(x, y) == 0) {
        var index = context & fixed;
        for (final (dx, dy, bit) in moved) {
          index |= bitmap.at(x + dx, y + dy) << bit;
        }
        pixel = decoder.bit(contexts, index);
      }
      pixels[row + x] = pixel;
      context =
          ((context & keep) << 1) |
          pixel |
          (pixels[near + x + 1 + nearTo] << nearBit);
      if (hasFar) context |= pixels[far + x + 1 + farTo] << farBit;
    }
  }
  return bitmap;
}

/// Decodes a bitmap as changes to [reference], which is moved by ([dx],
/// [dy]). ITU-T T.88, 6.3.
Jbig2Bitmap decodeRefinement(
  ArithmeticDecoder decoder,
  Uint8List contexts, {
  required int width,
  required int height,
  required int template,
  required Jbig2Bitmap reference,
  required int dx,
  required int dy,
  required List<int> places,
  bool predicts = false,
}) {
  final bitmap = Jbig2Bitmap(width, height);
  var isPredicted = false;
  for (var y = 0; y < height; y++) {
    if (predicts) {
      final context = 0x100 >> template;
      if (decoder.bit(contexts, context) == 1) isPredicted = !isPredicted;
    }
    final row = bitmap.row(y);
    final b = y - dy;
    for (var x = 0; x < width; x++) {
      final a = x - dx;
      final center = reference.at(a, b);
      if (isPredicted && _isFlat(reference, a, b, center)) {
        bitmap.pixels[row + x] = center;
        continue;
      }
      final common =
          bitmap.at(x - 1, y) |
          (bitmap.at(x + 1, y - 1) << 1) |
          (bitmap.at(x, y - 1) << 2) |
          (reference.at(a + 1, b + 1) << 4) |
          (reference.at(a, b + 1) << 5);
      final context = switch (template) {
        0 =>
          common |
              (bitmap.at(x + places[0], y + places[1]) << 3) |
              (reference.at(a - 1, b + 1) << 6) |
              (reference.at(a + 1, b) << 7) |
              (center << 8) |
              (reference.at(a - 1, b) << 9) |
              (reference.at(a + 1, b - 1) << 10) |
              (reference.at(a, b - 1) << 11) |
              (reference.at(a + places[2], b + places[3]) << 12),
        _ =>
          common |
              (bitmap.at(x - 1, y - 1) << 3) |
              (reference.at(a + 1, b) << 6) |
              (center << 7) |
              (reference.at(a - 1, b) << 8) |
              (reference.at(a, b - 1) << 9),
      };
      bitmap.pixels[row + x] = decoder.bit(contexts, context);
    }
  }
  return bitmap;
}

bool _isFlat(Jbig2Bitmap bitmap, int x, int y, int value) {
  for (var dy = -1; dy <= 1; dy++) {
    for (var dx = -1; dx <= 1; dx++) {
      if (bitmap.at(x + dx, y + dy) != value) return false;
    }
  }
  return true;
}
