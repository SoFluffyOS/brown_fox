import 'dart:ui' as ui;

import 'package:fluffy_svg/engine.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A picture longer than the widget's threshold: rows of paths (arcs,
/// curves, relative commands) filled with a gradient boxed by each path,
/// stroked, styled by a sheet, copied by `<use>`, with text.
String largePicture({String fill = '#ff0000'}) {
  final rows = StringBuffer();
  for (var row = 0; row < 40; row++) {
    for (var column = 0; column < 12; column++) {
      final x = column * 10;
      final y = row * 3;
      rows.write(
        '<path class="cell" d="M$x $y.5 l4 0.25 a3 2 15 0 1 2.5 1.5 '
        'c1 1 -2 2 -3.5 0.75 q-1 -1 -3 -0.5 z" />',
      );
    }
  }
  return '<svg xmlns="http://www.w3.org/2000/svg" '
      'xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 120 120" '
      'width="120" height="120">'
      '<style>.cell { stroke: #000080; stroke-width: 0.3 }</style>'
      '<defs><linearGradient id="g"><stop offset="0" stop-color="$fill"/>'
      '<stop offset="1" stop-color="#00c000"/></linearGradient></defs>'
      '<g id="rows" fill="url(#g)">$rows</g>'
      '<use xlink:href="#rows" transform="translate(60 60) scale(0.5)"/>'
      '<text x="4" y="116" font-size="8" fill="#202020">Background</text>'
      '</svg>';
}

Future<List<int>> pixelsOf(SvgImage image, {int size = 120}) async {
  final recorder = ui.PictureRecorder();
  image.paint(
    ui.Canvas(recorder),
    ui.Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
  );
  final picture = recorder.endRecording();
  final bitmap = await picture.toImage(size, size);
  picture.dispose();
  final data = await bitmap.toByteData();
  bitmap.dispose();
  return data?.buffer.asUint8List().toList() ?? const [];
}

Widget host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: RepaintBoundary(key: const ValueKey('shot'), child: child),
  ),
);

Future<int> pixelAt(WidgetTester tester, int x, int y) async {
  await tester.runAsync(() => SvgRasterCache.shared.settled);
  await tester.pump();
  final render = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('shot')),
  );
  final image = await tester.runAsync(() => render.toImage());
  if (image == null) return 0;
  final data = await tester.runAsync(() => image.toByteData());
  image.dispose();
  if (data == null) return 0;
  final rgba = data.getUint32((y * image.width + x) * 4);
  return ((rgba & 0xFF) << 24) | (rgba >>> 8);
}

/// Lets the background parse the widget started run, outside the test's
/// fake clock, until [ready] holds, and the widget take what it made.
Future<void> settle(WidgetTester tester, bool Function() ready) async {
  for (var turn = 0; turn < 200 && !ready(); turn++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  await tester.pump();
}

/// The picture the widget draws, once it has one.
RenderSvgPicture? pictureOf(WidgetTester tester) {
  final leaves = find.descendant(
    of: find.byType(FluffySvg),
    matching: find.byWidgetPredicate(
      (widget) => widget is LeafRenderObjectWidget,
    ),
  );
  for (final render in tester.renderObjectList(leaves)) {
    if (render is RenderSvgPicture) return render;
  }
  return null;
}

bool shows(WidgetTester tester) => pictureOf(tester) != null;

void main() {
  final large = largePicture();
  setUp(FluffySvg.clearCaches);

  group('SvgImage.parseInBackground', () {
    test('draws the pixels parse draws', () async {
      final inPlace = SvgImage.parse(large);
      final background = await SvgImage.parseInBackground(large);
      expect(inPlace, isNotNull);
      expect(background, isNotNull);
      if (inPlace == null || background == null) return;
      expect(background.width, inPlace.width);
      expect(background.height, inPlace.height);
      final expected = await pixelsOf(inPlace);
      final drawn = await pixelsOf(background);
      expect(drawn.length, expected.length);
      var differing = 0;
      for (var index = 0; index < drawn.length; index++) {
        if (drawn[index] != expected[index]) differing++;
      }
      expect(differing, 0);
    });

    test('is recorded once ready, as a picture parsed in place is', () async {
      final image = await SvgImage.parseInBackground(large);
      await Future<void>.delayed(Duration.zero);
      expect(image?.isRecorded, isTrue);
    });

    test('text without an svg element gives null', () async {
      expect(await SvgImage.parseInBackground('<html></html>'), isNull);
    });

    test('a root color is applied as parse applies it', () async {
      const source =
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 4 4">'
          '<rect width="4" height="4" fill="currentColor"/></svg>';
      final image = await SvgImage.parseInBackground(
        source,
        currentColor: const Color(0xFF0000FF),
      );
      expect(image, isNotNull);
      if (image == null) return;
      final pixels = await pixelsOf(image, size: 4);
      expect(pixels.sublist(0, 4), [0, 0, 255, 255]);
    });
  });

  group('SvgCache.parseInBackground', () {
    test('a parse asked for twice before it is ready runs once', () async {
      final cache = SvgCache();
      final first = cache.parseInBackground(large);
      final second = cache.parseInBackground(large);
      final images = await Future.wait([first, second]);
      expect(identical(images[0], images[1]), isTrue);
      expect(cache.misses, 1);
      expect(cache.holds(large), isTrue);
      expect(identical(cache.parse(large), images[0]), isTrue);
    });
  });

  group('FluffySvg in the background', () {
    testWidgets('a large picture shows once parsed on another isolate', (
      tester,
    ) async {
      await tester.pumpWidget(host(FluffySvg.string(large)));
      // Not parsed in place: the first frame holds the placeholder.
      expect(shows(tester), isFalse);
      expect(SvgCache.shared.holds(large), isFalse);
      await settle(tester, () => shows(tester));
      expect(tester.getSize(find.byType(FluffySvg)), const Size(120, 120));
      // The first cell's red, as the picture parsed in place draws it.
      expect(await pixelAt(tester, 1, 1) >>> 24, 0xFF);
      final inPlace = SvgImage.parse(large);
      final shown = SvgCache.shared.parse(large);
      expect(inPlace, isNotNull);
      expect(shown, isNotNull);
      if (inPlace == null || shown == null) return;
      expect(
        await tester.runAsync(() => pixelsOf(shown)),
        await tester.runAsync(() => pixelsOf(inPlace)),
      );
    });

    testWidgets('below the threshold a picture shows in the first frame', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          DefaultSvgSettings(
            settings: SvgSettings(backgroundParseThreshold: large.length + 1),
            child: FluffySvg.string(large),
          ),
        ),
      );
      expect(tester.getSize(find.byType(FluffySvg)), const Size(120, 120));
      expect(SvgCache.shared.holds(large), isTrue);
    });

    testWidgets('a null threshold parses every picture in place', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          DefaultSvgSettings(
            settings: const SvgSettings(backgroundParseThreshold: null),
            child: FluffySvg.string(large),
          ),
        ),
      );
      expect(tester.getSize(find.byType(FluffySvg)), const Size(120, 120));
    });

    testWidgets('a picture kept already shows in the first frame', (
      tester,
    ) async {
      SvgCache.shared.parse(large);
      await tester.pumpWidget(host(FluffySvg.string(large)));
      expect(tester.getSize(find.byType(FluffySvg)), const Size(120, 120));
    });

    testWidgets('a widget gone before its picture is ready takes nothing', (
      tester,
    ) async {
      await tester.pumpWidget(host(FluffySvg.string(large)));
      await tester.pumpWidget(host(const SizedBox(width: 10, height: 10)));
      await settle(tester, () => SvgCache.shared.holds(large));
      expect(tester.takeException(), isNull);
      expect(find.byType(FluffySvg), findsNothing);
      // The parse is kept for the next picture of the same text.
      expect(SvgCache.shared.holds(large), isTrue);
    });

    testWidgets('a picture replaced while parsing shows the new one', (
      tester,
    ) async {
      final green = largePicture(fill: '#00ff00');
      await tester.pumpWidget(host(FluffySvg.string(large)));
      await tester.pumpWidget(host(FluffySvg.string(green)));
      await settle(tester, () => SvgCache.shared.holds(green) && shows(tester));
      expect(
        identical(pictureOf(tester)?.image, SvgCache.shared.parse(green)),
        isTrue,
      );
    });

    testWidgets('a large text without an svg shows the error builder', (
      tester,
    ) async {
      final notSvg = '<html>${'x' * (large.length)}</html>';
      await tester.pumpWidget(
        host(
          FluffySvg.string(
            notSvg,
            width: 10,
            height: 10,
            errorBuilder: (context, error, stackTrace) =>
                const Text('broken', textDirection: TextDirection.ltr),
          ),
        ),
      );
      expect(find.text('broken'), findsNothing);
      await settle(tester, () => find.text('broken').evaluate().isNotEmpty);
      expect(find.text('broken'), findsOneWidget);
    });
  });
}
