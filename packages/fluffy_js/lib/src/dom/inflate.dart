import 'dart:typed_data';

/// Raised for compressed input that is not valid.
final class InflateException implements Exception {
  const InflateException(this.message);

  final String message;

  @override
  String toString() => message;
}

const List<int> lengthBase = [
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, //
  35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258,
];
const List<int> lengthExtra = [
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, //
  3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
];
const List<int> distanceBase = [
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, //
  257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385,
  24577,
];
const List<int> distanceExtra = [
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, //
  7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13,
];
const List<int> _codeLengthOrder = [
  16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15, //
];

/// A canonical Huffman code ready to decode: how many codes have each
/// length, and the symbols in code order.
final class _Huffman {
  _Huffman(List<int> lengths) : symbols = List<int>.filled(lengths.length, 0) {
    for (final length in lengths) {
      count[length]++;
    }
    final offsets = List<int>.filled(16, 0);
    for (var length = 1; length < 15; length++) {
      offsets[length + 1] = offsets[length] + count[length];
    }
    for (var symbol = 0; symbol < lengths.length; symbol++) {
      final length = lengths[symbol];
      if (length != 0) symbols[offsets[length]++] = symbol;
    }
  }

  final List<int> count = List<int>.filled(16, 0);
  final List<int> symbols;
}

final _Huffman _fixedLiterals = _Huffman([
  for (var i = 0; i < 288; i++)
    switch (i) {
      < 144 => 8,
      < 256 => 9,
      < 280 => 7,
      _ => 8,
    },
]);
final _Huffman _fixedDistances = _Huffman(List<int>.filled(30, 5));

/// What an inflate pass produced and how much input it used.
typedef Inflated = ({Uint8List bytes, int consumed});

/// Decompresses a raw DEFLATE stream that starts at [start] in [input].
Inflated inflateRaw(Uint8List input, [int start = 0]) {
  final reader = _Inflater(input, start);
  reader.run();
  return (bytes: reader.result(), consumed: reader.consumed);
}

final class _Inflater {
  _Inflater(this.input, this.start) : position = start;

  final Uint8List input;
  final int start;
  int position;
  var _bitBuffer = 0;
  var _bitCount = 0;
  var _output = Uint8List(1024);
  var _size = 0;

  int get consumed => position - start - _bitCount ~/ 8;

  Uint8List result() => Uint8List.sublistView(_output, 0, _size);

  int _bits(int need) {
    var value = _bitBuffer;
    while (_bitCount < need) {
      if (position >= input.length) {
        throw const InflateException('unexpected end of compressed data');
      }
      value |= input[position++] << _bitCount;
      _bitCount += 8;
    }
    _bitBuffer = value >> need;
    _bitCount -= need;
    return value & ((1 << need) - 1);
  }

  int _decode(_Huffman huffman) {
    var code = 0;
    var first = 0;
    var index = 0;
    for (var length = 1; length <= 15; length++) {
      code |= _bits(1);
      final count = huffman.count[length];
      if (code - count < first) return huffman.symbols[index + (code - first)];
      index += count;
      first += count;
      first <<= 1;
      code <<= 1;
    }
    throw const InflateException('invalid Huffman code');
  }

  void _put(int byte) {
    if (_size == _output.length) {
      final grown = Uint8List(_output.length * 2);
      grown.setRange(0, _size, _output);
      _output = grown;
    }
    _output[_size++] = byte;
  }

  void _codes(_Huffman literals, _Huffman distances) {
    while (true) {
      final symbol = _decode(literals);
      if (symbol < 256) {
        _put(symbol);
        continue;
      }
      if (symbol == 256) return;
      final lengthIndex = symbol - 257;
      if (lengthIndex >= 29) {
        throw const InflateException('invalid length code');
      }
      final copyLength =
          lengthBase[lengthIndex] + _bits(lengthExtra[lengthIndex]);
      final distanceSymbol = _decode(distances);
      if (distanceSymbol >= 30) {
        throw const InflateException('invalid distance code');
      }
      final distance =
          distanceBase[distanceSymbol] + _bits(distanceExtra[distanceSymbol]);
      if (distance > _size) {
        throw const InflateException('invalid distance too far back');
      }
      for (var i = 0; i < copyLength; i++) {
        _put(_output[_size - distance]);
      }
    }
  }

  void _stored() {
    _bitBuffer = 0;
    _bitCount = 0;
    if (position + 4 > input.length) {
      throw const InflateException('unexpected end of compressed data');
    }
    final length = input[position] | (input[position + 1] << 8);
    final complement = input[position + 2] | (input[position + 3] << 8);
    if (length != (~complement & 0xFFFF)) {
      throw const InflateException('invalid stored block lengths');
    }
    position += 4;
    if (position + length > input.length) {
      throw const InflateException('unexpected end of compressed data');
    }
    for (var i = 0; i < length; i++) {
      _put(input[position + i]);
    }
    position += length;
  }

  void _dynamic() {
    final literalCount = _bits(5) + 257;
    final distanceCount = _bits(5) + 1;
    final codeLengthCount = _bits(4) + 4;
    if (literalCount > 286 || distanceCount > 30) {
      throw const InflateException('too many length or distance symbols');
    }
    final lengths = List<int>.filled(19, 0);
    for (var i = 0; i < codeLengthCount; i++) {
      lengths[_codeLengthOrder[i]] = _bits(3);
    }
    final lengthCode = _Huffman(lengths);
    final all = List<int>.filled(literalCount + distanceCount, 0);
    var index = 0;
    while (index < all.length) {
      final symbol = _decode(lengthCode);
      if (symbol < 16) {
        all[index++] = symbol;
        continue;
      }
      var repeat = 0;
      var value = 0;
      switch (symbol) {
        case 16:
          if (index == 0) {
            throw const InflateException('invalid bit length repeat');
          }
          value = all[index - 1];
          repeat = 3 + _bits(2);
        case 17:
          repeat = 3 + _bits(3);
        default:
          repeat = 11 + _bits(7);
      }
      if (index + repeat > all.length) {
        throw const InflateException('invalid bit length repeat');
      }
      for (var i = 0; i < repeat; i++) {
        all[index++] = value;
      }
    }
    if (all[256] == 0) {
      throw const InflateException('invalid code: missing end-of-block');
    }
    _codes(
      _Huffman(all.sublist(0, literalCount)),
      _Huffman(all.sublist(literalCount)),
    );
  }

  void run() {
    var last = false;
    while (!last) {
      last = _bits(1) == 1;
      switch (_bits(2)) {
        case 0:
          _stored();
        case 1:
          _codes(_fixedLiterals, _fixedDistances);
        case 2:
          _dynamic();
        default:
          throw const InflateException('invalid block type');
      }
    }
  }
}
