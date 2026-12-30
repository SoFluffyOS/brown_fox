import 'package:fluffy_pdf/src/image/jbig2_reader.dart';

enum _End { none, lower, outOfBand }

typedef _Line = ({int low, int length, int range, _End end});

/// A table of prefix codes, each for a range of numbers. ITU-T T.88, annex B.
final class HuffmanTable {
  HuffmanTable._(this._lines) {
    final byLength = <int, List<int>>{};
    for (final (i, line) in _lines.indexed) {
      if (line.length > 0) (byLength[line.length] ??= []).add(i);
    }
    var code = 0;
    for (var length = 1; byLength.isNotEmpty; length++) {
      code *= 2;
      _longest = length;
      for (final i in byLength.remove(length) ?? const <int>[]) {
        _codes[(length, code)] = i;
        code++;
      }
    }
  }

  /// One of the tables B.1 to B.15.
  factory HuffmanTable.standard(int number) =>
      _standard[number] ??= HuffmanTable._fromNumbers(_numbers[number - 1]);

  factory HuffmanTable._fromNumbers(_Numbers numbers) {
    final (lines, lower, outOfBand) = numbers;
    final (lowest, lowerLength) = lower;
    return HuffmanTable._([
      for (var i = 0; i < lines.length; i += 3)
        if (lines[i + 2] != 32)
          (
            low: lines[i],
            length: lines[i + 1],
            range: lines[i + 2],
            end: _End.none,
          ),
      if (lowerLength > 0)
        (low: lowest, length: lowerLength, range: 32, end: _End.lower),
      if (lines.last == 32)
        (
          low: lines[lines.length - 3],
          length: lines[lines.length - 2],
          range: 32,
          end: _End.none,
        ),
      if (outOfBand > 0)
        (low: 0, length: outOfBand, range: 0, end: _End.outOfBand),
    ]);
  }

  /// Codes of the given lengths for 0, 1, 2 and so on. No code has length 0.
  factory HuffmanTable.ofLengths(List<int> lengths) => HuffmanTable._([
    for (final (i, length) in lengths.indexed)
      (low: i, length: length, range: 0, end: _End.none),
  ]);

  /// Plain numbers of [bits] bits.
  factory HuffmanTable.fixed(int bits) => HuffmanTable._([
    (low: 0, length: 1, range: bits - 1, end: _End.none),
    (low: 1 << (bits - 1), length: 1, range: bits - 1, end: _End.none),
  ]);

  /// The table of a segment of its own.
  factory HuffmanTable.read(Jbig2Reader reader) {
    final flags = reader.byte();
    final lengthBits = ((flags >> 1) & 7) + 1;
    final rangeBits = ((flags >> 4) & 7) + 1;
    final low = reader.signedWord();
    final high = reader.signedWord();
    final lines = <_Line>[];
    var at = low;
    while (at < high) {
      final length = reader.bits(lengthBits);
      final range = reader.bits(rangeBits);
      lines.add((low: at, length: length, range: range, end: _End.none));
      if (range > 32) throw const FormatException('Bad JBIG2 table');
      at += 1 << range;
    }
    lines
      ..add((
        low: low - 1,
        length: reader.bits(lengthBits),
        range: 32,
        end: _End.lower,
      ))
      ..add((
        low: at,
        length: reader.bits(lengthBits),
        range: 32,
        end: _End.none,
      ));
    if (flags & 1 == 1) {
      lines.add((
        low: 0,
        length: reader.bits(lengthBits),
        range: 0,
        end: _End.outOfBand,
      ));
    }
    return HuffmanTable._(lines);
  }

  static final Map<int, HuffmanTable> _standard = {};

  final List<_Line> _lines;
  final Map<(int, int), int> _codes = {};
  int _longest = 0;

  /// The next number, or null for the mark that ends a list.
  int? read(Jbig2Reader reader) {
    var code = 0;
    for (var length = 1; length <= _longest; length++) {
      code = code * 2 + reader.bit();
      final index = _codes[(length, code)];
      if (index == null) continue;
      final line = _lines[index];
      return switch (line.end) {
        _End.none => line.low + reader.bits(line.range),
        _End.lower => line.low - reader.bits(line.range),
        _End.outOfBand => null,
      };
    }
    throw const FormatException('Bad JBIG2 code');
  }
}

/// The lines of a table as low, code length and range length, where a last
/// one of 32 has no upper end; the line without a lower end; and the length of
/// the code for the end of a list.
typedef _Numbers = (List<int>, (int, int), int);

const List<_Numbers> _numbers = [
  ([0, 1, 4, 16, 2, 8, 272, 3, 16, 65808, 3, 32], (0, 0), 0),
  ([0, 1, 0, 1, 2, 0, 2, 3, 0, 3, 4, 3, 11, 5, 6, 75, 6, 32], (0, 0), 6),
  (
    [-256, 8, 8, 0, 1, 0, 1, 2, 0, 2, 3, 0, 3, 4, 3, 11, 5, 6, 75, 7, 32],
    (-257, 8),
    6,
  ),
  ([1, 1, 0, 2, 2, 0, 3, 3, 0, 4, 4, 3, 12, 5, 6, 76, 5, 32], (0, 0), 0),
  (
    [-255, 7, 8, 1, 1, 0, 2, 2, 0, 3, 3, 0, 4, 4, 3, 12, 5, 6, 76, 6, 32],
    (-256, 7),
    0,
  ),
  (
    [
      -2048, 5, 10, -1024, 4, 9, -512, 4, 8, -256, 4, 7, -128, 5, 6, //
      -64, 5, 5, -32, 4, 5, 0, 2, 7, 128, 3, 7, 256, 3, 8, 512, 4, 9,
      1024, 4, 10, 2048, 6, 32,
    ],
    (-2049, 6),
    0,
  ),
  (
    [
      -1024, 4, 9, -512, 3, 8, -256, 4, 7, -128, 5, 6, -64, 5, 5, //
      -32, 4, 5, 0, 4, 5, 32, 5, 5, 64, 5, 6, 128, 4, 7, 256, 3, 8,
      512, 3, 9, 1024, 3, 10, 2048, 5, 32,
    ],
    (-1025, 5),
    0,
  ),
  (
    [
      -15, 8, 3, -7, 9, 1, -5, 8, 1, -3, 9, 0, -2, 7, 0, -1, 4, 0, //
      0, 2, 1, 2, 5, 0, 3, 6, 0, 4, 3, 4, 20, 6, 1, 22, 4, 4, 38, 4, 5,
      70, 5, 6, 134, 5, 7, 262, 6, 7, 390, 7, 8, 646, 6, 10, 1670, 9, 32,
    ],
    (-16, 9),
    2,
  ),
  (
    [
      -31, 8, 4, -15, 9, 2, -11, 8, 2, -7, 9, 1, -5, 7, 1, -3, 4, 1, //
      -1, 3, 1, 1, 3, 1, 3, 5, 1, 5, 6, 1, 7, 3, 5, 39, 6, 2, 43, 4, 5,
      75, 4, 6, 139, 5, 7, 267, 5, 8, 523, 6, 8, 779, 7, 9, 1291, 6, 11,
      3339, 9, 32,
    ],
    (-32, 9),
    2,
  ),
  (
    [
      -21, 7, 4, -5, 8, 0, -4, 7, 0, -3, 5, 0, -2, 2, 2, 2, 5, 0, //
      3, 6, 0, 4, 7, 0, 5, 8, 0, 6, 2, 6, 70, 5, 5, 102, 6, 5, 134, 6, 6,
      198, 6, 7, 326, 6, 8, 582, 6, 9, 1094, 6, 10, 2118, 7, 11, 4166, 8, 32,
    ],
    (-22, 8),
    2,
  ),
  (
    [
      1, 1, 0, 2, 2, 1, 4, 4, 0, 5, 4, 1, 7, 5, 1, 9, 5, 2, 13, 6, 2, //
      17, 7, 2, 21, 7, 3, 29, 7, 4, 45, 7, 5, 77, 7, 6, 141, 7, 32,
    ],
    (0, 0),
    0,
  ),
  (
    [
      1, 1, 0, 2, 2, 0, 3, 3, 1, 5, 5, 0, 6, 5, 1, 8, 6, 1, 10, 7, 0, //
      11, 7, 1, 13, 7, 2, 17, 7, 3, 25, 7, 4, 41, 8, 5, 73, 8, 32,
    ],
    (0, 0),
    0,
  ),
  (
    [
      1, 1, 0, 2, 3, 0, 3, 4, 0, 4, 5, 0, 5, 4, 1, 7, 3, 3, 15, 6, 1, //
      17, 6, 2, 21, 6, 3, 29, 6, 4, 45, 6, 5, 77, 7, 6, 141, 7, 32,
    ],
    (0, 0),
    0,
  ),
  ([-2, 3, 0, -1, 3, 0, 0, 1, 0, 1, 3, 0, 2, 3, 0], (0, 0), 0),
  (
    [
      -24, 7, 4, -8, 6, 2, -4, 5, 1, -2, 4, 0, -1, 3, 0, 0, 1, 0, //
      1, 3, 0, 2, 4, 0, 3, 5, 1, 5, 6, 2, 9, 7, 4, 25, 7, 32,
    ],
    (-25, 7),
    0,
  ),
];
