import 'dart:typed_data';

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:fluffy_pdf/src/engine/engine_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';

/// A page with every letter in [sizes] sizes.
Uint8List _specimen(int sizes) {
  final content = StringBuffer('BT ');
  for (var i = 0; i < sizes; i++) {
    content.write('/F ${40 + i / 8} Tf 1 0 0 1 0 50 Tm ');
    content.write('(ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz) Tj ');
  }
  content.write('ET');
  return onePage(
    content.toString(),
    resources:
        '/Font << /F << /Type /Font /Subtype /Type1 '
        '/BaseFont /Helvetica >> >>',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a page with more glyphs than fit draws the rest as paths', () async {
    // Around the size where the texture is just full.
    for (var sizes = 20; sizes < 60; sizes += 3) {
      final document = await PdfDocument.open(
        PdfSourceRef.bytes(_specimen(sizes)),
      );
      final page = await EngineClient.instance.page(
        document.opened.handle,
        0,
        2,
      );
      final sprites = page.sprites;
      expect(sprites.height, lessThanOrEqualTo(4096));
      expect(sprites.pixels.length, sprites.width * sprites.height * 4);
      await document.close();
    }
  });
}
