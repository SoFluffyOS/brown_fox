import 'dart:convert';
import 'dart:io';

import 'package:fluffy_svg/engine.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const String redSquare =
    '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" '
    'viewBox="0 0 24 24"><rect width="24" height="24" fill="#ff0000"/></svg>';

const String wide =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 40 10">'
    '<rect width="40" height="10" fill="currentColor"/></svg>';

Widget host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(child: child),
);

Future<int> pixelAt(WidgetTester tester, int x, int y) async {
  // Bitmaps rasterized ahead replace the ones drawn first, and the
  // pictures paint again with them.
  await tester.runAsync(() => SvgRasterCache.shared.settled);
  await tester.pump();
  final render = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('shot')),
  );
  final image = await tester.runAsync(() => render.toImage());
  if (image == null) return 0;
  final data = await tester.runAsync(() => image.toByteData());
  if (data == null) return 0;
  final at = (y * image.width + x) * 4;
  final rgba = data.getUint32(at);
  image.dispose();
  return ((rgba & 0xFF) << 24) | (rgba >>> 8);
}

final class _Bundle extends CachingAssetBundle {
  int loads = 0;

  @override
  Future<ByteData> load(String key) async {
    loads++;
    if (key != 'icons/red.svg') throw FlutterError('no asset $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(redSquare)));
  }
}

void main() {
  setUp(() {
    FluffySvg.clearCaches();
    SvgRasterCache.shared
      ..hits = 0
      ..misses = 0;
  });

  group('FluffySvg size', () {
    testWidgets('takes the width and height of the svg', (tester) async {
      await tester.pumpWidget(host(FluffySvg.string(redSquare)));
      expect(tester.getSize(find.byType(FluffySvg)), const Size(24, 24));
    });

    testWidgets('a viewBox alone gives the aspect ratio at its size', (
      tester,
    ) async {
      await tester.pumpWidget(host(FluffySvg.string(wide)));
      expect(
        tester.getSize(find.byType(FluffySvg)),
        const Size(40, 10),
      );
      await tester.pumpWidget(host(FluffySvg.string(wide, width: 80)));
      expect(
        tester.getSize(find.byType(FluffySvg)),
        const Size(80, 20),
      );
      await tester.pumpWidget(host(FluffySvg.string(wide, height: 5)));
      expect(
        tester.getSize(find.byType(FluffySvg)),
        const Size(20, 5),
      );
    });
  });

  group('FluffySvg drawing', () {
    testWidgets('draws the picture fitted into its box', (tester) async {
      await tester.pumpWidget(
        host(
          RepaintBoundary(
            key: const ValueKey('shot'),
            child: FluffySvg.string(wide, width: 40, height: 40),
          ),
        ),
      );
      // Contained: the 40 by 10 picture stands in the middle of the box.
      expect(await pixelAt(tester, 20, 20), 0xFF000000);
      expect(await pixelAt(tester, 20, 5), 0x00000000);
    });

    testWidgets('a color filter tints the picture', (tester) async {
      await tester.pumpWidget(
        host(
          RepaintBoundary(
            key: const ValueKey('shot'),
            child: FluffySvg.string(
              redSquare,
              colorFilter: const ColorFilter.mode(
                Color(0xFF0000FF),
                BlendMode.srcIn,
              ),
            ),
          ),
        ),
      );
      expect(await pixelAt(tester, 12, 12), 0xFF0000FF);
    });

    testWidgets('currentColor reads the color given', (tester) async {
      await tester.pumpWidget(
        host(
          RepaintBoundary(
            key: const ValueKey('shot'),
            child: FluffySvg.string(
              wide,
              currentColor: const Color(0xFF00FF00),
            ),
          ),
        ),
      );
      expect(await pixelAt(tester, 20, 5), 0xFF00FF00);
    });
  });

  group('FluffySvg loading', () {
    testWidgets('an asset shows the placeholder until it is loaded', (
      tester,
    ) async {
      final bundle = _Bundle();
      await tester.pumpWidget(
        host(
          FluffySvg.asset(
            'icons/red.svg',
            bundle: bundle,
            width: 24,
            height: 24,
            placeholderBuilder: (context) => const Text('wait'),
          ),
        ),
      );
      expect(find.text('wait'), findsOneWidget);
      await tester.pump();
      await tester.pump();
      expect(find.text('wait'), findsNothing);
      expect(find.byType(FluffySvg), findsOneWidget);
      // Shown again, it is drawn at once from what was loaded.
      await tester.pumpWidget(host(const SizedBox()));
      await tester.pumpWidget(
        host(FluffySvg.asset('icons/red.svg', bundle: bundle)),
      );
      expect(find.byType(FluffySvg), findsOneWidget);
      expect(bundle.loads, 1);
    });

    testWidgets('a failed load shows the error builder', (tester) async {
      await tester.pumpWidget(
        host(
          FluffySvg.asset(
            'icons/missing.svg',
            bundle: _Bundle(),
            errorBuilder: (context, error, stack) => const Text('broken'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('broken'), findsOneWidget);
    });

    testWidgets('text without an svg is an error', (tester) async {
      await tester.pumpWidget(
        host(
          FluffySvg.string(
            '<p>no</p>',
            errorBuilder: (context, error, stack) => const Text('broken'),
          ),
        ),
      );
      expect(find.text('broken'), findsOneWidget);
    });

    testWidgets('a data: URL is shown without waiting', (tester) async {
      final url =
          'data:image/svg+xml;base64,${base64.encode(utf8.encode(redSquare))}';
      await tester.pumpWidget(host(FluffySvg.network(url)));
      expect(
        tester.getSize(find.byType(FluffySvg)),
        const Size(24, 24),
      );
      await tester.pumpWidget(
        host(
          FluffySvg.network('data:image/svg+xml,${Uri.encodeComponent(wide)}'),
        ),
      );
      expect(
        tester.getSize(find.byType(FluffySvg)),
        const Size(40, 10),
      );
    });

    testWidgets('the semantics label is announced as an image', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(FluffySvg.string(redSquare, semanticsLabel: 'stop')),
      );
      expect(find.bySemanticsLabel('stop'), findsOneWidget);
      handle.dispose();
    });
  });

  group('SvgPictureCache', () {
    test('records a picture once per image and size', () {
      final cache = SvgPictureCache();
      final image = SvgImage.parse(redSquare);
      if (image == null) fail('no picture');
      final first = cache.pictureOf(image, 16, 16);
      expect(identical(cache.pictureOf(image, 16, 16), first), isTrue);
      cache.pictureOf(image, 32, 32);
      expect([cache.hits, cache.misses], [1, 2]);
      cache.clear();
    });

    test('keeps at most its count', () {
      final cache = SvgPictureCache(maxEntries: 2);
      final image = SvgImage.parse(redSquare);
      if (image == null) fail('no picture');
      for (final size in [1.0, 2.0, 3.0]) {
        cache.pictureOf(image, size, size);
      }
      expect(cache.length, 2);
      cache.clear();
    });
  });

  group('SvgRasterCache', () {
    testWidgets('an icon is rasterized once, at the device pixels it covers', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      final cache = SvgRasterCache.shared;
      await tester.pumpWidget(
        host(
          Column(
            children: [
              for (var index = 0; index < 5; index++)
                FluffySvg.string(redSquare, width: 16, height: 16),
            ],
          ),
        ),
      );
      expect(cache.misses, 1);
      expect(cache.bytes, 32 * 32 * 4);
      await tester.pump();
      expect(cache.misses, 1);
    });

    testWidgets('a currentColor icon is tinted, not rasterized again', (
      tester,
    ) async {
      final cache = SvgRasterCache.shared;
      for (final color in [const Color(0xFF00FF00), const Color(0xFF0000FF)]) {
        await tester.pumpWidget(
          host(
            RepaintBoundary(
              key: const ValueKey('shot'),
              child: FluffySvg.string(wide, currentColor: color),
            ),
          ),
        );
        expect(await pixelAt(tester, 20, 5), color.toARGB32());
      }
      expect(cache.misses, 1);
    });

    test(
      'the bitmap drawn at once is replaced by one rasterized ahead',
      () async {
        final cache = SvgRasterCache();
        final image = SvgImage.parse(redSquare);
        if (image == null) fail('no picture');
        final first = cache.rasterOf(image, 32, 32);
        expect(cache.isSettled(image, 32, 32), isFalse);
        var told = 0;
        cache.onSettled(image, 32, 32, () => told++);
        await cache.settled;
        expect(cache.isSettled(image, 32, 32), isTrue);
        expect(told, 1);
        final settled = cache.rasterOf(image, 32, 32);
        expect(identical(settled, first), isFalse);
        expect(cache.misses, 1);
        expect(cache.bytes, 32 * 32 * 4);
        cache.clear();
      },
    );

    test('a small bitmap is smoothed as it is rasterized ahead', () async {
      // An edge a quarter of the way into a pixel, and one on a pixel.
      final image = SvgImage.parse(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 8 8">'
        '<path d="M2 2H6.25V6H2Z" fill="#f00"/></svg>',
      );
      if (image == null) fail('no picture');
      for (final smooth in [true, false]) {
        final cache = SvgRasterCache(smooth: smooth)..rasterOf(image, 8, 8);
        await cache.settled;
        final data = await cache.rasterOf(image, 8, 8)?.toByteData();
        if (data == null) fail('no pixels');
        int alphaAt(int x, int y) => data.getUint8((y * 8 + x) * 4 + 3);

        expect([alphaAt(1, 4), alphaAt(2, 4), alphaAt(5, 4)], [0, 255, 255]);
        expect(alphaAt(6, 4), closeTo(64, 4));
        expect(alphaAt(7, 4), 0);
        cache.clear();
      }
    });

    testWidgets('a picture paints again with the bitmap rasterized ahead', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        host(
          FluffySvg.string(
            redSquare,
            width: 16,
            height: 16,
            excludeFromSemantics: true,
          ),
        ),
      );
      final render = tester.renderObject(find.byType(FluffySvg));
      await tester.runAsync(() => SvgRasterCache.shared.settled);
      expect(render.debugNeedsPaint, isTrue);
      await tester.pump();
      expect(render.debugNeedsPaint, isFalse);
      expect(SvgRasterCache.shared.misses, 1);
    });

    testWidgets('a bitmap in a layer placed between device pixels keeps '
        'its edges sharp, as a glyph does', (tester) async {
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        host(
          RepaintBoundary(
            key: const ValueKey('shot'),
            child: SizedBox(
              width: 20,
              height: 20,
              child: Padding(
                padding: const EdgeInsets.only(left: 2.2, top: 2.2),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: RepaintBoundary(
                    child: FluffySvg.string(redSquare, width: 8, height: 8),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() => SvgRasterCache.shared.settled);
      await tester.pump();
      final render = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('shot')),
      );
      final image = await tester.runAsync(() => render.toImage(pixelRatio: 2));
      if (image == null) fail('no image');
      final data = await tester.runAsync(image.toByteData);
      if (data == null) fail('no pixels');
      final alphas = {
        for (var at = 3; at < data.lengthInBytes; at += 4) data.getUint8(at),
      };
      image.dispose();
      expect(alphas, {0, 255});
    });

    testWidgets('a large picture is drawn as vectors', (tester) async {
      await tester.pumpWidget(
        host(FluffySvg.string(redSquare, width: 600, height: 600)),
      );
      expect(SvgRasterCache.shared.length, 0);
    });

    testWidgets('rasterize off draws vectors', (tester) async {
      await tester.pumpWidget(
        host(FluffySvg.string(redSquare, rasterize: false)),
      );
      expect(SvgRasterCache.shared.length, 0);
    });

    testWidgets('a small picture a filter blurs is drawn from a bitmap even '
        'with rasterize off: its blur is worked out once, not for every '
        'frame', (tester) async {
      const shadowed =
          '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20">'
          '<filter id="f"><feGaussianBlur stdDeviation="1"/></filter>'
          '<rect x="4" y="4" width="30" height="10" fill="red" '
          'filter="url(#f)"/></svg>';
      await tester.pumpWidget(
        host(
          RepaintBoundary(
            key: const ValueKey('shot'),
            child: FluffySvg.string(shadowed, rasterize: false),
          ),
        ),
      );
      expect(SvgRasterCache.shared.length, 1);
      expect(await pixelAt(tester, 20, 10) >>> 24, 0xFF);
    });
  });

  group('FluffySvg embedded pictures', () {
    final png = base64.encode(
      File('test/data/images/half.png').readAsBytesSync(),
    );
    String showing(String href) =>
        '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40">'
        '<image width="40" height="40" preserveAspectRatio="none" '
        'image-rendering="pixelated" href="$href"/></svg>';

    for (final rasterize in [true, false]) {
      testWidgets('a bitmap is drawn once decoded (rasterize $rasterize)', (
        tester,
      ) async {
        await tester.pumpWidget(
          host(
            RepaintBoundary(
              key: const ValueKey('shot'),
              child: FluffySvg.string(
                showing('data:image/png;base64,$png'),
                rasterize: rasterize,
              ),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump();
        expect(await pixelAt(tester, 5, 20), 0xFFFF0000);
        expect(await pixelAt(tester, 35, 20), 0xFF0000FF);
      });
    }

    testWidgets('a file is loaded beside the document only when asked', (
      tester,
    ) async {
      final folder = Directory.systemTemp.createTempSync('fluffy_svg_');
      addTearDown(() => folder.deleteSync(recursive: true));
      File(
        '${folder.path}/half.png',
      ).writeAsBytesSync(File('test/data/images/half.png').readAsBytesSync());
      final svg = File('${folder.path}/pic.svg')
        ..writeAsStringSync(showing('half.png'));
      Future<int> shown({required bool external}) async {
        FluffySvg.clearCaches();
        // Files are read outside the test's fake clock.
        await tester.runAsync(() async {
          await tester.pumpWidget(
            host(
              RepaintBoundary(
                key: const ValueKey('shot'),
                child: FluffySvg.file(
                  svg.path,
                  key: ValueKey(external),
                  width: 40,
                  height: 40,
                  externalImages: external,
                ),
              ),
            ),
          );
          for (var turn = 0; turn < 5; turn++) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
            await tester.pump();
          }
        });
        return pixelAt(tester, 35, 20);
      }

      expect(await shown(external: false), 0x00000000);
      expect(await shown(external: true), 0xFF0000FF);
    });

    testWidgets('a picture with text is drawn again when fonts arrive', (
      tester,
    ) async {
      const text =
          '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20">'
          '<text y="15">Hi</text></svg>';
      await tester.pumpWidget(host(FluffySvg.string(text)));
      final cache = SvgRasterCache.shared;
      expect(cache.misses, 1);
      await tester.pump();
      expect(cache.misses, 1);
      final image = SvgCache.shared.parse(text);
      expect(image?.isRecorded, isTrue);
      await tester.binding.handleSystemMessage({'type': 'fontsChange'});
      expect(image?.isRecorded, isFalse);
      await tester.pump();
      expect(cache.misses, 2);
      expect(image?.isRecorded, isTrue);
    });
  });
}
