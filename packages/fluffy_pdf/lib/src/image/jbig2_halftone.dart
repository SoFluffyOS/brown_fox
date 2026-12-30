import 'dart:typed_data';

import 'package:fluffy_pdf/src/image/arithmetic_decoder.dart';
import 'package:fluffy_pdf/src/image/ccitt.dart';
import 'package:fluffy_pdf/src/image/jbig2_bitmap.dart';
import 'package:fluffy_pdf/src/image/jbig2_reader.dart';
import 'package:fluffy_pdf/src/image/jbig2_symbols.dart';

/// Decodes a dictionary of halftone patterns. ITU-T T.88, 6.7.
List<Jbig2Bitmap> readPatterns(Jbig2Reader reader) {
  final flags = reader.byte();
  final width = reader.byte();
  final height = reader.byte();
  final count = reader.word() + 1;
  if (count > 1 << 20) throw const FormatException('Too many JBIG2 patterns');
  final template = (flags >> 1) & 3;
  final data = reader.take(reader.left);
  final all = Jbig2Bitmap(count * width, height);
  final bitmap = switch (flags & 1) {
    1 => unpack(
      decodeGroup4(data, all.width, height).pixels,
      all.width,
      height,
    ),
    _ => decodeGeneric(
      ArithmeticDecoder(data, 0, data.length),
      Uint8List(1 << 16),
      width: all.width,
      height: height,
      template: template,
      places: [-width, 0, ...usualPlaces[template].skip(2)],
    ),
  };
  return [
    for (var i = 0; i < count; i++) bitmap.crop(i * width, 0, width, height),
  ];
}

/// Decodes a halftone region: a grid of patterns by how dark they are. ITU-T
/// T.88, 6.6.
Jbig2Bitmap readHalftone(
  Jbig2Reader reader,
  List<Jbig2Bitmap> patterns, {
  required int width,
  required int height,
}) {
  final flags = reader.byte();
  final isFax = flags & 1 == 1;
  final template = (flags >> 1) & 3;
  final columns = reader.word();
  final rows = reader.word();
  final left = reader.signedWord();
  final top = reader.signedWord();
  final stepX = reader.short();
  final stepY = reader.short();
  final region = Jbig2Bitmap(width, height);
  if (flags & 0x80 != 0) region.fill(1);
  if (patterns.isEmpty) return region;
  final cell = patterns.first;
  // Not shifted: JavaScript has no negative results for that.
  int x(int row, int column) =>
      ((left + row * stepY + column * stepX) / 256).floor();
  int y(int row, int column) =>
      ((top + row * stepX - column * stepY) / 256).floor();

  Jbig2Bitmap? skip;
  if (flags & 8 != 0) {
    final hidden = Jbig2Bitmap(columns, rows);
    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < columns; column++) {
        final px = x(row, column);
        final py = y(row, column);
        final isHidden =
            px + cell.width <= 0 ||
            px >= width ||
            py + cell.height <= 0 ||
            py >= height;
        if (isHidden) hidden.pixels[hidden.row(row) + column] = 1;
      }
    }
    skip = hidden;
  }

  // One plane for each bit of the index, the highest first, in Gray code.
  final data = reader.take(reader.left);
  final decoder = ArithmeticDecoder(data, 0, data.length);
  final contexts = Uint8List(1 << 16);
  final indices = Int32List(Jbig2Bitmap(columns, rows).pixels.length);
  var used = 0;
  for (var bit = bitsFor(patterns.length); bit > 0; bit--) {
    final Jbig2Bitmap plane;
    if (isFax) {
      final part = decodeGroup4(
        Uint8List.sublistView(data, used),
        columns,
        rows,
      );
      used += part.length;
      plane = unpack(part.pixels, columns, rows);
    } else {
      plane = decodeGeneric(
        decoder,
        contexts,
        width: columns,
        height: rows,
        template: template,
        places: [
          switch (template <= 1) {
            true => 3,
            false => 2,
          },
          -1,
          ...usualPlaces[template].skip(2),
        ],
        skip: skip,
      );
    }
    for (var i = 0; i < indices.length; i++) {
      indices[i] = (indices[i] << 1) | (plane.pixels[i] ^ (indices[i] & 1));
    }
  }
  final grid = Jbig2Bitmap(columns, 0);
  for (var row = 0; row < rows; row++) {
    for (var column = 0; column < columns; column++) {
      final index = indices[grid.row(row) + column];
      final pattern = patterns[index.clamp(0, patterns.length - 1)];
      region.combine(pattern, x(row, column), y(row, column), (flags >> 4) & 7);
    }
  }
  return region;
}
