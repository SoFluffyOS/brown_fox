import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:fluffy_pdf/src/engine/engine_client.dart';
import 'package:fluffy_pdf/src/engine/engine_host.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/image/image_data.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';

const _width = 1400;
const _height = 1000;

/// A page with a photo of 1.4 million pixels.
Uint8List _page() => onePage(
  'q 140 0 0 100 0 0 cm /I Do Q',
  resources: '/XObject << /I 5 0 R >>',
  more: [
    stream(
      latin1.decode(File('test/fixtures/jpeg/large.jpg').readAsBytesSync()),
      '/Type /XObject /Subtype /Image /Width $_width /Height $_height '
      '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode',
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a large photo comes in the size of the view, and any part of it '
      'larger', () async {
    final client = EngineClient.instance;
    final document = await client.open((
      path: null,
      bytes: _page(),
      password: '',
      firstPage: 0,
      viewWidth: 400,
      paper: 0xFFFFFFFF,
      part: 0,
    ));
    addTearDown(() => client.close(document.handle));
    final first = document.first;
    if (first is! PageContent) throw StateError('$first');
    final photo = first.ready[0]?.photo;
    if (photo == null) throw StateError('the photo was not decoded in parts');
    expect(photo.eighths, 2);
    expect(photo.ticket.width, photoSize(_width, 2));
    final small = await client.pixels(photo.ticket, Uint8List.fromList);
    expect(small.length, photoSize(_width, 2) * photoSize(_height, 2) * 4);

    Future<Uint8List> part(int left, int top, int width, int height) async {
      final ticket = await client.photo(
        PhotoCall(
          document.handle,
          0,
          0,
          8,
          left: left,
          top: top,
          width: width,
          height: height,
        ),
      );
      if (ticket == null) throw StateError('no part');
      return client.pixels(ticket, Uint8List.fromList);
    }

    final whole = await part(0, 0, _width, _height);
    final some = await part(333, 217, 400, 500);
    for (var y = 0; y < 500; y++) {
      final from = ((y + 217) * _width + 333) * 4;
      expect(
        Uint8List.sublistView(some, y * 1600, (y + 1) * 1600),
        Uint8List.sublistView(whole, from, from + 1600),
        reason: 'row $y',
      );
    }
  });

  test('draws a photo page into an image', () async {
    final document = await PdfDocument.open(PdfSourceRef.bytes(_page()));
    addTearDown(document.close);
    final image = await document.render(0, width: 2000);
    addTearDown(image.dispose);
    final data = await image.toByteData();
    if (data == null) throw StateError('no pixels');
    int red(int x, int y) => data.getUint8((y * image.width + x) * 4);
    // The first box is black, and right of the photo is paper.
    expect(red(90, 100), lessThan(12));
    expect(red(1700, 500), 255);
  });
}
