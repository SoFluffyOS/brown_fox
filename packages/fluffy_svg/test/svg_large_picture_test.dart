import 'package:fluffy_svg/engine.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A picture with as much to draw as a detailed flag.
final String detailed = [
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">',
  for (var index = 0; index < 2000; index++)
    '<circle cx="${index % 100}" cy="${index ~/ 20}" r="2" fill="#f00"/>',
  '</svg>',
].join();

const String simple =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
    '<rect width="100" height="100" fill="#f00"/></svg>';

Widget shown(String source, double size, {bool rasterize = true}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: OverflowBox(
          alignment: Alignment.topLeft,
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          // Parsed in place, not on an isolate a test would wait for.
          child: DefaultSvgSettings(
            settings: const SvgSettings(backgroundParseThreshold: null),
            child: FluffySvg.string(
              source,
              width: size,
              height: size,
              rasterize: rasterize,
            ),
          ),
        ),
      ),
    );

class _Drawn extends LeafRenderObjectWidget {
  const _Drawn(this.image, this.cache);

  final SvgImage? image;
  final SvgRasterCache cache;

  @override
  RenderSvgPicture createRenderObject(BuildContext context) =>
      RenderSvgPicture(image: image, rasterCache: cache);
}

void main() {
  final cache = SvgRasterCache.shared;

  setUp(() {
    FluffySvg.clearCaches();
    cache
      ..hits = 0
      ..misses = 0;
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.runAsync(() => cache.settled);
    await tester.pumpAndSettle();
  }

  void useOnePixelRatio(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('a large detailed picture is drawn as vectors, then from a '
      'bitmap once its size has held', (tester) async {
    useOnePixelRatio(tester);
    await tester.pumpWidget(shown(detailed, 600));
    expect(cache.misses, 0);
    await settle(tester);
    expect(cache.misses, 1);
    expect(cache.bytes, 600 * 600 * 4);
    expect(cache.hits, 1);
  });

  testWidgets('a large simple picture stays vectors, and so does one asked '
      'for as vectors', (tester) async {
    useOnePixelRatio(tester);
    await tester.pumpWidget(shown(simple, 600));
    await settle(tester);
    await tester.pumpWidget(shown(detailed, 600, rasterize: false));
    await settle(tester);
    expect(cache.misses, 0);
  });

  testWidgets('one past the most pixels a bitmap has stays vectors', (
    tester,
  ) async {
    useOnePixelRatio(tester);
    await tester.pumpWidget(shown(detailed, 1500));
    await settle(tester);
    expect(cache.misses, 0);
  });

  testWidgets('zooming makes no bitmap until it stops', (tester) async {
    useOnePixelRatio(tester);
    for (var step = 0; step < 20; step++) {
      await tester.pumpWidget(shown(detailed, 600.0 + step));
    }
    expect(cache.misses, 0);
    await settle(tester);
    expect(cache.misses, 1);
    expect(cache.bytes, 619 * 619 * 4);
  });

  testWidgets('a picture gone before its size held makes no bitmap', (
    tester,
  ) async {
    useOnePixelRatio(tester);
    await tester.pumpWidget(shown(detailed, 600));
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    expect(cache.misses, 0);
  });

  testWidgets('pictures drawn together that take more than the cache holds '
      'do not push each other out over and over', (tester) async {
    useOnePixelRatio(tester);
    final small = SvgRasterCache(maxBytes: 600 * 600 * 4 * 2);
    final images = [
      for (var index = 0; index < 3; index++) SvgImage.parse(detailed),
    ];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            for (final image in images)
              Positioned(
                width: 600,
                height: 600,
                child: _Drawn(image, small),
              ),
          ],
        ),
      ),
    );
    for (var round = 0; round < 6; round++) {
      await tester.pumpAndSettle();
      await tester.runAsync(() => small.settled);
    }
    expect((small.misses, small.length), (2, 2));
    small.clear();
  });

  test('a bitmap is made once for all who ask, and one dropped meanwhile '
      'is not kept', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final own = SvgRasterCache();
    final image = SvgImage.parse(detailed);
    if (image == null) fail('no picture');
    var ready = 0;
    own
      ..prepare(image, 600, 600, () => ready++)
      ..prepare(image, 600, 600, () => ready++);
    expect(own.keptOf(image, 600, 600), isNull);
    await own.settled;
    expect((ready, own.misses), (2, 1));
    expect(own.keptOf(image, 600, 600), isNotNull);

    own
      ..clear()
      ..prepare(image, 700, 700, () => ready++)
      ..evict(image);
    await own.settled;
    expect((ready, own.length, own.bytes), (2, 0, 0));
  });
}
