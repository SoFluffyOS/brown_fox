import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_pdf/src/crypto/ciphers.dart';
import 'package:fluffy_pdf/src/crypto/digests.dart';
import 'package:flutter_test/flutter_test.dart';

String _hex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

Uint8List _bytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

void main() {
  test('digests match the published vectors', () {
    expect(_hex(md5(utf8.encode('abc'))), '900150983cd24fb0d6963f7d28e17f72');
    expect(_hex(md5(const [])), 'd41d8cd98f00b204e9800998ecf8427e');
    expect(
      _hex(sha256(utf8.encode('abc'))),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
    expect(
      _hex(sha384(utf8.encode('abc'))),
      'cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed'
      '8086072ba1e7cc2358baeca134c825a7',
    );
    expect(
      _hex(sha512(utf8.encode('abc'))),
      'ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a'
      '2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f',
    );
  });

  test('AES matches FIPS 197 both ways, and RC4 its known answer', () {
    final plain = _bytes('00112233445566778899aabbccddeeff');
    final zero = Uint8List(16);
    for (final (key, expected) in [
      (
        '000102030405060708090a0b0c0d0e0f',
        '69c4e0d86a7b0430d8cdb78070b4c55a',
      ),
      (
        '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f',
        '8ea2b7ca516745bfeafc49904b496089',
      ),
    ]) {
      final aes = Aes(_bytes(key));
      expect(_hex(aes.encrypt(plain, zero)), expected);
      expect(aes.decrypt(_bytes(expected), zero), plain);
    }
    expect(
      _hex(rc4(utf8.encode('Key'), utf8.encode('Plaintext'))),
      'bbf316e8d940af0ad3',
    );
  });
}
