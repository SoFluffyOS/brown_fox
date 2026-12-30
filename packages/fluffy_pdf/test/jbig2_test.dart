import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:fluffy_pdf/src/image/jbig2.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';

/// The segments of a fixture, without the header that PDF leaves out.
Uint8List _segments(String path) =>
    Uint8List.sublistView(File(path).readAsBytesSync(), 13);

Uint8List _decode(Uint8List bytes) =>
    decodeJbig2(bytes, width: 399, height: 400);

bool _isBlack(Uint8List rows, int x, int y) =>
    rows[y * 50 + (x >> 3)] & (128 >> (x & 7)) == 0;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const folder = 'test/fixtures/jbig2';
  final plain = _segments('$folder/bitmap.jbig2');

  test('decodes a generic region', () {
    final rows = _decode(plain);
    expect(_isBlack(rows, 66, 123), isTrue);
    expect(_isBlack(rows, 333, 200), isTrue);
    expect(_isBlack(rows, 200, 300), isFalse);
  });

  // Each file has the same picture, coded in another way.
  final files = [
    for (final file in Directory(folder).listSync())
      if (file.path.endsWith('.jbig2')) file.path,
  ]..sort();
  for (final path in files) {
    test('decodes ${path.split('/').last}', () {
      expect(_decode(_segments(path)), _decode(plain));
    });
  }

  test('survives damage', () {
    for (final path in files) {
      final bytes = _segments(path);
      for (var i = 0; i < bytes.length; i += 7) {
        final broken = Uint8List.fromList(bytes);
        broken[i] ^= 0x15;
        expect(_decode(broken).length, 50 * 400);
      }
      _decode(Uint8List.sublistView(bytes, 0, bytes.length ~/ 2));
    }
  });

  test('draws the image of a page', () async {
    final hex = [
      for (final byte in plain) byte.toRadixString(16).padLeft(2, '0'),
    ].join();
    final document = await PdfDocument.open(
      PdfSourceRef.bytes(
        onePage(
          'q 100 0 0 100 0 0 cm /I Do Q',
          resources: '/XObject << /I 5 0 R >>',
          more: [
            stream(
              '$hex>',
              '/Type /XObject /Subtype /Image /Width 399 /Height 400 '
                  '/ColorSpace /DeviceGray /BitsPerComponent 1 '
                  '/Filter [/ASCIIHexDecode /JBIG2Decode]',
            ),
          ],
        ),
      ),
    );
    addTearDown(document.close);
    final image = await document.render(0, width: 800);
    addTearDown(image.dispose);
    final data = await image.toByteData();
    int red(int x, int y) => data?.getUint8((y * 800 + x) * 4) ?? -1;
    expect(red(66, 123), lessThan(40));
    expect(red(200, 300), greaterThan(215));
  });
}
