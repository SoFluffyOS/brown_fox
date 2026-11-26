import 'dart:convert';
import 'dart:ui' as ui;

// Only the public library: what an app sees.
import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

String square(int size, {String fill = 'currentColor'}) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="$size" height="$size">'
    '<rect width="$size" height="$size" fill="$fill"/></svg>';

/// Serves `icons/a.svg` as [text], and counts its loads.
final class _Bundle extends CachingAssetBundle {
  _Bundle([this.text = '']);

  String text;
  int loads = 0;

  @override
  Future<ByteData> load(String key) async {
    loads++;
    if (key != 'icons/a.svg') throw FlutterError('no asset $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(text)));
  }
}

Widget host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: RepaintBoundary(key: const ValueKey('shot'), child: child),
  ),
);

/// The ARGB color of the pixel at ([x], [y]) of the picture shown.
Future<int> pixelAt(WidgetTester tester, int x, int y) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('shot')),
  );
  final image = await tester.runAsync(() => boundary.toImage());
  if (image == null) return 0;
  final data = await tester.runAsync(image.toByteData);
  image.dispose();
  if (data == null) return 0;
  final rgba = data.getUint32((y * image.width + x) * 4);
  return ((rgba & 0xFF) << 24) | (rgba >>> 8);
}

/// Pumps until the asset loads have answered.
Future<void> settle(WidgetTester tester) async {
  for (var turn = 0; turn < 3; turn++) {
    await tester.pump();
  }
}

/// A client of the app's own, as the README's loader uses one.
final class _Client {
  Future<Uint8List> get(String url) async =>
      Uint8List.fromList(utf8.encode(square(12)));
}

final myClient = _Client();

/// The README's loader of its own.
final class MyLoader extends SvgLoader {
  const MyLoader(this.url);

  final String url;

  @override
  Object get cacheKey => ('my', url);

  @override
  Future<String> load(AssetBundle bundle) async =>
      decodeSvgBytes(await myClient.get(url)); // UTF-8, UTF-16 or gzip

  @override
  String toString() => 'MyLoader($url)';
}

void main() {
  setUp(FluffySvg.clearCaches);

  group('DefaultSvgSettings', () {
    testWidgets('gives currentColor to the pictures below it', (tester) async {
      await tester.pumpWidget(
        host(
          DefaultSvgSettings(
            settings: const SvgSettings(currentColor: Color(0xFF00FF00)),
            child: FluffySvg.string(square(8), rasterize: false),
          ),
        ),
      );
      expect(await pixelAt(tester, 4, 4), 0xFF00FF00);
    });

    testWidgets('a widget\'s own currentColor wins', (tester) async {
      await tester.pumpWidget(
        host(
          DefaultSvgSettings(
            settings: const SvgSettings(currentColor: Color(0xFF00FF00)),
            child: FluffySvg.string(
              square(8),
              currentColor: const Color(0xFF0000FF),
              rasterize: false,
            ),
          ),
        ),
      );
      expect(await pixelAt(tester, 4, 4), 0xFF0000FF);
    });

    testWidgets('a picture is drawn again when the settings change, as for '
        'a dark theme', (tester) async {
      // Not painted in currentColor alone, so the color is parsed in.
      const mixed =
          '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8">'
          '<rect width="8" height="4" fill="currentColor"/>'
          '<rect y="4" width="8" height="4" fill="#ff0000"/></svg>';
      Widget themed(Color color) => host(
        DefaultSvgSettings(
          settings: SvgSettings(currentColor: color),
          child: FluffySvg.string(mixed, rasterize: false),
        ),
      );
      await tester.pumpWidget(themed(const Color(0xFF000000)));
      expect(await pixelAt(tester, 4, 1), 0xFF000000);
      await tester.pumpWidget(themed(const Color(0xFFFFFFFF)));
      expect(await pixelAt(tester, 4, 1), 0xFFFFFFFF);
      expect(await pixelAt(tester, 4, 6), 0xFFFF0000);
    });

    test('settings alike are equal', () {
      expect(
        const SvgSettings(currentColor: Color(0xFF123456)),
        const SvgSettings(currentColor: Color(0xFF123456)),
      );
      expect(
        const SvgSettings(),
        isNot(const SvgSettings(backgroundParseThreshold: null)),
      );
    });
  });

  group('loading', () {
    testWidgets('the same asset shown many times is loaded once', (
      tester,
    ) async {
      final bundle = _Bundle(square(24));
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: bundle,
          child: host(
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var icon = 0; icon < 5; icon++)
                  FluffySvg.asset('icons/a.svg'),
              ],
            ),
          ),
        ),
      );
      await settle(tester);
      expect(bundle.loads, 1);
      expect(
        tester.getSize(find.byType(FluffySvg).first),
        const Size(24, 24),
      );
    });

    testWidgets('assets of different bundles are kept apart', (tester) async {
      final small = _Bundle(square(10));
      final large = _Bundle(square(20));
      await tester.pumpWidget(
        host(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DefaultAssetBundle(
                bundle: small,
                child: FluffySvg.asset('icons/a.svg', key: const Key('s')),
              ),
              DefaultAssetBundle(
                bundle: large,
                child: FluffySvg.asset('icons/a.svg', key: const Key('l')),
              ),
            ],
          ),
        ),
      );
      await settle(tester);
      expect(tester.getSize(find.byKey(const Key('s'))), const Size(10, 10));
      expect(tester.getSize(find.byKey(const Key('l'))), const Size(20, 20));
    });

    testWidgets('a hot reload reads a changed asset again', (tester) async {
      final bundle = _Bundle(square(24));
      await tester.pumpWidget(
        host(FluffySvg.asset('icons/a.svg', bundle: bundle)),
      );
      await settle(tester);
      expect(tester.getSize(find.byType(FluffySvg)), const Size(24, 24));
      bundle.text = square(48);
      // Reassembling waits for a frame, which only a pump draws here.
      final reassembled = tester.binding.reassembleApplication();
      await settle(tester);
      await reassembled;
      expect(tester.getSize(find.byType(FluffySvg)), const Size(48, 48));
    });

    testWidgets('a failure without an error builder is reported', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(FluffySvg.asset('icons/missing.svg', bundle: _Bundle())),
      );
      await settle(tester);
      expect(tester.takeException(), isA<FlutterError>());
      await tester.pumpWidget(host(FluffySvg.string('<p>no</p>')));
      expect(tester.takeException(), isA<FormatException>());
    });

    testWidgets('the semantics label is there while the picture loads', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(
          FluffySvg.asset(
            'icons/a.svg',
            bundle: _Bundle(square(24)),
            semanticsLabel: 'logo',
          ),
        ),
      );
      expect(find.bySemanticsLabel('logo'), findsOneWidget);
      await settle(tester);
      expect(find.bySemanticsLabel('logo'), findsOneWidget);
      handle.dispose();
    });
  });

  group('precacheSvg', () {
    testWidgets('a precached asset is drawn in the first frame', (
      tester,
    ) async {
      final bundle = _Bundle(square(24));
      await tester.pumpWidget(
        DefaultAssetBundle(bundle: bundle, child: host(const SizedBox())),
      );
      final context = tester.element(find.byType(SizedBox));
      await precacheSvg(const SvgAssetLoader('icons/a.svg'), context);
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: bundle,
          child: host(FluffySvg.asset('icons/a.svg')),
        ),
      );
      expect(tester.getSize(find.byType(FluffySvg)), const Size(24, 24));
      expect(bundle.loads, 1);
    });

    testWidgets('a failure goes to onError', (tester) async {
      await tester.pumpWidget(host(const SizedBox()));
      final context = tester.element(find.byType(SizedBox));
      Object? failure;
      await precacheSvg(
        SvgAssetLoader('icons/missing.svg', bundle: _Bundle()),
        context,
        onError: (error, stackTrace) => failure = error,
      );
      expect(failure, isA<FlutterError>());
    });
  });

  group('SvgImage', () {
    test('draws currentColor in the color given', () async {
      final image = SvgImage.parse(
        square(4),
        currentColor: const Color(0xFF0000FF),
      );
      if (image == null) fail('no picture');
      final recorder = ui.PictureRecorder();
      image.paint(ui.Canvas(recorder), const Rect.fromLTWH(0, 0, 4, 4));
      final picture = recorder.endRecording();
      final bitmap = await picture.toImage(4, 4);
      final data = await bitmap.toByteData();
      picture.dispose();
      bitmap.dispose();
      expect(data?.getUint32(0), 0x0000FFFF);
    });
  });

  group('README', () {
    testWidgets('a loader of its own', (tester) async {
      await tester.pumpWidget(
        host(const FluffySvg(MyLoader('https://example.com/logo.svg'))),
      );
      await settle(tester);
      expect(tester.getSize(find.byType(FluffySvg)), const Size(12, 12));
    });

    testWidgets('settings for a dark theme and precaching', (tester) async {
      const isDark = true;
      final bundle = _Bundle(square(16));
      await tester.pumpWidget(
        DefaultAssetBundle(bundle: bundle, child: host(const SizedBox())),
      );
      final context = tester.element(find.byType(SizedBox));
      await precacheSvg(const SvgAssetLoader('icons/a.svg'), context);
      final app = FluffySvg.asset('icons/a.svg', rasterize: false);
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: bundle,
          child: host(
            DefaultSvgSettings(
              settings: SvgSettings(
                currentColor: switch (isDark) {
                  true => const Color(0xFFE0E0E0),
                  false => const Color(0xFF202020),
                },
                backgroundParseThreshold: 32 * 1024,
              ),
              child: app,
            ),
          ),
        ),
      );
      expect(await pixelAt(tester, 8, 8), 0xFFE0E0E0);
    });

    testWidgets('its examples build', (tester) async {
      final bundle = _Bundle(square(16));
      final bytes = Uint8List.fromList(utf8.encode(square(16)));
      final shown = <Widget>[
        FluffySvg.string(
          '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/></svg>',
          width: 24,
          height: 24,
        ),
        FluffySvg.asset('icons/a.svg', width: 16, height: 16),
        FluffySvg.memory(bytes),
        FluffySvg.network(
          'data:image/svg+xml;base64,${base64.encode(bytes)}',
        ),
        FluffySvg.string(
          square(16),
          colorFilter: const ColorFilter.mode(
            Color(0xFF2196F3),
            BlendMode.srcIn,
          ),
        ),
        FluffySvg.asset(
          'icons/a.svg',
          semanticsLabel: 'Dart logo',
          placeholderBuilder: (context) => const SizedBox.square(dimension: 16),
          errorBuilder: (context, error, stackTrace) =>
              const SizedBox.square(dimension: 16),
        ),
        const FluffySvg(SvgStringLoader('<svg width="4" height="4"/>')),
      ];
      // Constructed, not shown: they would read the network and the disk.
      expect(
        [
          FluffySvg.file('/path/to/logo.svg', fit: BoxFit.contain),
          FluffySvg.network('https://img.shields.io/badge/license-MIT-blue'),
          const FluffySvg(SvgAssetLoader('a.svg', package: 'icons')),
        ],
        hasLength(3),
      );
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: bundle,
          child: host(
            DefaultSvgSettings(
              settings: const SvgSettings(
                currentColor: Color(0xFF444444),
                fonts: PlatformSvgFonts(sansSerif: 'Roboto'),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: shown),
            ),
          ),
        ),
      );
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(FluffySvg), findsNWidgets(shown.length));
    });
  });
}
