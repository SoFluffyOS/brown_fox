import 'dart:math' as math;
import 'dart:typed_data';

// The codes of runs of 0 to 63 pixels, then of the multiples of 64. ITU-T T.4,
// tables 2 and 3.
const List<String> _whiteCodes = [
  '00110101', '000111', '0111', '1000', '1011', '1100', '1110', '1111', //
  '10011', '10100', '00111', '01000', '001000', '000011', '110100', '110101',
  '101010', '101011', '0100111', '0001100', '0001000', '0010111', '0000011',
  '0000100', '0101000', '0101011', '0010011', '0100100', '0011000',
  '00000010', '00000011', '00011010', '00011011', '00010010', '00010011',
  '00010100', '00010101', '00010110', '00010111', '00101000', '00101001',
  '00101010', '00101011', '00101100', '00101101', '00000100', '00000101',
  '00001010', '00001011', '01010010', '01010011', '01010100', '01010101',
  '00100100', '00100101', '01011000', '01011001', '01011010', '01011011',
  '01001010', '01001011', '00110010', '00110011', '00110100',
];
const List<String> _whiteLongCodes = [
  '11011', '10010', '010111', '0110111', '00110110', '00110111', //
  '01100100', '01100101', '01101000', '01100111', '011001100', '011001101',
  '011010010', '011010011', '011010100', '011010101', '011010110',
  '011010111', '011011000', '011011001', '011011010', '011011011',
  '010011000', '010011001', '010011010', '011000', '010011011',
];
const List<String> _blackCodes = [
  '0000110111', '010', '11', '10', '011', '0011', '0010', '00011', //
  '000101', '000100', '0000100', '0000101', '0000111', '00000100',
  '00000111', '000011000', '0000010111', '0000011000', '0000001000',
  '00001100111', '00001101000', '00001101100', '00000110111', '00000101000',
  '00000010111', '00000011000', '000011001010', '000011001011',
  '000011001100', '000011001101', '000001101000', '000001101001',
  '000001101010', '000001101011', '000011010010', '000011010011',
  '000011010100', '000011010101', '000011010110', '000011010111',
  '000001101100', '000001101101', '000011011010', '000011011011',
  '000001010100', '000001010101', '000001010110', '000001010111',
  '000001100100', '000001100101', '000001010010', '000001010011',
  '000000100100', '000000110111', '000000111000', '000000100111',
  '000000101000', '000001011000', '000001011001', '000000101011',
  '000000101100', '000001011010', '000001100110', '000001100111',
];
const List<String> _blackLongCodes = [
  '0000001111', '000011001000', '000011001001', '000001011011', //
  '000000110011', '000000110100', '000000110101', '0000001101100',
  '0000001101101', '0000001001010', '0000001001011', '0000001001100',
  '0000001001101', '0000001110010', '0000001110011', '0000001110100',
  '0000001110101', '0000001110110', '0000001110111', '0000001010010',
  '0000001010011', '0000001010100', '0000001010101', '0000001011010',
  '0000001011011', '0000001100100', '0000001100101',
];
const List<String> _sharedLongCodes = [
  '00000001000', '00000001100', '00000001101', '000000010010', //
  '000000010011', '000000010100', '000000010101', '000000010110',
  '000000010111', '000000011100', '000000011101', '000000011110',
  '000000011111',
];

/// `run << 4 | length` by the next 13 bits, or 0.
Uint32List _table(List<String> short, List<String> long) {
  final table = Uint32List(1 << 13);
  void add(String code, int run) {
    final shift = 13 - code.length;
    final start = int.parse(code, radix: 2) << shift;
    table.fillRange(start, start + (1 << shift), (run << 4) | code.length);
  }

  for (final (i, code) in short.indexed) {
    add(code, i);
  }
  for (final (i, code) in long.indexed) {
    add(code, (i + 1) * 64);
  }
  for (final (i, code) in _sharedLongCodes.indexed) {
    add(code, 1792 + i * 64);
  }
  return table;
}

final Uint32List _white = _table(_whiteCodes, _whiteLongCodes);
final Uint32List _black = _table(_blackCodes, _blackLongCodes);

/// Decodes a fax into rows of one bit to the pixel, with 1 for white unless
/// [isBlackOne]. [k] is below 0 for Group 4, 0 for Group 3 in one dimension
/// and above 0 for Group 3 in two. Rows after damage stay white.
Uint8List decodeCcitt(
  Uint8List bytes, {
  required int k,
  required int columns,
  required int rows,
  required bool isBlackOne,
  required bool isByteAligned,
}) {
  final decoder = _FaxDecoder(bytes, math.max(1, columns));
  final stride = (columns + 7) >> 3;
  final out = Uint8List(stride * rows);
  for (var row = 0; row < rows; row++) {
    if (!decoder.readRow(k, isByteAligned: isByteAligned)) break;
    decoder.paint(out, row * stride);
  }
  if (!isBlackOne) {
    for (var i = 0; i < out.length; i++) {
      out[i] ^= 255;
    }
  }
  return out;
}

/// Decodes [rows] rows of Group 4 with 1 for black, as JBIG2 has them, and
/// tells how many bytes they took.
({Uint8List pixels, int length}) decodeGroup4(
  Uint8List bytes,
  int columns,
  int rows,
) {
  final decoder = _FaxDecoder(bytes, math.max(1, columns));
  final stride = (columns + 7) >> 3;
  final out = Uint8List(stride * rows);
  for (var row = 0; row < rows; row++) {
    if (!decoder.readRow(-1, isByteAligned: false)) break;
    decoder.paint(out, row * stride);
  }
  return (pixels: out, length: decoder.finish());
}

final class _FaxDecoder {
  _FaxDecoder(this.bytes, this.columns)
    : _changes = Int32List(columns + 4),
      _above = Int32List(columns + 4)..fillRange(0, columns + 4, columns);

  final Uint8List bytes;
  final int columns;

  /// Where the color changes in this row and in the one above, starting from
  /// white.
  Int32List _changes;
  Int32List _above;
  int _count = 0;
  int _at = 0;

  bool get _isPastEnd => _at >= bytes.length * 8;

  int _peek(int count) {
    var value = 0;
    final byte = _at >> 3;
    for (var i = 0; i < 4; i++) {
      value <<= 8;
      if (byte + i < bytes.length) value |= bytes[byte + i];
    }
    return (value >>> (32 - (_at & 7) - count)) & ((1 << count) - 1);
  }

  /// Skips fill bits and the mark of an end of line, if there is one.
  bool _skipEndOfLine() {
    final start = _at;
    while (!_isPastEnd && _peek(12) == 0) {
      _at++;
    }
    if (_peek(12) == 1) {
      _at += 12;
      return true;
    }
    _at = start;
    return false;
  }

  /// Skips the mark of the end, if there is one, and returns the bytes read.
  int finish() {
    if (_peek(24) == 0x001001) _at += 24;
    return math.min((_at + 7) >> 3, bytes.length);
  }

  int _run({required bool isBlack}) {
    final table = switch (isBlack) {
      true => _black,
      false => _white,
    };
    var total = 0;
    while (true) {
      final entry = table[_peek(13)];
      if (entry == 0) return -1;
      _at += entry & 15;
      final run = entry >> 4;
      total += run;
      if (run < 64) return total;
    }
  }

  bool readRow(int k, {required bool isByteAligned}) {
    if (_isPastEnd) return false;
    var isFlat = k == 0;
    if (k >= 0) {
      var marks = 0;
      while (_skipEndOfLine()) {
        marks++;
        if (k > 0) isFlat = _peek(1) == 1;
        if (k > 0) _at++;
        // Several in a row end the page.
        if (marks > 1) return false;
      }
    } else if (_peek(24) == 0x001001) {
      return false;
    }
    if (isByteAligned) _at = (_at + 7) & ~7;
    if (_isPastEnd) return false;
    _count = 0;
    final isWhole = switch (isFlat) {
      true => _flatRow(),
      false => _codedRow(),
    };
    for (var i = _count; i < _changes.length; i++) {
      _changes[i] = columns;
    }
    final before = _above;
    _above = _changes;
    _changes = before;
    return isWhole;
  }

  void _change(int x) {
    // The last two always stay at the end of the row.
    if (_count < columns + 2) _changes[_count++] = math.min(x, columns);
  }

  bool _flatRow() {
    var x = 0;
    var isBlack = false;
    while (x < columns) {
      final run = _run(isBlack: isBlack);
      if (run < 0) return false;
      x += run;
      _change(x);
      isBlack = !isBlack;
    }
    return true;
  }

  bool _codedRow() {
    var x = 0;
    var isBlack = false;
    var isFirst = true;
    var index = 0;
    while (x < columns) {
      // The first change above, right of x, to the other color.
      while (index > 0 && _above[index - 1] > x) {
        index--;
      }
      while (_above[index] < columns &&
          (_above[index] <= x && !(isFirst && _above[index] == 0) ||
              index.isOdd != isBlack)) {
        index++;
      }
      final b1 = _above[index];
      final b2 = _above[math.min(index + 1, _above.length - 1)];
      final bits = _peek(7);
      int offset;
      if (bits >> 6 == 1) {
        _at += 1;
        offset = 0;
      } else if (bits >> 4 == 3) {
        _at += 3;
        offset = 1;
      } else if (bits >> 4 == 2) {
        _at += 3;
        offset = -1;
      } else if (bits >> 4 == 1) {
        _at += 3;
        final first = _run(isBlack: isBlack);
        final second = _run(isBlack: !isBlack);
        if (first < 0 || second < 0) return false;
        _change(x + first);
        x += first + second;
        _change(x);
        isFirst = false;
        continue;
      } else if (bits >> 3 == 1) {
        _at += 4;
        x = b2;
        isFirst = false;
        continue;
      } else if (bits >> 1 == 3) {
        _at += 6;
        offset = 2;
      } else if (bits >> 1 == 2) {
        _at += 6;
        offset = -2;
      } else if (bits == 3) {
        _at += 7;
        offset = 3;
      } else if (bits == 2) {
        _at += 7;
        offset = -3;
      } else {
        return false;
      }
      final next = math.max(0, b1 + offset);
      // A row never goes back, unless the data is damaged.
      if (next < x) return false;
      x = next;
      _change(x);
      isBlack = !isBlack;
      isFirst = false;
    }
    return true;
  }

  /// Sets the bits of the black runs of the row just read.
  void paint(Uint8List out, int start) {
    for (var i = 0; i + 1 < _above.length; i += 2) {
      final from = _above[i];
      final to = _above[i + 1];
      if (from >= columns) return;
      for (var x = from; x < to;) {
        if (x & 7 == 0 && to - x >= 8) {
          out[start + (x >> 3)] = 255;
          x += 8;
          continue;
        }
        out[start + (x >> 3)] |= 128 >> (x & 7);
        x++;
      }
    }
  }
}
