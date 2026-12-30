import 'dart:typed_data';

import 'package:fluffy_pdf/src/image/arithmetic_decoder.dart';
import 'package:fluffy_pdf/src/image/jbig2_bitmap.dart';
import 'package:fluffy_pdf/src/image/jbig2_huffman.dart';
import 'package:fluffy_pdf/src/image/jbig2_reader.dart';

/// The kinds of numbers in symbol dictionaries and text regions.
enum Jbig2Value {
  heightStep,
  widthStep,
  exportRun,
  instances,
  stripStep,
  firstStep,
  nextStep,
  inStrip,
  isRefined,
  refinedWidth,
  refinedHeight,
  refinedX,
  refinedY,
  size,
}

/// How a refinement is coded: its template and movable pixels.
typedef RefinementStyle = ({int template, List<int> places});

/// Where a symbol dictionary or a text region gets its numbers from.
abstract interface class Jbig2Values {
  /// The next number, or null at the end of a list.
  int? read(Jbig2Value kind);

  int inStrip(int bits);

  bool isRefined();

  int symbol();

  /// Reads a refined copy of [reference].
  Jbig2Bitmap refine(
    Jbig2Bitmap reference,
    RefinementStyle style, {
    required int width,
    required int height,
    required int dx,
    required int dy,
  });
}

/// A number that must be there.
int required(int? value) {
  if (value == null) throw const FormatException('JBIG2 number missing');
  return value;
}

/// Numbers in the arithmetic code. ITU-T T.88, annex A.
final class ArithmeticValues implements Jbig2Values {
  ArithmeticValues(this.decoder, this.symbolBits, this.refinement)
    : _symbols = Uint8List(1 << symbolBits);

  final ArithmeticDecoder decoder;
  final int symbolBits;

  /// The contexts of refinements.
  final Uint8List refinement;
  final Uint8List _symbols;
  final List<Uint8List> _contexts = [
    for (final _ in Jbig2Value.values) Uint8List(512),
  ];

  // Bits and offset of each longer form of a number.
  static const List<(int, int)> _forms = [
    (2, 0),
    (4, 4),
    (6, 20),
    (8, 84),
    (12, 340),
    (32, 4436),
  ];

  @override
  int? read(Jbig2Value kind) {
    final contexts = _contexts[kind.index];
    var path = 1;
    int bit() {
      final value = decoder.bit(contexts, path);
      path = switch (path < 256) {
        true => (path << 1) | value,
        false => (((path << 1) | value) & 511) | 256,
      };
      return value;
    }

    final isNegative = bit() == 1;
    var form = 0;
    while (form < 5 && bit() == 1) {
      form++;
    }
    final (bits, offset) = _forms[form];
    var value = 0;
    for (var i = 0; i < bits; i++) {
      value = value * 2 + bit();
    }
    value += offset;
    if (!isNegative) return value;
    if (value == 0) return null;
    return -value;
  }

  @override
  int inStrip(int bits) => required(read(Jbig2Value.inStrip));

  @override
  bool isRefined() => read(Jbig2Value.isRefined) == 1;

  @override
  int symbol() {
    var path = 1;
    for (var i = 0; i < symbolBits; i++) {
      path = (path << 1) | decoder.bit(_symbols, path);
    }
    return path - (1 << symbolBits);
  }

  @override
  Jbig2Bitmap refine(
    Jbig2Bitmap reference,
    RefinementStyle style, {
    required int width,
    required int height,
    required int dx,
    required int dy,
  }) => decodeRefinement(
    decoder,
    refinement,
    width: width,
    height: height,
    template: style.template,
    reference: reference,
    dx: dx,
    dy: dy,
    places: style.places,
  );
}

/// Numbers in prefix codes.
final class HuffmanValues implements Jbig2Values {
  HuffmanValues(this.reader, this.tables, this.symbols, this.refinement);

  final Jbig2Reader reader;
  final Map<Jbig2Value, HuffmanTable> tables;
  final HuffmanTable symbols;
  final Uint8List refinement;

  @override
  int? read(Jbig2Value kind) {
    final table = tables[kind];
    if (table == null) throw const FormatException('JBIG2 table missing');
    return table.read(reader);
  }

  @override
  int inStrip(int bits) => reader.bits(bits);

  @override
  bool isRefined() => reader.bit() == 1;

  @override
  int symbol() => required(symbols.read(reader));

  @override
  Jbig2Bitmap refine(
    Jbig2Bitmap reference,
    RefinementStyle style, {
    required int width,
    required int height,
    required int dx,
    required int dy,
  }) {
    final size = required(read(Jbig2Value.size));
    reader.align();
    final data = reader.take(size);
    return decodeRefinement(
      ArithmeticDecoder(data, 0, data.length),
      refinement,
      width: width,
      height: height,
      template: style.template,
      reference: reference,
      dx: dx,
      dy: dy,
      places: style.places,
    );
  }
}
