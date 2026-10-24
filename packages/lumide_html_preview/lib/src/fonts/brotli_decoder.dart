import 'dart:math' as math;
import 'dart:typed_data';

import 'package:lumide_html_preview/src/fonts/brotli_tables.dart';

/// Thrown when a Brotli stream is malformed or larger than allowed.
final class BrotliException implements Exception {
  const BrotliException(this.message);

  final String message;

  @override
  String toString() => 'BrotliException: $message';
}

/// Decodes the Brotli stream in [input] (RFC 7932) and returns the bytes.
///
/// [sizeHint] presizes the output, which is the uncompressed size when the
/// container knows it. [maxSize] bounds the output so a hostile stream cannot
/// ask for unlimited memory.
Uint8List brotliDecode(
  Uint8List input, {
  int sizeHint = 0,
  int maxSize = 1 << 27,
}) {
  try {
    return _Decoder(input, sizeHint, maxSize).run();
  } on RangeError {
    throw const BrotliException('corrupt stream');
  } on StateError {
    throw const BrotliException('corrupt stream');
  }
}

// ───────────── constants ─────────────

const List<int> _codeLengthOrder = [
  1, 2, 3, 4, 0, 5, 17, 6, 16, 7, 8, 9, 10, 11, 12, 13, 14, 15, //
];
const List<int> _codeLengthPrefixLength = [
  2, 2, 2, 3, 2, 2, 2, 4, 2, 2, 2, 3, 2, 2, 2, 4, //
];
const List<int> _codeLengthPrefixValue = [
  0, 4, 3, 2, 0, 4, 3, 1, 0, 4, 3, 2, 0, 4, 3, 5, //
];

/// Smallest block length and extra bits for each of the 26 block count codes.
const List<int> _blockLengthOffset = [
  1, 5, 9, 13, 17, 25, 33, 41, 49, 65, 81, 97, 113, 145, 177, 209, 241, 305, //
  369, 497, 753, 1265, 2289, 4337, 8433, 16625, //
];
const List<int> _blockLengthBits = [
  2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 6, 6, 7, 8, 9, 10, 11, 12, //
  13, 24, //
];

const List<int> _insertExtraBits = [
  0, 0, 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 7, 8, 9, 10, 12, 14, 24, //
];
const List<int> _copyExtraBits = [
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 7, 8, 9, 10, 24, //
];
const List<int> _cellPosition = [0, 1, 0, 1, 8, 9, 2, 16, 10, 17, 18];

const List<int> _dictionarySizeBits = [
  0, 0, 0, 0, 10, 10, 11, 11, 10, 10, 10, 10, 10, 9, 9, 8, 7, 7, 8, 7, 7, 6, //
  6, 5, 5, //
];
const List<int> _dictionaryOffset = [
  0, 0, 0, 0, 0, 4096, 9216, 21504, 35840, 44032, 53248, 63488, 74752, 87040, //
  93696, 100864, 104704, 106752, 108928, 113536, 115968, 118528, 119872, //
  121280, 122016, 122784, //
];

/// Per command symbol: extra bits and base for the insert and copy lengths,
/// whether the distance is implicit, and the distance context.
final class _Command {
  _Command(
    this.insertBits,
    this.copyBits,
    this.implicitDistance,
    this.context,
    this.insertOffset,
    this.copyOffset,
  );

  final int insertBits;
  final int copyBits;
  final bool implicitDistance;
  final int context;
  final int insertOffset;
  final int copyOffset;
}

final List<_Command> _commands = _buildCommands();

List<_Command> _buildCommands() {
  final insertOffsets = List<int>.filled(24, 0);
  final copyOffsets = List<int>.filled(24, 2);
  for (var index = 0; index < 23; index++) {
    insertOffsets[index + 1] =
        insertOffsets[index] + (1 << _insertExtraBits[index]);
    copyOffsets[index + 1] = copyOffsets[index] + (1 << _copyExtraBits[index]);
  }
  return [
    for (var symbol = 0; symbol < 704; symbol++)
      () {
        final cell = symbol >> 6;
        final position = _cellPosition[cell];
        final copyCode = ((position << 3) & 0x18) + (symbol & 7);
        final insertCode = (position & 0x18) + ((symbol >> 3) & 7);
        final copyOffset = copyOffsets[copyCode];
        return _Command(
          _insertExtraBits[insertCode],
          _copyExtraBits[copyCode],
          cell < 2,
          switch (copyOffset > 4) {
            true => 3,
            false => copyOffset - 2,
          },
          insertOffsets[insertCode],
          copyOffset,
        );
      }(),
  ];
}

// ───────────── bit reader ─────────────

/// Reads bits least significant first. Past the end it yields zeros and
/// remembers how many, so a stream that reads beyond its data is caught.
final class _Bits {
  _Bits(this._data);

  final Uint8List _data;
  var _position = 0;
  var _buffer = 0;
  var _count = 0;
  var _padding = 0;

  void fill(int needed) {
    while (_count < needed) {
      var byte = 0;
      if (_position < _data.length) {
        byte = _data[_position++];
      } else {
        _padding++;
      }
      _buffer |= byte << _count;
      _count += 8;
    }
  }

  int read(int bits) {
    if (bits == 0) return 0;
    fill(bits);
    final value = _buffer & ((1 << bits) - 1);
    _buffer >>= bits;
    _count -= bits;
    return value;
  }

  int get buffer => _buffer;

  void drop(int bits) {
    _buffer >>= bits;
    _count -= bits;
  }

  /// Whether more bits were consumed than the input holds.
  bool get overrun => _padding * 8 > _count;

  /// Skips to the next byte; the skipped bits must be zero.
  bool alignToByte() {
    final partial = _count & 7;
    if (partial == 0) return true;
    final bits = read(partial);
    return bits == 0;
  }
}

// ───────────── prefix codes ─────────────

/// A canonical prefix code. Codes of up to eight bits resolve in one table
/// lookup; longer ones walk the length counts.
final class _Prefix {
  _Prefix._(this._fast, this._counts, this._symbols, this._single);

  final Uint16List _fast;
  final Uint16List _counts;
  final Uint16List _symbols;
  final int _single;

  factory _Prefix.fromLengths(Uint8List lengths) {
    final counts = Uint16List(16);
    var used = 0;
    var last = 0;
    for (var symbol = 0; symbol < lengths.length; symbol++) {
      final length = lengths[symbol];
      if (length == 0) continue;
      counts[length]++;
      used++;
      last = symbol;
    }
    if (used == 1) {
      return _Prefix._(Uint16List(0), counts, Uint16List(0), last);
    }
    final offsets = Uint16List(16);
    for (var length = 1; length < 15; length++) {
      offsets[length + 1] = offsets[length] + counts[length];
    }
    final symbols = Uint16List(used);
    final nextCode = Uint16List(16);
    var code = 0;
    for (var length = 1; length <= 15; length++) {
      code = (code + counts[length - 1]) << 1;
      nextCode[length] = code;
    }
    // Code 0 of length 0 must not count.
    final fast = Uint16List(256);
    for (var symbol = 0; symbol < lengths.length; symbol++) {
      final length = lengths[symbol];
      if (length == 0) continue;
      symbols[offsets[length]++] = symbol;
      final assigned = nextCode[length]++;
      if (length <= 8) {
        var reversed = 0;
        for (var bit = 0; bit < length; bit++) {
          reversed |= ((assigned >> bit) & 1) << (length - 1 - bit);
        }
        for (var slot = reversed; slot < 256; slot += 1 << length) {
          fast[slot] = (symbol << 4) | length;
        }
      }
    }
    return _Prefix._(fast, counts, symbols, -1);
  }

  int decode(_Bits bits) {
    if (_single >= 0) return _single;
    bits.fill(15);
    final entry = _fast[bits.buffer & 255];
    if (entry != 0) {
      bits.drop(entry & 15);
      return entry >> 4;
    }
    var code = 0;
    var first = 0;
    var index = 0;
    var buffer = bits.buffer;
    for (var length = 1; length <= 15; length++) {
      code |= buffer & 1;
      buffer >>= 1;
      final count = _counts[length];
      if (code - count < first) {
        bits.drop(length);
        return _symbols[index + (code - first)];
      }
      index += count;
      first += count;
      first <<= 1;
      code <<= 1;
    }
    throw const BrotliException('invalid prefix code');
  }
}

// ───────────── decoder ─────────────

final class _Decoder {
  _Decoder(Uint8List input, int sizeHint, this._maxSize)
    : _bits = _Bits(input),
      _out = Uint8List(
        math.min(
          _maxSize,
          switch (sizeHint > 0) {
            true => sizeHint,
            false => 1 << 16,
          },
        ),
      );

  final _Bits _bits;
  final int _maxSize;
  Uint8List _out;
  var _position = 0;

  // Last four distances, as a ring.
  final List<int> _distances = [16, 15, 11, 4];
  var _distanceIndex = 0;

  late final Uint8List _context = brotliContextLookup;

  Never _fail(String message) => throw BrotliException(message);

  Uint8List run() {
    _readWindowBits();
    final maxBackward = (1 << _windowBits) - 16;
    for (;;) {
      final isLast = _bits.read(1) == 1;
      if (isLast && _bits.read(1) == 1) break;
      final nibbleCode = _bits.read(2);
      if (nibbleCode == 3) {
        _skipMetadata();
        if (isLast) break;
        continue;
      }
      final nibbles = nibbleCode + 4;
      var length = 0;
      for (var index = 0; index < nibbles; index++) {
        final nibble = _bits.read(4);
        if (index + 1 == nibbles && nibbles > 4 && nibble == 0) {
          _fail('exuberant nibble');
        }
        length |= nibble << (index * 4);
      }
      length++;
      var uncompressed = false;
      if (!isLast) uncompressed = _bits.read(1) == 1;
      if (uncompressed) {
        _copyUncompressed(length);
      } else {
        _compressedBlock(length, maxBackward);
      }
      if (_bits.overrun) _fail('truncated input');
      if (isLast) break;
    }
    if (!_bits.alignToByte()) _fail('bad padding');
    if (_bits.overrun) _fail('truncated input');
    return Uint8List.sublistView(_out, 0, _position);
  }

  var _windowBits = 16;

  void _readWindowBits() {
    if (_bits.read(1) == 0) {
      _windowBits = 16;
      return;
    }
    var n = _bits.read(3);
    if (n != 0) {
      _windowBits = 17 + n;
      return;
    }
    n = _bits.read(3);
    if (n == 1) _fail('large window is not supported');
    if (n != 0) {
      _windowBits = 8 + n;
      return;
    }
    _windowBits = 17;
  }

  void _skipMetadata() {
    if (_bits.read(1) != 0) _fail('reserved bit');
    final bytes = _bits.read(2);
    if (bytes == 0) {
      // An empty block, as streaming encoders emit on flush, still pads to a
      // byte boundary.
      if (!_bits.alignToByte()) _fail('bad padding');
      return;
    }
    var length = 0;
    for (var index = 0; index < bytes; index++) {
      final value = _bits.read(8);
      if (index + 1 == bytes && bytes > 1 && value == 0) {
        _fail('exuberant metadata length');
      }
      length |= value << (index * 8);
    }
    length++;
    if (!_bits.alignToByte()) _fail('bad padding');
    for (var index = 0; index < length; index++) {
      _bits.read(8);
    }
  }

  void _ensure(int extra) {
    final needed = _position + extra;
    if (needed > _maxSize) _fail('output is larger than $_maxSize bytes');
    if (needed <= _out.length) return;
    var size = _out.length * 2;
    if (size < needed) size = needed;
    if (size > _maxSize) size = _maxSize;
    final grown = Uint8List(size)..setRange(0, _position, _out);
    _out = grown;
  }

  void _copyUncompressed(int length) {
    if (!_bits.alignToByte()) _fail('bad padding');
    _ensure(length);
    for (var index = 0; index < length; index++) {
      _out[_position++] = _bits.read(8);
    }
  }

  int _varLenUint8() {
    if (_bits.read(1) == 0) return 0;
    final n = _bits.read(3);
    if (n == 0) return 1;
    return (1 << n) + _bits.read(n);
  }

  // ───── prefix code reading ─────

  _Prefix _readPrefix(int alphabetMax, int alphabetLimit) {
    final skip = _bits.read(2);
    if (skip == 1) return _readSimple(alphabetMax, alphabetLimit);
    return _readComplex(skip, alphabetLimit);
  }

  _Prefix _readSimple(int alphabetMax, int alphabetLimit) {
    final count = _bits.read(2) + 1;
    final width = _bitLength(alphabetMax - 1);
    final symbols = <int>[];
    for (var index = 0; index < count; index++) {
      final symbol = _bits.read(width);
      if (symbol >= alphabetLimit) _fail('simple prefix symbol out of range');
      if (symbols.contains(symbol)) _fail('repeated simple prefix symbol');
      symbols.add(symbol);
    }
    final lengths = Uint8List(alphabetLimit);
    switch (count) {
      case 1:
        lengths[symbols[0]] = 1;
      case 2:
        lengths[symbols[0]] = 1;
        lengths[symbols[1]] = 1;
      case 3:
        lengths[symbols[0]] = 1;
        lengths[symbols[1]] = 2;
        lengths[symbols[2]] = 2;
      default:
        switch (_bits.read(1)) {
          case 0:
            for (final symbol in symbols) {
              lengths[symbol] = 2;
            }
          default:
            lengths[symbols[0]] = 1;
            lengths[symbols[1]] = 2;
            lengths[symbols[2]] = 3;
            lengths[symbols[3]] = 3;
        }
    }
    return _Prefix.fromLengths(lengths);
  }

  static int _bitLength(int value) {
    var bits = 0;
    while (value > 0) {
      value >>= 1;
      bits++;
    }
    return bits;
  }

  _Prefix _readComplex(int skip, int alphabetLimit) {
    final codeLengthLengths = Uint8List(18);
    var space = 32;
    var numCodes = 0;
    for (var index = skip; index < 18; index++) {
      _bits.fill(4);
      final slot = _bits.buffer & 15;
      final value = _codeLengthPrefixValue[slot];
      _bits.drop(_codeLengthPrefixLength[slot]);
      codeLengthLengths[_codeLengthOrder[index]] = value;
      if (value != 0) {
        space -= 32 >> value;
        numCodes++;
        if (space <= 0) break;
      }
    }
    if (!(numCodes == 1 || space == 0)) _fail('bad code length code');
    final lengthCode = _Prefix.fromLengths(codeLengthLengths);

    final lengths = Uint8List(alphabetLimit);
    var symbol = 0;
    var previous = 8;
    var repeat = 0;
    var repeatLength = 0;
    space = 32768;
    while (symbol < alphabetLimit && space > 0) {
      final codeLength = lengthCode.decode(_bits);
      if (codeLength < 16) {
        repeat = 0;
        if (codeLength != 0) {
          lengths[symbol] = codeLength;
          previous = codeLength;
          space -= 32768 >> codeLength;
        }
        symbol++;
        continue;
      }
      final extraBits = switch (codeLength == 16) {
        true => 2,
        false => 3,
      };
      final newLength = switch (codeLength == 16) {
        true => previous,
        false => 0,
      };
      final delta = _bits.read(extraBits);
      if (repeatLength != newLength) {
        repeat = 0;
        repeatLength = newLength;
      }
      final old = repeat;
      if (repeat > 0) {
        repeat -= 2;
        repeat <<= extraBits;
      }
      repeat += delta + 3;
      final added = repeat - old;
      if (symbol + added > alphabetLimit) _fail('code lengths overflow');
      if (repeatLength != 0) {
        for (var index = 0; index < added; index++) {
          lengths[symbol + index] = repeatLength;
        }
        space -= added << (15 - repeatLength);
      }
      symbol += added;
    }
    if (space != 0) _fail('incomplete prefix code');
    return _Prefix.fromLengths(lengths);
  }

  int _readBlockLength(_Prefix lengthCode) {
    final code = lengthCode.decode(_bits);
    return _blockLengthOffset[code] + _bits.read(_blockLengthBits[code]);
  }

  /// Reads a context map of [size] entries and returns it with the number of
  /// prefix codes it chooses between.
  (int, Uint8List) _readContextMap(int size) {
    final trees = _varLenUint8() + 1;
    final map = Uint8List(size);
    if (trees <= 1) return (trees, map);
    var runPrefix = 0;
    if (_bits.read(1) == 1) runPrefix = _bits.read(4) + 1;
    final code = _readPrefix(trees + runPrefix, trees + runPrefix);
    var index = 0;
    while (index < size) {
      final symbol = code.decode(_bits);
      if (symbol == 0) {
        map[index++] = 0;
        continue;
      }
      if (symbol > runPrefix) {
        map[index++] = symbol - runPrefix;
        continue;
      }
      final repeats = _bits.read(symbol) + (1 << symbol);
      if (index + repeats > size) _fail('context map run is too long');
      index += repeats;
    }
    if (_bits.read(1) == 1) _inverseMoveToFront(map);
    return (trees, map);
  }

  static void _inverseMoveToFront(Uint8List values) {
    final list = Uint8List(256);
    for (var index = 0; index < 256; index++) {
      list[index] = index;
    }
    for (var index = 0; index < values.length; index++) {
      final slot = values[index];
      final value = list[slot];
      values[index] = value;
      for (var move = slot; move > 0; move--) {
        list[move] = list[move - 1];
      }
      list[0] = value;
    }
  }

  // ───── compressed meta-block ─────

  void _compressedBlock(int length, int maxBackward) {
    final blockTypes = List<int>.filled(3, 0);
    final blockLengths = List<int>.filled(3, 1 << 24);
    final typeCodes = List<_Prefix?>.filled(3, null);
    final lengthCodes = List<_Prefix?>.filled(3, null);
    // For each category: the second to last and the last block type.
    final typeHistory = [1, 0, 1, 0, 1, 0];
    for (var category = 0; category < 3; category++) {
      final types = _varLenUint8() + 1;
      blockTypes[category] = types;
      if (types < 2) continue;
      typeCodes[category] = _readPrefix(types + 2, types + 2);
      lengthCodes[category] = _readPrefix(26, 26);
      blockLengths[category] = _readBlockLength(lengthCodes[category]!);
    }
    final typeCount = List<int>.of(blockTypes);
    for (var category = 0; category < 3; category++) {
      blockTypes[category] = 0;
    }

    final distanceBits = _bits.read(6);
    final postfix = distanceBits & 3;
    final direct = (distanceBits >> 2) << postfix;
    final modes = Uint8List(typeCount[0]);
    for (var index = 0; index < modes.length; index++) {
      modes[index] = _bits.read(2);
    }
    final (literalTrees, literalMap) = _readContextMap(typeCount[0] << 6);
    final (distanceTrees, distanceMap) = _readContextMap(typeCount[2] << 2);

    final alphabet = 16 + direct + (48 << postfix);
    final literalCodes = [
      for (var index = 0; index < literalTrees; index++) _readPrefix(256, 256),
    ];
    final commandCodes = [
      for (var index = 0; index < typeCount[1]; index++) _readPrefix(704, 704),
    ];
    final distanceCodes = [
      for (var index = 0; index < distanceTrees; index++)
        _readPrefix(alphabet, alphabet),
    ];
    if (_bits.overrun) _fail('truncated input');

    // Distance code tables: extra bits and base for each regular code.
    final extraBits = Uint8List(alphabet);
    final offsets = Int32List(alphabet);
    {
      var index = 16;
      for (var j = 0; j < direct; j++) {
        offsets[index++] = j + 1;
      }
      var bits = 1;
      var half = 0;
      while (index < alphabet) {
        final base = direct + ((((2 + half) << bits) - 4) << postfix) + 1;
        for (var j = 0; j < (1 << postfix); j++) {
          extraBits[index] = bits;
          offsets[index] = base + j;
          index++;
        }
        bits += half;
        half ^= 1;
      }
    }

    void switchBlock(int category) {
      final types = typeCount[category];
      final code = typeCodes[category]!.decode(_bits);
      final base = category * 2;
      var type = switch (code) {
        0 => typeHistory[base],
        1 => typeHistory[base + 1] + 1,
        _ => code - 2,
      };
      if (type >= types) type -= types;
      typeHistory[base] = typeHistory[base + 1];
      typeHistory[base + 1] = type;
      blockTypes[category] = type;
      blockLengths[category] = _readBlockLength(lengthCodes[category]!);
    }

    var remaining = length;
    final dictionary = brotliDictionary;
    while (remaining > 0) {
      if (_bits.overrun) _fail('truncated input');
      if (blockLengths[1] == 0) switchBlock(1);
      blockLengths[1]--;
      final command = _commands[commandCodes[blockTypes[1]].decode(_bits)];
      var insert = command.insertOffset;
      if (command.insertBits != 0) insert += _bits.read(command.insertBits);
      final copy = command.copyOffset + _bits.read(command.copyBits);

      if (insert > 0) {
        remaining -= insert;
        _ensure(insert);
        for (var index = 0; index < insert; index++) {
          if (blockLengths[0] == 0) switchBlock(0);
          blockLengths[0]--;
          final p1 = _byteBack(1);
          final p2 = _byteBack(2);
          final mode = modes[blockTypes[0]] * 512;
          final context = _context[mode + p1] | _context[mode + 256 + p2];
          final tree = literalCodes[literalMap[(blockTypes[0] << 6) + context]];
          _out[_position++] = tree.decode(_bits);
        }
        if (_bits.overrun) _fail('truncated input');
        if (remaining <= 0) break;
      }

      var distance = 0;
      var keepsRing = false;
      if (command.implicitDistance) {
        distance = _distances[(_distanceIndex - 1) & 3];
        keepsRing = true;
      } else {
        if (blockLengths[2] == 0) switchBlock(2);
        blockLengths[2]--;
        final tree =
            distanceCodes[distanceMap[(blockTypes[2] << 2) + command.context]];
        final code = tree.decode(_bits);
        if (code < 16) {
          distance = _recentDistance(code);
          keepsRing = code == 0;
        } else {
          distance = offsets[code] + (_bits.read(extraBits[code]) << postfix);
        }
      }

      final maxDistance = switch (_position < maxBackward) {
        true => _position,
        false => maxBackward,
      };
      if (distance > maxDistance) {
        // A reference into the static dictionary.
        if (distance > 0x7FFFFFFC) _fail('distance is too large');
        if (copy < 4 || copy > 24) _fail('bad dictionary reference');
        final shift = _dictionarySizeBits[copy];
        final address = distance - maxDistance - 1;
        final wordIndex = address & ((1 << shift) - 1);
        final transform = address >> shift;
        if (transform >= 121) _fail('bad dictionary transform');
        final start = _dictionaryOffset[copy] + wordIndex * copy;
        _ensure(copy + 40);
        final written = _applyTransform(dictionary, start, copy, transform);
        if (written == 0 && distance <= 120) _fail('empty dictionary word');
        remaining -= written;
      } else {
        if (!keepsRing) {
          _distances[_distanceIndex & 3] = distance;
          _distanceIndex++;
        }
        remaining -= copy;
        _ensure(copy);
        for (var index = 0; index < copy; index++) {
          _out[_position] = _out[_position - distance];
          _position++;
        }
      }
    }
    if (remaining < 0) _fail('block length mismatch');
  }

  int _byteBack(int back) {
    if (_position < back) return 0;
    return _out[_position - back];
  }

  /// The distance a short code (0..15) stands for.
  int _recentDistance(int code) {
    if (code < 4) {
      return _distances[(_distanceIndex - 1 - code) & 3];
    }
    final base = switch (code < 10) {
      true => code - 4,
      false => code - 10,
    };
    final from = switch (code < 10) {
      true => 1,
      false => 2,
    };
    final delta = ((0x605142 >> (4 * base)) & 0xF) - 3;
    final distance = _distances[(_distanceIndex - from) & 3] + delta;
    if (distance <= 0) return 0x7FFFFFFF;
    return distance;
  }

  // ───── dictionary transforms ─────

  int _applyTransform(Uint8List words, int start, int length, int transform) {
    final prefixId = brotliTransforms[transform * 3];
    final type = brotliTransforms[transform * 3 + 1];
    final suffixId = brotliTransforms[transform * 3 + 2];
    final begin = _position;
    var at = brotliPrefixSuffixMap[prefixId];
    var count = brotliPrefixSuffix[at++];
    while (count-- > 0) {
      _out[_position++] = brotliPrefixSuffix[at++];
    }
    var word = start;
    var size = length;
    if (type <= 9) {
      size -= type;
    } else if (type >= 12 && type <= 20) {
      final skip = type - 11;
      word += skip;
      size -= skip;
    }
    if (size < 0) size = 0;
    final wordStart = _position;
    for (var index = 0; index < size; index++) {
      _out[_position++] = words[word + index];
    }
    if (type == 10) {
      _upperCase(wordStart);
    } else if (type == 11) {
      var at2 = wordStart;
      var left = size;
      while (left > 0) {
        final step = _upperCase(at2);
        at2 += step;
        left -= step;
      }
    }
    at = brotliPrefixSuffixMap[suffixId];
    count = brotliPrefixSuffix[at++];
    while (count-- > 0) {
      _out[_position++] = brotliPrefixSuffix[at++];
    }
    return _position - begin;
  }

  int _upperCase(int at) {
    final first = _out[at];
    if (first < 0xC0) {
      if (first >= 0x61 && first <= 0x7A) _out[at] = first ^ 32;
      return 1;
    }
    if (first < 0xE0) {
      if (at + 1 < _position) _out[at + 1] ^= 32;
      return 2;
    }
    if (at + 2 < _position) _out[at + 2] ^= 5;
    return 3;
  }
}
