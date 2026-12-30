import 'dart:typed_data';

/// RC4 with [key] over [data]. Encrypting and decrypting are the same.
Uint8List rc4(Uint8List key, Uint8List data) {
  final state = Uint8List(256);
  for (var i = 0; i < 256; i++) {
    state[i] = i;
  }
  var j = 0;
  for (var i = 0; i < 256; i++) {
    j = (j + state[i] + key[i % key.length]) & 255;
    final swap = state[i];
    state[i] = state[j];
    state[j] = swap;
  }
  final out = Uint8List(data.length);
  var a = 0;
  var b = 0;
  for (var i = 0; i < data.length; i++) {
    a = (a + 1) & 255;
    final x = state[a];
    b = (b + x) & 255;
    final y = state[b];
    state[a] = y;
    state[b] = x;
    out[i] = data[i] ^ state[(x + y) & 255];
  }
  return out;
}

int _double(int value) => ((value << 1) ^ ((value >> 7) * 0x11B)) & 255;

final Uint8List _box = () {
  final box = Uint8List(256);
  var p = 1;
  var q = 1;
  do {
    p = p ^ _double(p);
    q ^= q << 1;
    q ^= q << 2;
    q ^= q << 4;
    q &= 255;
    if (q & 0x80 != 0) q ^= 0x09;
    int turn(int by) => ((q << by) | (q >> (8 - by))) & 255;
    box[p] = q ^ turn(1) ^ turn(2) ^ turn(3) ^ turn(4) ^ 0x63;
  } while (p != 1);
  box[0] = 0x63;
  return box;
}();

final Uint8List _inverseBox = () {
  final inverse = Uint8List(256);
  for (var i = 0; i < 256; i++) {
    inverse[_box[i]] = i;
  }
  return inverse;
}();

/// Inverse S-box and column mixing in one table; the other three tables of
/// the usual four are rotations of it.
final Uint32List _decryptTable = () {
  final table = Uint32List(256);
  for (var i = 0; i < 256; i++) {
    final s = _inverseBox[i];
    final s2 = _double(s);
    final s4 = _double(s2);
    final s8 = _double(s4);
    final nine = s8 ^ s;
    final eleven = s8 ^ s2 ^ s;
    final thirteen = s8 ^ s4 ^ s;
    final fourteen = s8 ^ s4 ^ s2;
    table[i] = (fourteen << 24) | (nine << 16) | (thirteen << 8) | eleven;
  }
  return table;
}();

/// AES in CBC mode with a key of 16 or 32 bytes.
final class Aes {
  Aes(Uint8List key) : _rounds = key.length ~/ 4 + 6 {
    final words = key.length ~/ 4;
    final view = ByteData.sublistView(key);
    final total = 4 * (_rounds + 1);
    _keys = Uint32List(total);
    for (var i = 0; i < words; i++) {
      _keys[i] = view.getUint32(i * 4);
    }
    var constant = 1;
    for (var i = words; i < total; i++) {
      var word = _keys[i - 1];
      if (i % words == 0) {
        word = ((word << 8) | (word >>> 24)) & 0xFFFFFFFF;
        word = _substitute(word) ^ (constant << 24);
        constant = _double(constant);
      } else if (words > 6 && i % words == 4) {
        word = _substitute(word);
      }
      _keys[i] = _keys[i - words] ^ word;
    }
    _inverseKeys = Uint32List.fromList(_keys);
    for (var i = 4; i < total - 4; i++) {
      final word = _keys[i];
      _inverseKeys[i] =
          _mixed(_box[word >>> 24], 0) ^
          _mixed(_box[(word >> 16) & 255], 8) ^
          _mixed(_box[(word >> 8) & 255], 16) ^
          _mixed(_box[word & 255], 24);
    }
  }

  final int _rounds;
  late final Uint32List _keys;
  late final Uint32List _inverseKeys;

  static int _substitute(int word) =>
      (_box[word >>> 24] << 24) |
      (_box[(word >> 16) & 255] << 16) |
      (_box[(word >> 8) & 255] << 8) |
      _box[word & 255];

  static int _mixed(int byte, int turn) {
    final word = _decryptTable[byte];
    if (turn == 0) return word;
    return ((word >>> turn) | (word << (32 - turn))) & 0xFFFFFFFF;
  }

  /// Decrypts whole blocks of [data] after the initialization vector [iv].
  Uint8List decrypt(Uint8List data, Uint8List iv) {
    final blocks = data.length ~/ 16;
    final out = Uint8List(blocks * 16);
    final input = ByteData.sublistView(data);
    final output = ByteData.sublistView(out);
    final before = ByteData.sublistView(iv);
    final previous = [for (var i = 0; i < 4; i++) before.getUint32(i * 4)];
    final keys = _inverseKeys;
    for (var block = 0; block < blocks; block++) {
      final at = block * 16;
      final c0 = input.getUint32(at);
      final c1 = input.getUint32(at + 4);
      final c2 = input.getUint32(at + 8);
      final c3 = input.getUint32(at + 12);
      var key = _rounds * 4;
      var a = c0 ^ keys[key];
      var b = c1 ^ keys[key + 1];
      var c = c2 ^ keys[key + 2];
      var d = c3 ^ keys[key + 3];
      for (var round = _rounds - 1; round > 0; round--) {
        key -= 4;
        final na = _column(a, d, c, b) ^ keys[key];
        final nb = _column(b, a, d, c) ^ keys[key + 1];
        final nc = _column(c, b, a, d) ^ keys[key + 2];
        final nd = _column(d, c, b, a) ^ keys[key + 3];
        a = na;
        b = nb;
        c = nc;
        d = nd;
      }
      output
        ..setUint32(at, _last(a, d, c, b) ^ keys[0] ^ previous[0])
        ..setUint32(at + 4, _last(b, a, d, c) ^ keys[1] ^ previous[1])
        ..setUint32(at + 8, _last(c, b, a, d) ^ keys[2] ^ previous[2])
        ..setUint32(at + 12, _last(d, c, b, a) ^ keys[3] ^ previous[3]);
      previous[0] = c0;
      previous[1] = c1;
      previous[2] = c2;
      previous[3] = c3;
    }
    return out;
  }

  static int _column(int a, int b, int c, int d) =>
      _decryptTable[a >>> 24] ^
      _mixed((b >> 16) & 255, 8) ^
      _mixed((c >> 8) & 255, 16) ^
      _mixed(d & 255, 24);

  static int _last(int a, int b, int c, int d) =>
      (_inverseBox[a >>> 24] << 24) |
      (_inverseBox[(b >> 16) & 255] << 16) |
      (_inverseBox[(c >> 8) & 255] << 8) |
      _inverseBox[d & 255];

  /// Encrypts whole blocks of [data] after the initialization vector [iv].
  Uint8List encrypt(Uint8List data, Uint8List iv) {
    final out = Uint8List(data.length ~/ 16 * 16);
    final state = Uint8List.fromList(iv);
    final next = Uint8List(16);
    for (var at = 0; at < out.length; at += 16) {
      for (var i = 0; i < 16; i++) {
        state[i] ^= data[at + i];
      }
      _addKey(state, 0);
      for (var round = 1; round <= _rounds; round++) {
        for (var i = 0; i < 16; i++) {
          next[i] = _box[state[(i + (i & 3) * 4) & 15]];
        }
        if (round < _rounds) _mixColumns(next);
        state.setAll(0, next);
        _addKey(state, round);
      }
      out.setRange(at, at + 16, state);
    }
    return out;
  }

  static void _mixColumns(Uint8List state) {
    for (var i = 0; i < 16; i += 4) {
      final a = state[i];
      final b = state[i + 1];
      final c = state[i + 2];
      final d = state[i + 3];
      final all = a ^ b ^ c ^ d;
      state[i] = a ^ all ^ _double(a ^ b);
      state[i + 1] = b ^ all ^ _double(b ^ c);
      state[i + 2] = c ^ all ^ _double(c ^ d);
      state[i + 3] = d ^ all ^ _double(d ^ a);
    }
  }

  void _addKey(Uint8List state, int round) {
    for (var i = 0; i < 16; i++) {
      state[i] ^= (_keys[round * 4 + (i >> 2)] >>> (24 - (i & 3) * 8)) & 255;
    }
  }
}
