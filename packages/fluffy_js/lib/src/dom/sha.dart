import 'dart:typed_data';

/// The SHA family, for `crypto.subtle.digest`.
abstract final class Sha {
  /// The digest of [data] for `SHA-1`, `SHA-256`, `SHA-384` or `SHA-512`,
  /// or `null` for another [algorithm].
  static Uint8List? digest(String algorithm, Uint8List data) =>
      switch (algorithm.toUpperCase()) {
        'SHA-1' => sha1(data),
        'SHA-256' => sha256(data),
        'SHA-384' => sha512(data, small: true),
        'SHA-512' => sha512(data),
        _ => null,
      };

  static int _rotl32(int value, int bits) =>
      ((value << bits) | (value >>> (32 - bits))) & 0xFFFFFFFF;

  static int _rotr32(int value, int bits) =>
      ((value >>> bits) | (value << (32 - bits))) & 0xFFFFFFFF;

  /// [data] padded to a multiple of [block] bytes, ending in the bit length
  /// written over [lengthBytes] bytes.
  static Uint8List _pad(Uint8List data, int block, int lengthBytes) {
    final total =
        ((data.length + 1 + lengthBytes + block - 1) ~/ block) * block;
    final padded = Uint8List(total)
      ..setRange(0, data.length, data)
      ..[data.length] = 0x80;
    final view = ByteData.view(padded.buffer);
    view.setUint64(total - 8, data.length * 8);
    return padded;
  }

  static Uint8List sha1(Uint8List data) {
    final padded = _pad(data, 64, 8);
    final view = ByteData.view(padded.buffer);
    var h0 = 0x67452301;
    var h1 = 0xEFCDAB89;
    var h2 = 0x98BADCFE;
    var h3 = 0x10325476;
    var h4 = 0xC3D2E1F0;
    final w = List<int>.filled(80, 0);
    for (var offset = 0; offset < padded.length; offset += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = view.getUint32(offset + i * 4);
      }
      for (var i = 16; i < 80; i++) {
        w[i] = _rotl32(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
      }
      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      for (var i = 0; i < 80; i++) {
        final (f, k) = switch (i) {
          < 20 => ((b & c) | (~b & d), 0x5A827999),
          < 40 => (b ^ c ^ d, 0x6ED9EBA1),
          < 60 => ((b & c) | (b & d) | (c & d), 0x8F1BBCDC),
          _ => (b ^ c ^ d, 0xCA62C1D6),
        };
        final temp =
            (_rotl32(a, 5) + (f & 0xFFFFFFFF) + e + k + w[i]) & 0xFFFFFFFF;
        e = d;
        d = c;
        c = _rotl32(b, 30);
        b = a;
        a = temp;
      }
      h0 = (h0 + a) & 0xFFFFFFFF;
      h1 = (h1 + b) & 0xFFFFFFFF;
      h2 = (h2 + c) & 0xFFFFFFFF;
      h3 = (h3 + d) & 0xFFFFFFFF;
      h4 = (h4 + e) & 0xFFFFFFFF;
    }
    final out = ByteData(20);
    for (final (index, value) in [h0, h1, h2, h3, h4].indexed) {
      out.setUint32(index * 4, value);
    }
    return out.buffer.asUint8List();
  }

  /// The first [count] primes.
  static List<int> _primes(int count) {
    final primes = <int>[];
    for (var n = 2; primes.length < count; n++) {
      if (primes.every((p) => n % p != 0)) primes.add(n);
    }
    return primes;
  }

  /// floor(n ^ (1 / [degree])) by bisection.
  static BigInt _root(BigInt n, int degree) {
    var low = BigInt.zero;
    var high = BigInt.one << ((n.bitLength ~/ degree) + 1);
    while (low < high) {
      final mid = (low + high + BigInt.one) >> 1;
      switch (mid.pow(degree) <= n) {
        case true:
          low = mid;
        case false:
          high = mid - BigInt.one;
      }
    }
    return low;
  }

  /// The first [bits] bits of the fractional part of the [degree]th root of
  /// each of the primes from [skip] on, as the SHA constants are defined.
  static List<int> _fractions(int count, int degree, int bits, {int skip = 0}) {
    final mask = (BigInt.one << bits) - BigInt.one;
    return [
      for (final prime in _primes(count + skip).skip(skip))
        (_root(BigInt.from(prime) << (bits * degree), degree) & mask)
            .toSigned(64)
            .toInt(),
    ];
  }

  static final List<int> _k256 = _fractions(64, 3, 32);
  static final List<int> _k512 = _fractions(80, 3, 64);
  static final List<int> _h256 = _fractions(8, 2, 32);
  static final List<int> _h512 = _fractions(8, 2, 64);
  static final List<int> _h384 = _fractions(8, 2, 64, skip: 8);

  static Uint8List sha256(Uint8List data) {
    final padded = _pad(data, 64, 8);
    final view = ByteData.view(padded.buffer);
    final h = List<int>.of(_h256);
    final w = List<int>.filled(64, 0);
    for (var offset = 0; offset < padded.length; offset += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = view.getUint32(offset + i * 4);
      }
      for (var i = 16; i < 64; i++) {
        final s0 =
            _rotr32(w[i - 15], 7) ^ _rotr32(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 =
            _rotr32(w[i - 2], 17) ^ _rotr32(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
      }
      var [a, b, c, d, e, f, g, hh] = h;
      for (var i = 0; i < 64; i++) {
        final s1 = _rotr32(e, 6) ^ _rotr32(e, 11) ^ _rotr32(e, 25);
        final ch = (e & f) ^ (~e & 0xFFFFFFFF & g);
        final t1 = (hh + s1 + ch + _k256[i] + w[i]) & 0xFFFFFFFF;
        final s0 = _rotr32(a, 2) ^ _rotr32(a, 13) ^ _rotr32(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final t2 = (s0 + maj) & 0xFFFFFFFF;
        hh = g;
        g = f;
        f = e;
        e = (d + t1) & 0xFFFFFFFF;
        d = c;
        c = b;
        b = a;
        a = (t1 + t2) & 0xFFFFFFFF;
      }
      final next = [a, b, c, d, e, f, g, hh];
      for (var i = 0; i < 8; i++) {
        h[i] = (h[i] + next[i]) & 0xFFFFFFFF;
      }
    }
    final out = ByteData(32);
    for (var i = 0; i < 8; i++) {
      out.setUint32(i * 4, h[i]);
    }
    return out.buffer.asUint8List();
  }

  static int _rotr64(int value, int bits) =>
      (value >>> bits) | (value << (64 - bits));

  /// SHA-512, or SHA-384 when [small] is set.
  static Uint8List sha512(Uint8List data, {bool small = false}) {
    final total = ((data.length + 1 + 16 + 127) ~/ 128) * 128;
    final padded = Uint8List(total)
      ..setRange(0, data.length, data)
      ..[data.length] = 0x80;
    final view = ByteData.view(padded.buffer);
    view.setUint64(total - 8, data.length * 8);
    final h = List<int>.of(switch (small) {
      true => _h384,
      false => _h512,
    });
    final w = List<int>.filled(80, 0);
    for (var offset = 0; offset < padded.length; offset += 128) {
      for (var i = 0; i < 16; i++) {
        w[i] = view.getUint64(offset + i * 8);
      }
      for (var i = 16; i < 80; i++) {
        final s0 =
            _rotr64(w[i - 15], 1) ^ _rotr64(w[i - 15], 8) ^ (w[i - 15] >>> 7);
        final s1 =
            _rotr64(w[i - 2], 19) ^ _rotr64(w[i - 2], 61) ^ (w[i - 2] >>> 6);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
      }
      var [a, b, c, d, e, f, g, hh] = h;
      for (var i = 0; i < 80; i++) {
        final s1 = _rotr64(e, 14) ^ _rotr64(e, 18) ^ _rotr64(e, 41);
        final ch = (e & f) ^ (~e & g);
        final t1 = hh + s1 + ch + _k512[i] + w[i];
        final s0 = _rotr64(a, 28) ^ _rotr64(a, 34) ^ _rotr64(a, 39);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final t2 = s0 + maj;
        hh = g;
        g = f;
        f = e;
        e = d + t1;
        d = c;
        c = b;
        b = a;
        a = t1 + t2;
      }
      final next = [a, b, c, d, e, f, g, hh];
      for (var i = 0; i < 8; i++) {
        h[i] = h[i] + next[i];
      }
    }
    final out = ByteData(64);
    for (var i = 0; i < 8; i++) {
      out.setUint64(i * 8, h[i]);
    }
    final bytes = out.buffer.asUint8List();
    return switch (small) {
      true => Uint8List.sublistView(bytes, 0, 48),
      false => bytes,
    };
  }
}
