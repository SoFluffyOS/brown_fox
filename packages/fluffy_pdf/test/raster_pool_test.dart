import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:fluffy_pdf/src/engine/engine_client.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/image/image_data.dart';
import 'package:fluffy_pdf/src/image/jpeg_index.dart';
import 'package:fluffy_pdf/src/raster/raster_pool.dart';
import 'package:fluffy_pdf/src/view/page_entry.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';

const _width = 1400;
const _height = 1000;

final String _photo = stream(
  latin1.decode(File('test/fixtures/jpeg/large.jpg').readAsBytesSync()),
  '/Type /XObject /Subtype /Image /Width $_width /Height $_height '
  '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode',
);

/// A document of [count] pages that all show the same [photos], of 1.4 million
/// pixels each.
Uint8List _photoPages(int count, {int photos = 1}) {
  final names = [for (var i = 0; i < photos; i++) '/I$i ${i + 4} 0 R'];
  final pages = [for (var i = 0; i < count; i++) '${i + 4 + photos} 0 R'];
  return buildPdf([
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Count $count /Kids [${pages.join(' ')}] >>',
    stream(
      [
        for (var i = 0; i < photos; i++) 'q 400 0 0 300 0 0 cm /I$i Do Q',
      ].join(' '),
    ),
    for (var i = 0; i < photos; i++) _photo,
    for (var i = 0; i < count; i++)
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 300] /Contents 3 0 R '
          '/Resources << /XObject << ${names.join(' ')} >> >> >>',
  ]);
}

Future<OpenedDocument> _open(Uint8List bytes) => EngineClient.instance.open((
  path: null,
  bytes: bytes,
  password: '',
  firstPage: 0,
  viewWidth: 0,
  paper: 0xFFFFFFFF,
  part: 0,
));

void main() {
  test('an image nobody waits for any more is not drawn', () async {
    final photo = JpegIndex.read(
      File('test/fixtures/jpeg/large.jpg').readAsBytesSync(),
    );
    if (photo == null) {
      fail('The photo cannot be decoded in parts.');
    }
    final port = ReceivePort();
    final pool = RasterPool(port.sendPort);
    final tickets = [
      for (var i = 0; i < 6; i++)
        pool.ticket(
          scale: 1,
          left: 0,
          top: 0,
          width: photoSize(_width, 8),
          height: photoSize(_height, 8),
        ),
    ];
    for (final ticket in tickets) {
      pool.decode(photo, ticket, 8, null);
    }
    pool.giveUp(tickets.last.id);

    // Each one still ends, drawn or not.
    final drawn = {for (final ticket in tickets) ticket.id: 0};
    var missing = _height * tickets.length;
    await for (final message in port) {
      if (message is! RasterPart) {
        continue;
      }
      missing -= message.rows;
      if (message.pixels != null) {
        drawn.update(message.ticket.id, (rows) => rows + message.rows);
      }
      if (missing == 0) {
        break;
      }
    }

    expect(drawn.values, [for (var i = 0; i < 5; i++) _height, 0]);
  });

  test('a page that went before its turn is not read', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final client = EngineClient.instance;
    final document = await _open(_photoPages(8));
    addTearDown(() => client.close(document.handle));

    final pages = await Future.wait([
      for (var i = 0; i < 8; i++)
        client.pageInView(
          document.handle,
          i,
          1,
          paper: 0xFFFFFFFF,
          isWanted: () => i == 0 || i == 7,
        ),
    ]);
    pages.nonNulls.forEach(client.discardPage);

    expect(
      [for (final page in pages) page != null],
      [
        true,
        for (var i = 1; i < 7; i++) false,
        true,
      ],
    );
  });

  test('a page that goes gives up the photos it waits for', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final client = EngineClient.instance;
    final document = await _open(_photoPages(1, photos: 40));
    addTearDown(() => client.close(document.handle));
    final page = PageEntry(
      document.handle,
      0,
      paper: 0xFFFFFFFF,
      visible: () => Rect.zero,
      onChange: () {},
      onSize: (_, _) {},
    );
    unawaited(page.load(3.5));
    for (var i = 0; i < 2000 && client.awaitedImages < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(client.awaitedImages, greaterThanOrEqualTo(20));

    page.dispose();
    // Answered after all that was asked for before.
    await client.start();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(client.awaitedImages, lessThan(10));
  });
}
