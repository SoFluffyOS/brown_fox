import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_js/src/dom/sha.dart';
import 'package:test/test.dart';

String hex(Uint8List? bytes) => switch (bytes) {
  final data? => data.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
  null => 'null',
};

Uint8List text(String value) => Uint8List.fromList(utf8.encode(value));

void main() {
  test('SHA-1', () {
    expect(
      hex(Sha.digest('SHA-1', text('abc'))),
      'a9993e364706816aba3e25717850c26c9cd0d89d',
    );
    expect(
      hex(Sha.digest('SHA-1', text(''))),
      'da39a3ee5e6b4b0d3255bfef95601890afd80709',
    );
  });

  test('SHA-256', () {
    expect(
      hex(Sha.digest('SHA-256', text('abc'))),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
    expect(
      hex(Sha.digest('sha-256', text(''))),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );
  });

  test('SHA-384', () {
    expect(
      hex(Sha.digest('SHA-384', text('abc'))),
      'cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7',
    );
  });

  test('SHA-512', () {
    expect(
      hex(Sha.digest('SHA-512', text('abc'))),
      'ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f',
    );
  });

  test('long input spans several blocks', () {
    expect(
      hex(Sha.digest('SHA-256', text('a' * 1000))),
      '41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3',
    );
  });

  test('unknown algorithm', () {
    expect(Sha.digest('MD5', text('x')), isNull);
  });
}
