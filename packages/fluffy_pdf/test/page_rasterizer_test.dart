import 'dart:typed_data';

import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/engine/pdf_engine_core.dart';
import 'package:fluffy_pdf/src/raster/page_rasterizer.dart';
import 'package:fluffy_pdf/src/syntax/source.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';

PageContent _page(String content) {
  final document = EngineDocument(
    MemorySource(onePage(content)),
    StandardFonts(),
    const [],
  );
  final page = document.page(0, 1);
  if (page is PageContent) return page;
  throw StateError('$page');
}

Uint8List _draw(PageContent page, {int top = 0, int height = 100}) =>
    PageRasterizer().draw(
      page.ops,
      page.sprites,
      1,
      0,
      top,
      200,
      height,
      0xFFFFFFFF,
    );

List<int> _at(Uint8List pixels, int x, int y) =>
    pixels.sublist((y * 200 + x) * 4, (y * 200 + x) * 4 + 3);

void main() {
  test('fills whole pixels exactly and edges by how much they cover', () {
    final pixels = _draw(_page('1 0 0 rg 10 10 20.5 20 re f'));
    // PDF counts from the bottom, pixels from the top.
    expect(_at(pixels, 10, 89), [255, 0, 0]);
    expect(_at(pixels, 29, 70), [255, 0, 0]);
    expect(_at(pixels, 9, 80), [255, 255, 255]);
    expect(_at(pixels, 15, 69), [255, 255, 255]);
    expect(_at(pixels, 30, 80)[1], closeTo(128, 1));
    expect(_at(pixels, 31, 80), [255, 255, 255]);
  });

  test('leaves the hole of an even-odd fill open', () {
    const shape = '10 10 40 40 re 20 20 20 20 re';
    expect(_at(_draw(_page('0 g $shape f*')), 30, 70), [255, 255, 255]);
    expect(_at(_draw(_page('0 g $shape f')), 30, 70), [0, 0, 0]);
  });

  test('strokes with butt, square and round caps', () {
    const line = '10 w 50 50 m 100 50 l S';
    for (final (cap, isPast) in [(0, false), (1, true), (2, true)]) {
      final pixels = _draw(_page('$cap J $line'));
      expect(_at(pixels, 75, 46), [0, 0, 0]);
      expect(_at(pixels, 75, 43), [255, 255, 255]);
      expect(_at(pixels, 102, 50), switch (isPast) {
        true => [0, 0, 0],
        false => [255, 255, 255],
      });
    }
  });

  test('strokes the corner of a rectangle to its tip', () {
    final pixels = _draw(_page('10 w 50 30 60 40 re S'));
    expect(_at(pixels, 45, 74), [0, 0, 0]);
    expect(_at(pixels, 44, 74), [255, 255, 255]);
    expect(_at(pixels, 80, 50), [255, 255, 255]);
  });

  test('keeps to clips, and drops them when the state is restored', () {
    final pixels = _draw(
      _page(
        'q 0 0 50 100 re W n 0 g 0 0 200 50 re f Q '
        '1 0 0 rg 0 60 200 10 re f',
      ),
    );
    expect(_at(pixels, 49, 80), [0, 0, 0]);
    expect(_at(pixels, 50, 80), [255, 255, 255]);
    expect(_at(pixels, 150, 35), [255, 0, 0]);
  });

  test('clips to shapes that are no rectangle', () {
    final pixels = _draw(
      _page('0 0 m 100 0 l 0 100 l h W n 0 g 0 0 200 100 re f'),
    );
    expect(_at(pixels, 10, 90), [0, 0, 0]);
    expect(_at(pixels, 90, 10), [255, 255, 255]);
  });

  test('draws the same in strips as in one piece', () {
    final page = _page(
      '3 w 5 5 m 60 120 120 -40 190 95 c S '
      '0 0 1 rg 20 20 m 150 30 l 90 90 l h f 0.5 w 0 0 m 200 100 l S',
    );
    final whole = _draw(page);
    final strips = BytesBuilder();
    for (var top = 0; top < 100; top += 25) {
      strips.add(_draw(page, top: top, height: 25));
    }
    final parts = strips.takeBytes();
    var largest = 0;
    for (var i = 0; i < whole.length; i++) {
      final difference = (whole[i] - parts[i]).abs();
      if (difference > largest) largest = difference;
    }
    // Sums of the same areas in another order may round differently.
    expect(largest, lessThanOrEqualTo(1));
  });

  test('declines what it cannot draw', () {
    expect(canRasterize(_page('0 g 0 0 9 9 re f').ops.ops), isTrue);
    final shaded = onePage(
      '/S sh',
      resources:
          '/Shading << /S << /ShadingType 2 /ColorSpace /DeviceGray '
          '/Coords [0 0 200 0] /Function << /FunctionType 2 /Domain [0 1] '
          '/C0 [0] /C1 [1] /N 1 >> >> >>',
    );
    final page = EngineDocument(
      MemorySource(shaded),
      StandardFonts(),
      const [],
    ).page(0, 1);
    expect(page, isA<PageContent>());
    if (page is PageContent) expect(canRasterize(page.ops.ops), isFalse);
  });
}
