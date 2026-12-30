import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/image/image_data.dart';
import 'package:fluffy_pdf/src/image/jpeg_index.dart';
import 'package:fluffy_pdf/src/image/jpeg_strip.dart';
import 'package:flutter_test/flutter_test.dart';

const _folder = 'test/fixtures/jpeg';

JpegIndex _index(Uint8List bytes) {
  final index = JpegIndex.read(bytes);
  if (index == null) throw StateError('no index');
  return index;
}

/// The part of [index] between the given sides, at [eighths] of the size.
Uint8List _decode(
  JpegIndex index,
  int eighths, {
  int left = 0,
  int top = 0,
  int? right,
  int? bottom,
}) {
  final end = bottom ?? photoSize(index.height, eighths);
  final unitHeight = index.blocksDown * eighths;
  final from = top ~/ unitHeight;
  final to = math.min(index.unitsHigh, (end + unitHeight - 1) ~/ unitHeight);
  index.extend(to);
  return decodeJpegStrip(
    index.strip(from, to, left ~/ (index.blocksAcross * eighths)),
    eighths: eighths,
    left: left,
    top: top,
    right: right ?? photoSize(index.width, eighths),
    bottom: end,
  );
}

void main() {
  const names = ['gray', 'full', 'half', 'quarter', 'restarts'];

  for (final name in names) {
    final bytes = File('$_folder/$name.jpg').readAsBytesSync();

    test('$name.jpg has the pixels of libjpeg-turbo', () {
      final expected = zlib.decode(
        File('$_folder/$name.rgb.z').readAsBytesSync(),
      );
      final pixels = _decode(_index(bytes), 8);
      expect(pixels.length, expected.length ~/ 3 * 4);
      var sum = 0;
      for (var i = 0; i < expected.length; i++) {
        sum += (pixels[i ~/ 3 * 4 + i % 3] - expected[i]).abs();
      }
      // Coarse colors are not smoothed, so their edges differ a little.
      final limit = switch (name) {
        'gray' || 'full' => 0.1,
        _ => 3,
      };
      expect(sum / expected.length, lessThan(limit));
    });

    test('any part of $name.jpg is that part of the whole', () {
      final random = math.Random(1);
      for (final eighths in [1, 2, 3, 4, 5, 6, 7, 8]) {
        final whole = _decode(_index(bytes), eighths);
        final index = _index(bytes);
        final width = photoSize(index.width, eighths);
        final height = photoSize(index.height, eighths);
        for (var i = 0; i < 20; i++) {
          final left = random.nextInt(width);
          final top = random.nextInt(height);
          final right = left + 1 + random.nextInt(width - left);
          final bottom = top + 1 + random.nextInt(height - top);
          final part = _decode(
            index,
            eighths,
            left: left,
            top: top,
            right: right,
            bottom: bottom,
          );
          var different = 0;
          for (var y = top; y < bottom; y++) {
            for (var at = 0; at < (right - left) * 4; at++) {
              final expected = whole[(y * width + left) * 4 + at];
              final actual = part[(y - top) * (right - left) * 4 + at];
              if (actual != expected) different++;
            }
          }
          expect(
            different,
            0,
            reason: 'at $eighths/8, from $left, $top to $right, $bottom',
          );
        }
      }
    });
  }

  test('leaves progressive files to others', () {
    final bytes = File('$_folder/progressive.jpg').readAsBytesSync();
    expect(JpegIndex.read(bytes), isNull);
  });

  test('survives damage', () {
    final random = math.Random(2);
    for (final name in names) {
      final bytes = File('$_folder/$name.jpg').readAsBytesSync();
      for (var i = 0; i < 150; i++) {
        final broken = Uint8List.fromList(bytes);
        for (var n = 0; n < 3; n++) {
          broken[random.nextInt(broken.length)] = random.nextInt(256);
        }
        final part = switch (i.isEven) {
          true => broken,
          false => broken.sublist(0, random.nextInt(broken.length)),
        };
        final index = JpegIndex.read(part);
        if (index == null || index.width * index.height > 1 << 20) continue;
        _decode(index, 1 + random.nextInt(8));
      }
    }
  });
}
