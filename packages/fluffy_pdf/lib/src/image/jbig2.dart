import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/image/arithmetic_decoder.dart';
import 'package:fluffy_pdf/src/image/ccitt.dart';
import 'package:fluffy_pdf/src/image/jbig2_bitmap.dart';
import 'package:fluffy_pdf/src/image/jbig2_halftone.dart';
import 'package:fluffy_pdf/src/image/jbig2_huffman.dart';
import 'package:fluffy_pdf/src/image/jbig2_reader.dart';
import 'package:fluffy_pdf/src/image/jbig2_symbols.dart';
import 'package:fluffy_pdf/src/image/jbig2_text.dart';
import 'package:fluffy_pdf/src/image/jbig2_values.dart';

const int _unknown = 0xFFFFFFFF;

/// Decodes a JBIG2 image as PDF has them, into rows of one bit to the pixel
/// with 0 for black. [globals] holds segments that images share. What comes
/// before damage is kept.
Uint8List decodeJbig2(
  Uint8List bytes, {
  required int width,
  required int height,
  Uint8List? globals,
}) {
  final page = _Page(width, height);
  for (final part in [?globals, bytes]) {
    try {
      page.read(Jbig2Reader(part));
    } on FormatException {
      continue;
    }
  }
  return page.pack();
}

typedef _Header = ({int number, int type, List<int> uses, int length});
typedef _Region = ({int width, int height, int x, int y, int operator});

final class _Page {
  _Page(this.width, this.height);

  final int width;
  final int height;
  late Jbig2Bitmap _page = Jbig2Bitmap(width, height);

  // What segments leave for later ones, by their number.
  final Map<int, SymbolDictionary> _symbols = {};
  final Map<int, List<Jbig2Bitmap>> _patterns = {};
  final Map<int, HuffmanTable> _tables = {};
  final Map<int, Jbig2Bitmap> _regions = {};

  void read(Jbig2Reader reader) {
    while (reader.left >= 11) {
      final header = _header(reader);
      final length = switch (header.length) {
        _unknown => _openLength(reader),
        final length => math.min(length, reader.left),
      };
      final data = Jbig2Reader(reader.take(length));
      // The end of the page.
      if (header.type == 49) return;
      _segment(header, data);
    }
  }

  _Header _header(Jbig2Reader reader) {
    final number = reader.word();
    final flags = reader.byte();
    var count = reader.byte() >> 5;
    if (count == 7) {
      reader.position--;
      count = reader.word() & 0x1FFFFFFF;
      reader.take((count + 8) >> 3);
    }
    if (count > reader.left) throw const FormatException('Bad JBIG2 segment');
    final uses = [
      for (var i = 0; i < count; i++)
        switch (number) {
          <= 256 => reader.byte(),
          <= 65536 => reader.short(),
          _ => reader.word(),
        },
    ];
    // The page it is on, of which there is one.
    reader.take(switch (flags & 0x40) {
      0 => 1,
      _ => 4,
    });
    return (
      number: number,
      type: flags & 63,
      uses: uses,
      length: reader.word(),
    );
  }

  /// The length of a generic region that does not tell it: up to a mark and
  /// the number of rows.
  int _openLength(Jbig2Reader reader) {
    final bytes = reader.bytes;
    final start = reader.position;
    if (reader.left < 18) return reader.left;
    final (first, second) = switch (bytes[start + 17] & 1) {
      1 => (0, 0),
      _ => (0xFF, 0xAC),
    };
    for (var i = start + 18; i + 6 <= bytes.length; i++) {
      if (bytes[i] == first && bytes[i + 1] == second) return i + 6 - start;
    }
    return reader.left;
  }

  void _segment(_Header header, Jbig2Reader reader) {
    switch (header.type) {
      case 0:
        _symbols[header.number] = readSymbols(
          reader,
          known: _known(header),
          tables: _queue(header),
          before: [for (final use in header.uses) ?_symbols[use]].lastOrNull,
        );
      case 4 || 6 || 7:
        final region = _region(reader);
        _show(header, region, _text(header, region, reader));
      case 16:
        _patterns[header.number] = readPatterns(reader);
      case 20 || 22 || 23:
        final region = _region(reader);
        final bitmap = readHalftone(
          reader,
          [for (final use in header.uses) ...?_patterns[use]],
          width: region.width,
          height: region.height,
        );
        _show(header, region, bitmap);
      case 36 || 38 || 39:
        var region = _region(reader);
        if (header.length == _unknown && reader.left > 4) {
          final end = Jbig2Reader(reader.bytes, reader.bytes.length - 4);
          region = (
            width: region.width,
            height: math.min(region.height, end.word()),
            x: region.x,
            y: region.y,
            operator: region.operator,
          );
        }
        _show(header, region, _generic(region, reader));
      case 40 || 42 || 43:
        final region = _region(reader);
        _show(header, region, _refinement(header, region, reader));
      case 48:
        _start(reader);
      case 53:
        _tables[header.number] = HuffmanTable.read(reader);
    }
  }

  List<Jbig2Bitmap> _known(_Header header) => [
    for (final use in header.uses) ...?_symbols[use]?.symbols,
  ];

  TableQueue _queue(_Header header) =>
      TableQueue([for (final use in header.uses) ?_tables[use]]);

  void _start(Jbig2Reader reader) {
    final pageWidth = reader.word();
    final pageHeight = reader.word();
    reader.take(8);
    final flags = reader.byte();
    final rows = switch (pageHeight) {
      _unknown => height,
      _ => pageHeight,
    };
    _check(pageWidth, rows);
    _page = Jbig2Bitmap(pageWidth, rows);
    if (flags & 4 != 0) _page.fill(1);
  }

  _Region _region(Jbig2Reader reader) {
    final region = (
      width: reader.word(),
      height: reader.word(),
      x: reader.signedWord(),
      y: reader.signedWord(),
      operator: reader.byte() & 7,
    );
    _check(region.width, region.height);
    return region;
  }

  /// Damage can ask for sizes that would take minutes to fill.
  void _check(int width, int height) {
    if (width * height > this.width * this.height * 4 + (1 << 20)) {
      throw const FormatException('JBIG2 region too large');
    }
  }

  /// Puts a region on the page, or keeps it for a segment that refines it.
  void _show(_Header header, _Region region, Jbig2Bitmap bitmap) {
    if (const {4, 20, 36, 40}.contains(header.type)) {
      _regions[header.number] = bitmap;
      return;
    }
    _page.combine(bitmap, region.x, region.y, region.operator);
  }

  Jbig2Bitmap _generic(_Region region, Jbig2Reader reader) {
    final flags = reader.byte();
    // Checks the size before the rows are made.
    final empty = Jbig2Bitmap(region.width, region.height);
    if (flags & 1 == 1) {
      final packed = decodeGroup4(
        reader.take(reader.left),
        empty.width,
        empty.height,
      );
      return unpack(packed.pixels, empty.width, empty.height);
    }
    final template = (flags >> 1) & 3;
    final places = readPlaces(reader, template);
    final data = reader.take(reader.left);
    return decodeGeneric(
      ArithmeticDecoder(data, 0, data.length),
      Uint8List(1 << 16),
      width: region.width,
      height: region.height,
      template: template,
      places: places,
      repeatsRows: flags & 8 != 0,
    );
  }

  Jbig2Bitmap _refinement(
    _Header header,
    _Region region,
    Jbig2Reader reader,
  ) {
    final flags = reader.byte();
    final style = readRefinement(reader, flags & 1);
    final reference =
        [for (final use in header.uses) ?_regions[use]].lastOrNull ??
        _page.crop(region.x, region.y, region.width, region.height);
    final data = reader.take(reader.left);
    return decodeRefinement(
      ArithmeticDecoder(data, 0, data.length),
      Uint8List(1 << 13),
      width: region.width,
      height: region.height,
      template: style.template,
      reference: reference,
      dx: 0,
      dy: 0,
      places: style.places,
      predicts: flags & 2 != 0,
    );
  }

  Jbig2Bitmap _text(_Header header, _Region region, Jbig2Reader reader) {
    final flags = reader.short();
    final isHuffman = flags & 1 == 1;
    final choices = switch (isHuffman) {
      true => reader.short(),
      false => 0,
    };
    final isRefined = flags & 2 != 0;
    final style = (
      isRefined: isRefined,
      stripBits: (flags >> 2) & 3,
      corner: (flags >> 4) & 3,
      isTransposed: flags & 0x40 != 0,
      operator: (flags >> 7) & 3,
      background: (flags >> 9) & 1,
      spacing: ((flags >> 10) & 31).toSigned(5),
      refinement: switch (isRefined) {
        true => readRefinement(reader, (flags >> 15) & 1),
        false => (template: 1, places: const <int>[]),
      },
    );
    final count = reader.word();
    final symbols = _known(header);
    final contexts = Uint8List(1 << 13);
    final Jbig2Values values;
    if (isHuffman) {
      final tables = _queue(header);
      values = HuffmanValues(
        reader,
        {
          Jbig2Value.firstStep: tables.pick(choices & 3, const [6, 7]),
          Jbig2Value.nextStep: tables.pick((choices >> 2) & 3, const [
            8,
            9,
            10,
          ]),
          Jbig2Value.stripStep: tables.pick(
            (choices >> 4) & 3,
            const [11, 12, 13],
          ),
          Jbig2Value.refinedWidth: tables.pick(
            (choices >> 6) & 3,
            const [14, 15],
          ),
          Jbig2Value.refinedHeight: tables.pick(
            (choices >> 8) & 3,
            const [14, 15],
          ),
          Jbig2Value.refinedX: tables.pick((choices >> 10) & 3, const [14, 15]),
          Jbig2Value.refinedY: tables.pick((choices >> 12) & 3, const [14, 15]),
          Jbig2Value.size: tables.pick((choices >> 14) & 1, const [1]),
        },
        _symbolCodes(reader, symbols.length),
        contexts,
      );
    } else {
      final data = reader.take(reader.left);
      values = ArithmeticValues(
        ArithmeticDecoder(data, 0, data.length),
        bitsFor(symbols.length),
        contexts,
      );
    }
    return decodeText(
      values,
      symbols,
      style,
      width: region.width,
      height: region.height,
      count: count,
    );
  }

  /// The codes of the symbols, whose lengths are in a prefix code themselves.
  /// ITU-T T.88, 7.4.3.1.7.
  HuffmanTable _symbolCodes(Jbig2Reader reader, int count) {
    final runs = HuffmanTable.ofLengths([
      for (var i = 0; i < 35; i++) reader.bits(4),
    ]);
    final lengths = <int>[];
    while (lengths.length < count) {
      final run = required(runs.read(reader));
      if (run < 32) {
        lengths.add(run);
        continue;
      }
      final (value, repeat) = switch (run) {
        32 => (lengths.lastOrNull ?? 0, 3 + reader.bits(2)),
        33 => (0, 3 + reader.bits(3)),
        _ => (0, 11 + reader.bits(7)),
      };
      lengths.addAll(List.filled(repeat, value));
    }
    reader.align();
    return HuffmanTable.ofLengths(lengths);
  }

  Uint8List pack() {
    final stride = (width + 7) >> 3;
    final out = Uint8List(stride * height)..fillRange(0, stride * height, 255);
    final right = math.min(width, _page.width);
    final bottom = math.min(height, _page.height);
    for (var y = 0; y < bottom; y++) {
      final row = _page.row(y);
      for (var x = 0; x < right; x++) {
        if (_page.pixels[row + x] == 0) continue;
        out[y * stride + (x >> 3)] &= ~(128 >> (x & 7));
      }
    }
    return out;
  }
}
