import 'dart:ui' as ui;

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:fluffy_pdf/src/view/pdf_surface.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_builder.dart';
import 'view_tester.dart';

/// An image of four pixels in the color [hex].
String _image(String hex, [String entries = '']) => stream(
  '${hex * 4}>',
  '/Type /XObject /Subtype /Image /Width 2 /Height 2 /ColorSpace /DeviceRGB '
      '/BitsPerComponent 8 /Filter /ASCIIHexDecode $entries',
);

/// Shows a dark page of 200 by 100 points at two pixels to the point, and
/// returns the colors at [points].
Future<List<int>> _colors(
  WidgetTester tester,
  String content,
  List<Offset> points, {
  String entries = '',
}) async {
  await showPdf(
    tester,
    (source, controller) => Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 400,
        height: 200,
        child: PdfView(source, controller: controller, isDark: true),
      ),
    ),
    source: PdfSourceRef.bytes(
      onePage(
        content,
        resources: '/XObject << /I 5 0 R /M 7 0 R >>',
        more: [
          _image('FF2020', entries),
          stream(
            '80>',
            '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
                '/ColorSpace /DeviceGray /BitsPerComponent 8 '
                '/Filter /ASCIIHexDecode',
          ),
          stream(
            '00>',
            '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
                '/ImageMask true /BitsPerComponent 1 /Filter /ASCIIHexDecode',
          ),
        ],
      ),
    ),
    isReady: (controller) => controller.isReady,
  );
  final colors = await tester.runAsync(() async {
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 10));
    }
    final layer = tester
        .renderObject<RenderPdfSurface>(find.byType(PdfSurface))
        .debugLayer;
    if (layer is! OffsetLayer) return const <int>[];
    final image = await layer.toImage(const Rect.fromLTWH(0, 0, 400, 200));
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return [
      for (final at in points)
        (data?.getUint32((at.dy.toInt() * 2 * 400 + at.dx.toInt() * 2) * 4) ??
                0) >>
            8,
    ];
  });
  return colors ?? const [];
}

/// The colors at [points] of the thumbnail of a page of 200 by 100 points.
Future<List<int>> _thumbnailColors(
  WidgetTester tester,
  PdfDocument document,
  List<Offset> points, {
  required bool? isDark,
}) async {
  final shown = find.byType(RawImage);
  ui.Image? picture() => switch (shown.evaluate().isEmpty) {
    true => null,
    false => tester.widget<RawImage>(shown).image,
  };
  final before = picture();
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: 200,
          height: 100,
          child: PdfThumbnail(document, 0, isDark: isDark),
        ),
      ),
    ),
  );
  await tester.runAsync(() async {
    for (var i = 0; i < 50 && identical(picture(), before); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump();
    }
  });

  final image = picture();
  if (image == null) {
    return const [];
  }
  final data = await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
  );
  final scale = image.width / 200;
  return [
    for (final at in points)
      (data?.getUint32(
                ((at.dy * scale).toInt() * image.width +
                        (at.dx * scale).toInt()) *
                    4,
              ) ??
              0) >>
          8,
  ];
}

void main() {
  const paper = 0x121212;

  testWidgets('a page is drawn up to its last row of pixels, dark or light', (
    tester,
  ) async {
    final document = await tester.runAsync(
      () => PdfDocument.open(PdfSourceRef.bytes(onePage(''))),
    );
    if (document == null) {
      fail('The document did not open.');
    }
    addTearDown(document.close);

    for (final (isDark, color) in [(false, 0xFFFFFFFF), (true, 0x121212FF)]) {
      final data = await tester.runAsync(() async {
        final image = await document.render(0, width: 151, isDark: isDark);
        final data = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return data;
      });
      expect(data?.getUint32(0), color);
      expect(data?.getUint32(data.lengthInBytes - 4), color);
    }
  });

  testWidgets('a thumbnail is dark as its page is, photos in their colors', (
    tester,
  ) async {
    final document = await tester.runAsync(
      () => PdfDocument.open(
        PdfSourceRef.bytes(
          onePage(
            'q 80 0 0 80 10 10 cm /I Do Q 0 g 120 20 20 20 re f',
            resources: '/XObject << /I 5 0 R >>',
            more: [_image('FF2020')],
          ),
        ),
      ),
    );
    if (document == null) {
      fail('The document did not open.');
    }
    addTearDown(document.close);
    const points = [Offset(30, 50), Offset(130, 70), Offset(180, 50)];
    Future<List<int>> colors({required bool? isDark}) =>
        _thumbnailColors(tester, document, points, isDark: isDark);

    final light = await colors(isDark: false);
    expect(light, [0xFF2020, 0x000000, 0xFFFFFF]);

    // The same thumbnail turns dark in place.
    final dark = await colors(isDark: true);
    expect(dark.first, 0xFF2020);
    expect(dark[1], greaterThan(0xE00000));
    expect(dark.last, paper);

    // Left to the system, as the pages are.
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    expect((await colors(isDark: null)).last, 0xFFFFFF);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    expect((await colors(isDark: null)).last, paper);
  });

  testWidgets('photos keep their colors, and what is on them', (tester) async {
    final colors = await _colors(
      tester,
      'q 80 0 0 80 10 10 cm /I Do Q 0 0 1 rg 20 20 20 20 re f '
      '0 g 120 20 20 20 re f',
      const [Offset(70, 30), Offset(30, 70), Offset(130, 70), Offset(180, 50)],
    );
    expect(colors[0], 0xFF2020);
    expect(colors[1], 0x0000FF);
    // The rest of the page is dark, and black on it is light.
    expect(colors[2], greaterThan(0xE00000));
    expect(colors[3], paper);
  });

  testWidgets('photos are only shown where they are not cut off', (
    tester,
  ) async {
    final colors = await _colors(
      tester,
      'q 50 10 m 90 90 l 10 90 l h W n 80 0 0 80 10 10 cm /I Do Q',
      const [Offset(50, 30), Offset(15, 80)],
    );
    expect(colors, [0xFF2020, paper]);
  });

  testWidgets('scans, drawings and see-through images turn dark', (
    tester,
  ) async {
    final scan = await _colors(
      tester,
      'q 200 0 0 100 0 0 cm /I Do Q',
      const [Offset(100, 50)],
    );
    expect(scan.single, isNot(0xFF2020));
    final masked = await _colors(
      tester,
      'q 80 0 0 80 10 10 cm /I Do Q',
      const [Offset(50, 50), Offset(180, 50)],
      entries: '/SMask 6 0 R',
    );
    expect(masked.first >> 16, lessThan(0xF0));
    expect(masked.last, paper);
    final drawing = await _colors(
      tester,
      'q 80 0 0 80 10 10 cm /M Do Q',
      const [Offset(50, 50)],
    );
    expect(drawing.single, greaterThan(0xE00000));
  });
}
