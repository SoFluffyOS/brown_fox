import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/image/arithmetic_decoder.dart';
import 'package:fluffy_pdf/src/image/ccitt.dart';
import 'package:fluffy_pdf/src/image/jbig2_bitmap.dart';
import 'package:fluffy_pdf/src/image/jbig2_huffman.dart';
import 'package:fluffy_pdf/src/image/jbig2_reader.dart';
import 'package:fluffy_pdf/src/image/jbig2_text.dart';
import 'package:fluffy_pdf/src/image/jbig2_values.dart';

/// The symbols of a dictionary, and the contexts it ends with for one that
/// goes on from there.
typedef SymbolDictionary = ({
  List<Jbig2Bitmap> symbols,
  Uint8List generic,
  Uint8List refinement,
});

/// How many bits tell [count] things apart.
int bitsFor(int count) => math.max(0, count - 1).bitLength;

/// The custom tables of a segment, taken in the order they are asked for.
final class TableQueue {
  TableQueue(this._tables);

  final List<HuffmanTable> _tables;
  int _next = 0;

  /// The table that [choice] picks: one of [standard] or the next custom one.
  HuffmanTable pick(int choice, List<int> standard) {
    if (choice < standard.length) {
      return HuffmanTable.standard(standard[choice]);
    }
    if (_next >= _tables.length) {
      throw const FormatException('JBIG2 table missing');
    }
    return _tables[_next++];
  }
}

/// The movable pixels of a generic region, as stored.
List<int> readPlaces(Jbig2Reader reader, int template) => [
  for (var i = 0; i < usualPlaces[template].length; i++) reader.signedByte(),
];

/// The movable pixels of a refinement, which only template 0 has.
RefinementStyle readRefinement(Jbig2Reader reader, int template) => (
  template: template,
  places: [
    if (template == 0)
      for (var i = 0; i < 4; i++) reader.signedByte(),
  ],
);

/// Unpacks rows of bits.
Jbig2Bitmap unpack(Uint8List packed, int width, int height) {
  final bitmap = Jbig2Bitmap(width, height);
  final stride = (width + 7) >> 3;
  for (var y = 0; y < height; y++) {
    final row = bitmap.row(y);
    for (var x = 0; x < width; x++) {
      bitmap.pixels[row + x] =
          (packed[y * stride + (x >> 3)] >> (7 - (x & 7))) & 1;
    }
  }
  return bitmap;
}

/// Decodes a symbol dictionary. ITU-T T.88, 6.5 and 7.4.2.
SymbolDictionary readSymbols(
  Jbig2Reader reader, {
  required List<Jbig2Bitmap> known,
  required TableQueue tables,
  SymbolDictionary? before,
}) {
  final flags = reader.short();
  final isHuffman = flags & 1 == 1;
  final isAggregate = flags & 2 != 0;
  final template = (flags >> 10) & 3;
  final places = switch (isHuffman) {
    true => usualPlaces[template],
    false => readPlaces(reader, template),
  };
  final refinement = switch (isAggregate) {
    true => readRefinement(reader, (flags >> 12) & 1),
    false => (template: 1, places: const <int>[]),
  };
  // How many are exported, which the runs at the end tell as well.
  reader.word();
  final added = reader.word();
  if (known.length + added > 1 << 22) {
    throw const FormatException('Too many JBIG2 symbols');
  }
  var generic = Uint8List(1 << 16);
  var refined = Uint8List(1 << 13);
  if (flags & 0x100 != 0 && before != null) {
    generic = Uint8List.fromList(before.generic);
    refined = Uint8List.fromList(before.refinement);
  }
  final symbols = [...known];
  final total = known.length + added;
  final bits = bitsFor(total);
  final decoder = _SymbolDecoder(
    reader: reader,
    symbols: symbols,
    total: total,
    template: template,
    places: places,
    refinement: refinement,
    generic: generic,
    isAggregate: isAggregate,
  );
  if (isHuffman) {
    decoder.readHuffman(tables, flags, math.max(1, bits), refined);
  } else {
    final data = reader.take(reader.left);
    decoder.readArithmetic(
      ArithmeticValues(ArithmeticDecoder(data, 0, data.length), bits, refined),
    );
  }
  return (
    symbols: decoder.exportSymbols(),
    generic: generic,
    refinement: refined,
  );
}

final class _SymbolDecoder {
  _SymbolDecoder({
    required this.reader,
    required this.symbols,
    required this.total,
    required this.template,
    required this.places,
    required this.refinement,
    required this.generic,
    required this.isAggregate,
  });

  final Jbig2Reader reader;
  final List<Jbig2Bitmap> symbols;
  final int total;
  final int template;
  final List<int> places;
  final RefinementStyle refinement;
  final Uint8List generic;
  final bool isAggregate;
  int? Function() _exportRun = () => null;

  void readArithmetic(ArithmeticValues values) {
    _exportRun = () => values.read(Jbig2Value.exportRun);
    var height = 0;
    while (symbols.length < total) {
      height += required(values.read(Jbig2Value.heightStep));
      var width = 0;
      while (true) {
        final step = values.read(Jbig2Value.widthStep);
        if (step == null) break;
        if (symbols.length >= total) break;
        width += step;
        symbols.add(switch (isAggregate) {
          true => _aggregate(values, width, height),
          false => decodeGeneric(
            values.decoder,
            generic,
            width: width,
            height: height,
            template: template,
            places: places,
          ),
        });
      }
    }
  }

  void readHuffman(TableQueue tables, int flags, int bits, Uint8List refined) {
    final heights = tables.pick((flags >> 2) & 3, const [4, 5]);
    final widths = tables.pick((flags >> 4) & 3, const [2, 3]);
    final sizes = tables.pick((flags >> 6) & 1, const [1]);
    final instances = tables.pick((flags >> 7) & 1, const [1]);
    final values = HuffmanValues(
      reader,
      {
        Jbig2Value.instances: instances,
        Jbig2Value.firstStep: HuffmanTable.standard(6),
        Jbig2Value.nextStep: HuffmanTable.standard(8),
        Jbig2Value.stripStep: HuffmanTable.standard(11),
        Jbig2Value.refinedWidth: HuffmanTable.standard(15),
        Jbig2Value.refinedHeight: HuffmanTable.standard(15),
        Jbig2Value.refinedX: HuffmanTable.standard(15),
        Jbig2Value.refinedY: HuffmanTable.standard(15),
        Jbig2Value.size: HuffmanTable.standard(1),
      },
      HuffmanTable.fixed(bits),
      refined,
    );
    _exportRun = () => HuffmanTable.standard(1).read(reader);
    var height = 0;
    while (symbols.length < total) {
      height += required(heights.read(reader));
      var width = 0;
      final row = <int>[];
      while (true) {
        final step = widths.read(reader);
        if (step == null) break;
        if (symbols.length + row.length >= total) break;
        width += step;
        if (isAggregate) {
          symbols.add(_aggregate(values, width, height));
          continue;
        }
        row.add(width);
      }
      if (!isAggregate) _cutRow(row, height, required(sizes.read(reader)));
    }
  }

  /// All symbols of a height side by side in one bitmap of [size] bytes.
  void _cutRow(List<int> widths, int height, int size) {
    reader.align();
    final width = widths.fold(0, (sum, width) => sum + width);
    if (width == 0 || height == 0) {
      reader.take(size);
      symbols.addAll([for (final width in widths) Jbig2Bitmap(width, height)]);
      return;
    }
    if (width * height > 1 << 27) {
      throw const FormatException('JBIG2 bitmap too large');
    }
    final packed = switch (size) {
      0 => reader.take(((width + 7) >> 3) * height),
      _ => decodeGroup4(reader.take(size), width, height).pixels,
    };
    final row = unpack(packed, width, height);
    var x = 0;
    for (final width in widths) {
      symbols.add(row.crop(x, 0, width, height));
      x += width;
    }
  }

  Jbig2Bitmap _aggregate(Jbig2Values values, int width, int height) {
    final count = required(values.read(Jbig2Value.instances));
    if (count != 1) {
      return decodeText(
        values,
        symbols,
        aggregateStyle(refinement),
        width: width,
        height: height,
        count: count,
      );
    }
    final index = values.symbol();
    if (index >= symbols.length) {
      throw const FormatException('JBIG2 symbol missing');
    }
    final dx = required(values.read(Jbig2Value.refinedX));
    final dy = required(values.read(Jbig2Value.refinedY));
    return values.refine(
      symbols[index],
      refinement,
      width: width,
      height: height,
      dx: dx,
      dy: dy,
    );
  }

  /// The symbols that others may use, given as runs of no and yes.
  List<Jbig2Bitmap> exportSymbols() {
    final out = <Jbig2Bitmap>[];
    var at = 0;
    var isOut = false;
    var empty = 0;
    while (at < symbols.length) {
      final run = required(_exportRun());
      if (run < 0 || at + run > symbols.length) {
        throw const FormatException('Bad JBIG2 export');
      }
      empty = switch (run) {
        0 => empty + 1,
        _ => 0,
      };
      if (empty > 4) throw const FormatException('Bad JBIG2 export');
      if (isOut) out.addAll(symbols.getRange(at, at + run));
      at += run;
      isOut = !isOut;
    }
    return out;
  }
}
