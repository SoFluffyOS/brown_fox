import 'dart:typed_data';

import 'package:fluffy_pdf/src/filters/scratch.dart';

const List<int> _lengthBase = [
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, //
  35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258, 0, 0, 0,
];
const List<int> _lengthExtra = [
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, //
  3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0, 0, 0, 0,
];
const List<int> _distanceBase = [
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, //
  257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, //
  16385, 24577, 0, 0,
];
const List<int> _distanceExtra = [
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, //
  7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13, 0, 0,
];
const List<int> _codeLengthOrder = [
  16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15, //
];

/// Whether integers are JavaScript numbers, whose shifts stop at 32 bits.
const bool _isJavaScript = bool.fromEnvironment('dart.library.js_interop');

/// The most a stream may expand to, so a small file cannot fill memory.
const int maxInflatedBytes = 1 << 30;

/// Decompresses a zlib or raw DEFLATE stream.
///
/// Damaged input is normal in PDF files: whatever was decoded before the
/// damage is returned rather than thrown away. [sizeHint] is the expected
/// size of the result.
///
/// With [memory], the result is only good until the next one that uses it.
Uint8List inflate(
  Uint8List input, {
  int sizeHint = 0,
  Scratch<Uint8List>? memory,
}) {
  final inflater = _Inflater(input, sizeHint, memory?.take());
  inflater.run(_zlibHeaderLength(input));
  memory?.put(inflater._output);
  return inflater.result();
}

int _zlibHeaderLength(Uint8List input) {
  if (input.length < 2) return 0;
  final isDeflate = input[0] & 0x0F == 8;
  final isChecked = ((input[0] << 8) | input[1]) % 31 == 0;
  if (isDeflate && isChecked) return 2;
  return 0;
}

/// A decoding table indexed by the next bits of the stream, least
/// significant first. An entry is `symbol << 4 | length`; 0 is no code.
/// Codes longer than [bits] go through [_longSymbol].
final class _Table {
  _Table(this.bits) : entries = Uint16List(1 << bits);

  final int bits;
  final Uint16List entries;
  final Uint16List count = Uint16List(16);
  final Uint16List symbols = Uint16List(288);
  final Uint16List _offsets = Uint16List(17);
  final Uint16List _next = Uint16List(17);

  void build(Uint8List lengths, int start, int length) {
    count.fillRange(0, 16, 0);
    for (var i = 0; i < length; i++) {
      count[lengths[start + i]]++;
    }
    count[0] = 0;
    var code = 0;
    _offsets[1] = 0;
    for (var size = 1; size < 16; size++) {
      code = (code + count[size - 1]) << 1;
      _next[size] = code;
      _offsets[size + 1] = _offsets[size] + count[size];
    }
    entries.fillRange(0, entries.length, 0);
    for (var symbol = 0; symbol < length; symbol++) {
      final size = lengths[start + symbol];
      if (size == 0) continue;
      symbols[_offsets[size]++] = symbol;
      final value = _next[size]++;
      if (size > bits) continue;
      var reversed = 0;
      for (var bit = 0; bit < size; bit++) {
        reversed |= ((value >> bit) & 1) << (size - 1 - bit);
      }
      final entry = (symbol << 4) | size;
      final step = 1 << size;
      for (var at = reversed; at < entries.length; at += step) {
        entries[at] = entry;
      }
    }
  }
}

final class _Inflater {
  _Inflater(this._input, int sizeHint, Uint8List? memory)
    : _output =
          memory ??
          Uint8List(
            switch (sizeHint) {
              > 0 && < maxInflatedBytes => sizeHint,
              _ => (_input.length * 4).clamp(1024, 1 << 26),
            },
          );

  static final _Table _literals = _Table(11);
  static final _Table _distances = _Table(9);
  static final _Table _codeLengths = _Table(7);
  static final Uint8List _lengths = Uint8List(320);

  static final Uint16List _lengthBases = Uint16List.fromList(_lengthBase);
  static final Uint8List _lengthExtras = Uint8List.fromList(_lengthExtra);
  static final Uint16List _distanceBases = Uint16List.fromList(_distanceBase);
  static final Uint8List _distanceExtras = Uint8List.fromList(_distanceExtra);

  final Uint8List _input;
  Uint8List _output;
  int _size = 0;
  int _position = 0;
  int _buffer = 0;
  int _count = 0;

  Uint8List result() => Uint8List.sublistView(_output, 0, _size);

  void _grow(int needed) {
    var capacity = _output.length * 2;
    while (capacity < needed) {
      capacity *= 2;
    }
    final grown = Uint8List(capacity);
    grown.setRange(0, _size, _output);
    _output = grown;
  }

  /// Takes [need] bits, at most 16. Missing input reads as zeros; the callers
  /// notice through [_isPastEnd].
  int _bits(int need) {
    while (_count < need) {
      if (_position < _input.length) {
        _buffer |= _input[_position] << _count;
      }
      _position++;
      _count += 8;
    }
    final value = _buffer & ((1 << need) - 1);
    _buffer >>>= need;
    _count -= need;
    return value;
  }

  bool get _isPastEnd => _position - (_count >> 3) > _input.length;

  void run(int start) {
    _position = start;
    while (true) {
      final isLast = _bits(1) == 1;
      final isWhole = switch (_bits(2)) {
        0 => _stored(),
        1 => _fixed(),
        2 => _dynamic(),
        _ => false,
      };
      if (!isWhole || isLast || _isPastEnd) return;
    }
  }

  bool _stored() {
    _position -= _count >> 3;
    _buffer = 0;
    _count = 0;
    if (_position + 4 > _input.length) return false;
    var length = _input[_position] | (_input[_position + 1] << 8);
    _position += 4;
    final isWhole = _position + length <= _input.length;
    if (!isWhole) length = _input.length - _position;
    if (_size + length > _output.length) _grow(_size + length);
    _output.setRange(_size, _size + length, _input, _position);
    _size += length;
    _position += length;
    return isWhole;
  }

  bool _fixed() {
    _lengths
      ..fillRange(0, 144, 8)
      ..fillRange(144, 256, 9)
      ..fillRange(256, 280, 7)
      ..fillRange(280, 288, 8)
      ..fillRange(288, 318, 5);
    _literals.build(_lengths, 0, 288);
    _distances.build(_lengths, 288, 30);
    return _codes();
  }

  bool _dynamic() {
    final literalCount = _bits(5) + 257;
    final distanceCount = _bits(5) + 1;
    final codeLengthCount = _bits(4) + 4;
    _lengths.fillRange(0, 19, 0);
    for (var i = 0; i < codeLengthCount; i++) {
      _lengths[_codeLengthOrder[i]] = _bits(3);
    }
    _codeLengths.build(_lengths, 0, 19);
    final total = literalCount + distanceCount;
    var index = 0;
    while (index < total) {
      if (_isPastEnd) return false;
      final symbol = _symbol(_codeLengths);
      if (symbol < 0) return false;
      if (symbol < 16) {
        _lengths[index++] = symbol;
        continue;
      }
      if (symbol == 16 && index == 0) return false;
      final value = switch (symbol) {
        16 => _lengths[index - 1],
        _ => 0,
      };
      final repeat = switch (symbol) {
        16 => 3 + _bits(2),
        17 => 3 + _bits(3),
        _ => 11 + _bits(7),
      };
      if (index + repeat > total) return false;
      _lengths.fillRange(index, index + repeat, value);
      index += repeat;
    }
    _literals.build(_lengths, 0, literalCount);
    _distances.build(_lengths, literalCount, distanceCount);
    return _codes();
  }

  int _symbol(_Table table) {
    while (_count < 15) {
      if (_position < _input.length) {
        _buffer |= _input[_position] << _count;
      }
      _position++;
      _count += 8;
    }
    final entry = table.entries[_buffer & (table.entries.length - 1)];
    if (entry == 0) return _longSymbol(table);
    final size = entry & 15;
    _buffer >>>= size;
    _count -= size;
    return entry >> 4;
  }

  int _longSymbol(_Table table) {
    var code = 0;
    var first = 0;
    var index = 0;
    for (var size = 1; size <= 15; size++) {
      code |= (_buffer >> (size - 1)) & 1;
      final count = table.count[size];
      if (code - count < first) {
        _buffer >>>= size;
        _count -= size;
        return table.symbols[index + code - first];
      }
      index += count;
      first = (first + count) << 1;
      code <<= 1;
    }
    return -1;
  }

  /// Decodes a block up to near the end of the input or of the output, with
  /// reads and copies of 64 bits. Returns true at the end of the block. What
  /// it does not know, it leaves to [_codes].
  bool _wideCodes() {
    final input = _input;
    final output = _output;
    final source = ByteData.sublistView(input);
    final target = ByteData.sublistView(output);
    final literals = _literals.entries;
    final literalMask = literals.length - 1;
    final distances = _distances.entries;
    final distanceMask = distances.length - 1;
    final lengthBases = _lengthBases;
    final lengthExtras = _lengthExtras;
    final distanceBases = _distanceBases;
    final distanceExtras = _distanceExtras;
    final safeEnd = input.length - 16;
    // The longest match, and what a copy may write past its end.
    final sizeEnd = output.length - 280;
    var size = _size;
    var position = _position;
    var buffer = _buffer;
    var count = _count;
    var isDone = false;
    while (position < safeEnd && size < sizeEnd) {
      if (count < 32) {
        buffer |= source.getUint32(position, Endian.little) << count;
        position += 4;
        count += 32;
      }
      var entry = literals[buffer & literalMask];
      if (entry == 0) break;
      if (entry < 4096) {
        // Two short codes always fit into what is there, and often a third.
        output[size++] = entry >> 4;
        var bits = entry & 15;
        buffer >>>= bits;
        count -= bits;
        entry = literals[buffer & literalMask];
        if (entry == 0 || entry >= 4096) continue;
        output[size++] = entry >> 4;
        bits = entry & 15;
        buffer >>>= bits;
        count -= bits;
        continue;
      }
      final symbol = (entry >> 4) - 257;
      var bits = entry & 15;
      if (symbol < 0) {
        buffer >>>= bits;
        count -= bits;
        isDone = true;
        break;
      }
      // Peeked, not taken: a long distance code starts over on the slow path.
      var ahead = buffer >>> bits;
      var left = count - bits;
      bits = lengthExtras[symbol];
      final length = lengthBases[symbol] + (ahead & ((1 << bits) - 1));
      ahead >>>= bits;
      left -= bits;
      var next = position;
      if (left < 32) {
        ahead |= source.getUint32(next, Endian.little) << left;
        next += 4;
        left += 32;
      }
      entry = distances[ahead & distanceMask];
      if (entry == 0) break;
      bits = entry & 15;
      ahead >>>= bits;
      left -= bits;
      bits = distanceExtras[entry >> 4];
      final distance = distanceBases[entry >> 4] + (ahead & ((1 << bits) - 1));
      if (distance > size) break;
      buffer = ahead >>> bits;
      count = left - bits;
      position = next;
      final end = size + length;
      var from = size - distance;
      if (distance >= 8) {
        while (size < end) {
          target.setUint64(
            size,
            target.getUint64(from, Endian.little),
            Endian.little,
          );
          size += 8;
          from += 8;
        }
        size = end;
        continue;
      }
      while (size < end) {
        output[size++] = output[from++];
      }
    }
    // The portable loop goes on with fewer bits in its hand.
    while (count > 23) {
      count -= 8;
      position--;
    }
    _buffer = buffer & ((1 << count) - 1);
    _count = count;
    _position = position;
    _size = size;
    return isDone;
  }

  /// Decodes a block. The bit buffer never holds more than 30 bits, so this
  /// also works where integers are JavaScript numbers.
  bool _codes() {
    final input = _input;
    final literals = _literals.entries;
    final literalMask = literals.length - 1;
    final distances = _distances.entries;
    final distanceMask = distances.length - 1;
    final safeEnd = input.length - 8;
    var output = _output;
    var size = _size;

    while (true) {
      if (size + 300 > output.length) {
        _size = size;
        if (size > maxInflatedBytes) return false;
        _grow(size + 300);
        output = _output;
      }
      if (!_isJavaScript) {
        // Comes back here after each code that the wide loop does not know.
        _size = size;
        if (_wideCodes()) return true;
        size = _size;
        if (size + 260 > output.length) continue;
      } else if (_position < safeEnd) {
        // Everything stays in locals while there is plenty of input.
        var position = _position;
        var buffer = _buffer;
        var count = _count;
        final sizeEnd = output.length - 260;
        var isDone = false;
        while (position < safeEnd && size <= sizeEnd) {
          while (count < 15) {
            buffer |= input[position++] << count;
            count += 8;
          }
          var entry = literals[buffer & literalMask];
          if (entry == 0) break;
          var bits = entry & 15;
          if (entry < 4096) {
            buffer >>>= bits;
            count -= bits;
            output[size++] = entry >> 4;
            continue;
          }
          final symbol = (entry >> 4) - 257;
          if (symbol < 0) {
            buffer >>>= bits;
            count -= bits;
            isDone = true;
            break;
          }
          // Peeked, not taken: a long distance code starts over on the slow path.
          final savedBuffer = buffer;
          final savedCount = count;
          final savedPosition = position;
          buffer >>>= bits;
          count -= bits;
          bits = _lengthExtra[symbol];
          while (count < bits) {
            buffer |= input[position++] << count;
            count += 8;
          }
          final length = _lengthBase[symbol] + (buffer & ((1 << bits) - 1));
          buffer >>>= bits;
          count -= bits;
          while (count < 15) {
            buffer |= input[position++] << count;
            count += 8;
          }
          entry = distances[buffer & distanceMask];
          if (entry == 0) {
            buffer = savedBuffer;
            count = savedCount;
            position = savedPosition;
            break;
          }
          bits = entry & 15;
          buffer >>>= bits;
          count -= bits;
          bits = _distanceExtra[entry >> 4];
          while (count < bits) {
            buffer |= input[position++] << count;
            count += 8;
          }
          final distance =
              _distanceBase[entry >> 4] + (buffer & ((1 << bits) - 1));
          buffer >>>= bits;
          count -= bits;
          if (distance > size || distance == 0) {
            _size = size;
            return false;
          }
          final end = size + length;
          for (var from = size - distance; size < end; size++, from++) {
            output[size] = output[from];
          }
        }
        _position = position;
        _buffer = buffer;
        _count = count;
        if (isDone) {
          _size = size;
          return true;
        }
        if (size > output.length - 260) continue;
      }

      final symbol = _symbol(_literals);
      if (symbol < 0 || _isPastEnd) {
        _size = size;
        return false;
      }
      if (symbol < 256) {
        output[size++] = symbol;
        continue;
      }
      if (symbol == 256) {
        _size = size;
        return true;
      }
      final length =
          _lengthBase[symbol - 257] + _bits(_lengthExtra[symbol - 257]);
      final distanceSymbol = _symbol(_distances);
      if (distanceSymbol < 0) {
        _size = size;
        return false;
      }
      final distance =
          _distanceBase[distanceSymbol] + _bits(_distanceExtra[distanceSymbol]);
      if (distance > size || distance == 0 || _isPastEnd) {
        _size = size;
        return false;
      }
      for (var i = 0; i < length; i++, size++) {
        output[size] = output[size - distance];
      }
    }
  }
}
