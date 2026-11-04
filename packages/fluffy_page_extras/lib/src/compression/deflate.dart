import 'dart:typed_data';

import 'package:fluffy_page_extras/src/compression/inflate.dart';

/// Writes bits least significant first, as DEFLATE wants.
final class _BitWriter {
  var _buffer = 0;
  var _count = 0;
  var _bytes = Uint8List(256);
  var _size = 0;

  void _push(int byte) {
    if (_size == _bytes.length) {
      final grown = Uint8List(_bytes.length * 2);
      grown.setRange(0, _size, _bytes);
      _bytes = grown;
    }
    _bytes[_size++] = byte;
  }

  void write(int value, int count) {
    _buffer |= value << _count;
    _count += count;
    while (_count >= 8) {
      _push(_buffer & 0xFF);
      _buffer >>= 8;
      _count -= 8;
    }
  }

  /// Writes a Huffman code, whose bits go most significant first.
  void writeCode(int code, int length) {
    var reversed = 0;
    for (var i = 0; i < length; i++) {
      reversed = (reversed << 1) | ((code >> i) & 1);
    }
    write(reversed, length);
  }

  Uint8List finish() {
    if (_count > 0) _push(_buffer & 0xFF);
    return Uint8List.sublistView(_bytes, 0, _size);
  }
}

final List<int> _lengthSymbol = _buildLengthSymbols();

List<int> _buildLengthSymbols() {
  final table = List<int>.filled(259, 0);
  for (var symbol = 0; symbol < 29; symbol++) {
    final span = 1 << lengthExtra[symbol];
    for (var i = 0; i < span; i++) {
      final length = lengthBase[symbol] + i;
      if (length <= 258) table[length] = symbol;
    }
  }
  // 258 has its own symbol, not the last one of the 227 range.
  table[258] = 28;
  return table;
}

int _distanceSymbol(int distance) {
  var symbol = 29;
  while (distanceBase[symbol] > distance) {
    symbol--;
  }
  return symbol;
}

const int _window = 32768;
const int _hashBits = 15;
const int _maxChain = 48;

void _writeLiteral(_BitWriter out, int symbol) {
  switch (symbol) {
    case < 144:
      out.writeCode(0x30 + symbol, 8);
    case < 256:
      out.writeCode(0x190 + symbol - 144, 9);
    case < 280:
      out.writeCode(symbol - 256, 7);
    default:
      out.writeCode(0xC0 + symbol - 280, 8);
  }
}

/// Compresses [data] into a raw DEFLATE stream: LZ77 matches over a 32 KiB
/// window coded with the fixed Huffman tables, or stored blocks when that
/// would not make the data smaller.
Uint8List deflateRaw(Uint8List data) {
  final out = _BitWriter()
    ..write(1, 1)
    ..write(1, 2);
  final head = Int32List(1 << _hashBits)..fillRange(0, 1 << _hashBits, -1);
  final previous = Int32List(_window);

  int hashAt(int index) {
    final value =
        (data[index] << 16) | (data[index + 1] << 8) | data[index + 2];
    return ((value * 0x9E3779B1) >> 8) & ((1 << _hashBits) - 1);
  }

  void insert(int index) {
    if (index + 2 >= data.length) return;
    final hash = hashAt(index);
    previous[index & (_window - 1)] = head[hash];
    head[hash] = index;
  }

  var index = 0;
  while (index < data.length) {
    var bestLength = 0;
    var bestDistance = 0;
    if (index + 2 < data.length) {
      var candidate = head[hashAt(index)];
      var chain = _maxChain;
      final limit = switch (data.length - index > 258) {
        true => 258,
        false => data.length - index,
      };
      while (candidate >= 0 && chain-- > 0 && index - candidate <= _window) {
        var length = 0;
        while (length < limit &&
            data[candidate + length] == data[index + length]) {
          length++;
        }
        if (length > bestLength) {
          bestLength = length;
          bestDistance = index - candidate;
          if (length == limit) break;
        }
        final next = previous[candidate & (_window - 1)];
        if (next >= candidate) break;
        candidate = next;
      }
    }
    if (bestLength >= 3) {
      final lengthSymbol = _lengthSymbol[bestLength];
      _writeLiteral(out, 257 + lengthSymbol);
      final extraBits = lengthExtra[lengthSymbol];
      if (extraBits > 0) {
        out.write(bestLength - lengthBase[lengthSymbol], extraBits);
      }
      final distanceSymbol = _distanceSymbol(bestDistance);
      out.writeCode(distanceSymbol, 5);
      final distanceBits = distanceExtra[distanceSymbol];
      if (distanceBits > 0) {
        out.write(bestDistance - distanceBase[distanceSymbol], distanceBits);
      }
      for (var i = 0; i < bestLength; i++) {
        insert(index + i);
      }
      index += bestLength;
      continue;
    }
    _writeLiteral(out, data[index]);
    insert(index);
    index++;
  }
  _writeLiteral(out, 256);
  final packed = out.finish();
  if (packed.length <= data.length + 5 * (data.length ~/ 65535 + 1)) {
    return packed;
  }
  return _stored(data);
}

Uint8List _stored(Uint8List data) {
  final blocks = BytesBuilder(copy: false);
  var offset = 0;
  do {
    final size = switch (data.length - offset > 65535) {
      true => 65535,
      false => data.length - offset,
    };
    final isLast = offset + size >= data.length;
    blocks.add([
      switch (isLast) {
        true => 1,
        false => 0,
      },
      size & 0xFF,
      size >> 8,
      ~size & 0xFF,
      (~size >> 8) & 0xFF,
    ]);
    blocks.add(Uint8List.sublistView(data, offset, offset + size));
    offset += size;
  } while (offset < data.length);
  return blocks.takeBytes();
}
