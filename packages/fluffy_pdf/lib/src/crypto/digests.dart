import 'dart:math' as math;
import 'dart:typed_data';

const int _mask = 0xFFFFFFFF;

Uint8List _padded(List<int> data, int block, {required bool bigEndian}) {
  final lengthSize = block ~/ 8;
  final total = ((data.length + lengthSize + block) ~/ block) * block;
  final bytes = Uint8List(total);
  bytes.setRange(0, data.length, data);
  bytes[data.length] = 0x80;
  final bits = data.length * 8;
  final view = ByteData.sublistView(bytes);
  if (bigEndian) {
    view.setUint32(total - 4, bits & _mask);
    view.setUint32(total - 8, bits ~/ 0x100000000);
    return bytes;
  }
  view.setUint32(total - 8, bits & _mask, Endian.little);
  view.setUint32(total - 4, bits ~/ 0x100000000, Endian.little);
  return bytes;
}

final Uint32List _md5Table = Uint32List.fromList([
  for (var i = 1; i <= 64; i++) (math.sin(i).abs() * 4294967296).floor(),
]);
const List<int> _md5Shifts = [
  7,
  12,
  17,
  22,
  5,
  9,
  14,
  20,
  4,
  11,
  16,
  23,
  6,
  10,
  15,
  21,
];

/// The MD5 digest of [data].
Uint8List md5(List<int> data) {
  final bytes = _padded(data, 64, bigEndian: false);
  final view = ByteData.sublistView(bytes);
  var a0 = 0x67452301;
  var b0 = 0xEFCDAB89;
  var c0 = 0x98BADCFE;
  var d0 = 0x10325476;
  for (var at = 0; at < bytes.length; at += 64) {
    var a = a0;
    var b = b0;
    var c = c0;
    var d = d0;
    for (var i = 0; i < 64; i++) {
      final (int f, int g) = switch (i >> 4) {
        0 => ((b & c) | (~b & _mask & d), i),
        1 => ((d & b) | (~d & _mask & c), (5 * i + 1) & 15),
        2 => (b ^ c ^ d, (3 * i + 5) & 15),
        _ => (c ^ (b | (~d & _mask)), (7 * i) & 15),
      };
      final word = view.getUint32(at + g * 4, Endian.little);
      final sum = (a + f + _md5Table[i] + word) & _mask;
      final shift = _md5Shifts[(i >> 4) * 4 + (i & 3)];
      a = d;
      d = c;
      c = b;
      b = (b + (((sum << shift) & _mask) | (sum >>> (32 - shift)))) & _mask;
    }
    a0 = (a0 + a) & _mask;
    b0 = (b0 + b) & _mask;
    c0 = (c0 + c) & _mask;
    d0 = (d0 + d) & _mask;
  }
  final out = ByteData(16)
    ..setUint32(0, a0, Endian.little)
    ..setUint32(4, b0, Endian.little)
    ..setUint32(8, c0, Endian.little)
    ..setUint32(12, d0, Endian.little);
  return out.buffer.asUint8List();
}

/// The first 80 primes, whose roots give the constants of SHA-2.
final List<int> _primes = () {
  final primes = <int>[];
  for (var n = 2; primes.length < 80; n++) {
    if (primes.every((prime) => n % prime != 0)) primes.add(n);
  }
  return primes;
}();

/// The first 64 bits after the point of the [degree]th root of [value].
(int, int) _rootBits(int value, int degree) {
  final target = BigInt.from(value) << (64 * degree);
  var low = BigInt.zero;
  var high = BigInt.one << 70;
  while (high - low > BigInt.one) {
    final middle = (low + high) >> 1;
    if (middle.pow(degree) <= target) {
      low = middle;
    } else {
      high = middle;
    }
  }
  final word = BigInt.from(_mask);
  return (((low >> 32) & word).toInt(), (low & word).toInt());
}

final List<(int, int)> _cubeRoots = [
  for (final prime in _primes) _rootBits(prime, 3),
];
final List<(int, int)> _squareRoots = [
  for (final prime in _primes.take(16)) _rootBits(prime, 2),
];

int _rotate(int value, int by) =>
    ((value >>> by) | (value << (32 - by))) & _mask;

/// The SHA-256 digest of [data].
Uint8List sha256(List<int> data) {
  final bytes = _padded(data, 64, bigEndian: true);
  final view = ByteData.sublistView(bytes);
  final hash = Uint32List.fromList([
    for (var i = 0; i < 8; i++) _squareRoots[i].$1,
  ]);
  final w = Uint32List(64);
  for (var at = 0; at < bytes.length; at += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = view.getUint32(at + i * 4);
    }
    for (var i = 16; i < 64; i++) {
      final x = w[i - 15];
      final y = w[i - 2];
      final s0 = _rotate(x, 7) ^ _rotate(x, 18) ^ (x >>> 3);
      final s1 = _rotate(y, 17) ^ _rotate(y, 19) ^ (y >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & _mask;
    }
    var [a, b, c, d, e, f, g, h] = hash;
    for (var i = 0; i < 64; i++) {
      final s1 = _rotate(e, 6) ^ _rotate(e, 11) ^ _rotate(e, 25);
      final choice = (e & f) ^ (~e & _mask & g);
      final t1 = (h + s1 + choice + _cubeRoots[i].$1 + w[i]) & _mask;
      final s0 = _rotate(a, 2) ^ _rotate(a, 13) ^ _rotate(a, 22);
      final majority = (a & b) ^ (a & c) ^ (b & c);
      h = g;
      g = f;
      f = e;
      e = (d + t1) & _mask;
      d = c;
      c = b;
      b = a;
      a = (t1 + s0 + majority) & _mask;
    }
    for (final (i, value) in [a, b, c, d, e, f, g, h].indexed) {
      hash[i] = (hash[i] + value) & _mask;
    }
  }
  final out = ByteData(32);
  for (var i = 0; i < 8; i++) {
    out.setUint32(i * 4, hash[i]);
  }
  return out.buffer.asUint8List();
}

const List<(int, int)> _sha384Start = [
  (0xcbbb9d5d, 0xc1059ed8), (0x629a292a, 0x367cd507), //
  (0x9159015a, 0x3070dd17), (0x152fecd8, 0xf70e5939),
  (0x67332667, 0xffc00b31), (0x8eb44a87, 0x68581511),
  (0xdb0c2e0d, 0x64f98fa7), (0x47b5481d, 0xbefa4fa4),
];

/// The SHA-512 digest of [data].
Uint8List sha512(List<int> data) =>
    _sha512(data, _squareRoots.take(8).toList(), 64);

/// The SHA-384 digest of [data].
Uint8List sha384(List<int> data) => _sha512(data, _sha384Start, 48);

/// SHA-512 on pairs of 32-bit words, since integers on the web have 53 bits.
Uint8List _sha512(List<int> data, List<(int, int)> start, int size) {
  final bytes = _padded(data, 128, bigEndian: true);
  final view = ByteData.sublistView(bytes);
  final hash = Uint32List(16);
  for (final (i, (high, low)) in start.indexed) {
    hash[i * 2] = high;
    hash[i * 2 + 1] = low;
  }
  final w = Uint32List(160);
  final v = Uint32List(16);
  for (var at = 0; at < bytes.length; at += 128) {
    for (var i = 0; i < 32; i++) {
      w[i] = view.getUint32(at + i * 4);
    }
    for (var i = 32; i < 160; i += 2) {
      final xh = w[i - 30];
      final xl = w[i - 29];
      final yh = w[i - 4];
      final yl = w[i - 3];
      final s0h = _high(xh, xl, 1) ^ _high(xh, xl, 8) ^ (xh >>> 7);
      final s0l =
          _high(xl, xh, 1) ^
          _high(xl, xh, 8) ^
          (((xl >>> 7) | (xh << 25)) & _mask);
      final s1h = _high(yh, yl, 19) ^ _high(yl, yh, 29) ^ (yh >>> 6);
      final s1l =
          _high(yl, yh, 19) ^
          _high(yh, yl, 29) ^
          (((yl >>> 6) | (yh << 26)) & _mask);
      final low = w[i - 31] + s0l + w[i - 13] + s1l;
      w[i + 1] = low & _mask;
      w[i] = (w[i - 32] + s0h + w[i - 14] + s1h + low ~/ 0x100000000) & _mask;
    }
    v.setAll(0, hash);
    for (var i = 0; i < 80; i++) {
      final eh = v[8];
      final el = v[9];
      final s1h = _high(eh, el, 14) ^ _high(eh, el, 18) ^ _high(el, eh, 9);
      final s1l = _high(el, eh, 14) ^ _high(el, eh, 18) ^ _high(eh, el, 9);
      final chooseH = (eh & v[10]) ^ (~eh & _mask & v[12]);
      final chooseL = (el & v[11]) ^ (~el & _mask & v[13]);
      final (kh, kl) = _cubeRoots[i];
      final t1l = v[15] + s1l + chooseL + kl + w[i * 2 + 1];
      final t1h =
          (v[14] + s1h + chooseH + kh + w[i * 2] + t1l ~/ 0x100000000) & _mask;
      final ah = v[0];
      final al = v[1];
      final s0h = _high(ah, al, 28) ^ _high(al, ah, 2) ^ _high(al, ah, 7);
      final s0l = _high(al, ah, 28) ^ _high(ah, al, 2) ^ _high(ah, al, 7);
      final majorH = (ah & v[2]) ^ (ah & v[4]) ^ (v[2] & v[4]);
      final majorL = (al & v[3]) ^ (al & v[5]) ^ (v[3] & v[5]);
      final t1Low = t1l & _mask;
      final dl = v[7] + t1Low;
      final dh = (v[6] + t1h + dl ~/ 0x100000000) & _mask;
      final newL = t1Low + s0l + majorL;
      final newH = (t1h + s0h + majorH + newL ~/ 0x100000000) & _mask;
      for (var n = 15; n >= 2; n--) {
        v[n] = v[n - 2];
      }
      v[8] = dh;
      v[9] = dl & _mask;
      v[0] = newH;
      v[1] = newL & _mask;
    }
    for (var i = 0; i < 16; i += 2) {
      final low = hash[i + 1] + v[i + 1];
      hash[i + 1] = low & _mask;
      hash[i] = (hash[i] + v[i] + low ~/ 0x100000000) & _mask;
    }
  }
  final out = ByteData(64);
  for (var i = 0; i < 16; i++) {
    out.setUint32(i * 4, hash[i]);
  }
  return Uint8List.sublistView(out, 0, size);
}

/// The high word of the pair rotated right by [by], under 32. Swapping the
/// arguments gives the low word, and the same for a rotation 32 longer.
int _high(int high, int low, int by) =>
    ((high >>> by) | (low << (32 - by))) & _mask;
