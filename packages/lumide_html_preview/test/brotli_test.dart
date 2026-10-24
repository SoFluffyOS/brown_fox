import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/src/fonts/brotli_decoder.dart';

Uint8List fixture(String name) =>
    File('test/fixtures/brotli/$name').readAsBytesSync();

void main() {
  test('text compressed at several qualities decodes to the original', () {
    final expected = fixture('page.txt');
    for (final name in const [
      'page.q1.br',
      'page.q5.br',
      'page.q11.br',
      'page.w10.br',
    ]) {
      expect(brotliDecode(fixture(name)), expected, reason: name);
    }
  });

  test('static dictionary references and transforms are reproduced', () {
    // The sample is English the dictionary knows, so the quality 11 stream
    // is largely dictionary words with transforms such as capitals.
    final decoded = String.fromCharCodes(brotliDecode(fixture('page.q11.br')));
    expect(decoded, contains('The quick brown fox jumps over the lazy dog.'));
    expect(decoded, contains('information information information.'));
  });

  test('incompressible data is stored in an uncompressed meta-block', () {
    expect(brotliDecode(fixture('noise.br')), fixture('noise.bin'));
  });

  test('empty and one-byte streams', () {
    expect(brotliDecode(fixture('empty.br')), isEmpty);
    expect(brotliDecode(fixture('letter.br')), fixture('letter.txt'));
  });

  test('an empty metadata block, as a flush leaves, pads to a byte', () {
    expect(brotliDecode(fixture('flush.br')), fixture('flush.txt'));
  });

  test('a truncated stream is an error and not a short result', () {
    final whole = fixture('page.q5.br');
    expect(
      () => brotliDecode(Uint8List.sublistView(whole, 0, whole.length - 8)),
      throwsA(isA<BrotliException>()),
    );
  });

  test('output past the limit is refused', () {
    expect(
      () => brotliDecode(fixture('page.q5.br'), maxSize: 100),
      throwsA(isA<BrotliException>()),
    );
  });

  test('garbage does not hang or crash', () {
    final bytes = Uint8List.fromList([
      for (var index = 0; index < 200; index++) (index * 37 + 11) & 0xFF,
    ]);
    expect(
      () => brotliDecode(bytes),
      anyOf(returnsNormally, throwsA(isA<BrotliException>())),
    );
  });
}
