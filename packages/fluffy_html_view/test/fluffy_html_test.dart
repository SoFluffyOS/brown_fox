import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_html_view/fluffy_html_view.dart';
import 'package:fluffy_html_view/src/src.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart' show RenderHtmlDocument;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A red bitmap, 2 by 1.
final Uint8List _bitmap = base64.decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAADUlEQVR4nGP4z8AARAAI/gH/xp559wAAAABJRU5ErkJggg==',
);

const String _vector =
    '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="30">'
    '<rect width="40" height="30" fill="#00f"/></svg>';

/// Drawn by a shader, which loads after the first frame.
const String _noise =
    '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="30">'
    '<filter id="f"><feFlood flood-color="#0f0" result="a"/>'
    '<feComposite in="a" in2="a" operator="arithmetic" k2="1"/></filter>'
    '<rect width="40" height="30" filter="url(#f)"/></svg>';

final List<Uri> _asked = [];

Future<Uint8List?> _load(Uri uri) async {
  _asked.add(uri);
  return switch (uri.pathSegments.last) {
    'red.png' => _bitmap,
    'blue.svg' || 'badge' => utf8.encode(_vector),
    'noise' => utf8.encode(_noise),
    'throws' => throw StateError('no such picture'),
    _ => null,
  };
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: DefaultTextStyle(
    style: const TextStyle(fontSize: 10, height: 1, color: Color(0xFF000000)),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 200,
        child: SingleChildScrollView(
          child: RepaintBoundary(key: const ValueKey('page'), child: child),
        ),
      ),
    ),
  ),
);

Widget _page(String html, {String css = '', HtmlSlotBuilder? slotBuilder}) =>
    _host(
      FluffyHtml(
        html,
        css: 'img { display: block } $css',
        baseUrl: Uri.parse('https://example.com/docs/'),
        loadImage: _load,
        slotBuilder: slotBuilder,
      ),
    );

Future<void> _settle(WidgetTester tester) async {
  for (var turn = 0; turn < 4; turn++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(FluffyHtml)).height;

Future<int> _pixelAt(WidgetTester tester, int x, int y) async {
  final page = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('page')),
  );
  final data = await tester.runAsync(() async {
    final image = await page.toImage();
    final bytes = await image.toByteData();
    final width = image.width;
    image.dispose();
    return bytes?.getUint32((y * width + x) * 4);
  });
  return data ?? 0;
}

void main() {
  setUp(() {
    _asked.clear();
    FluffyHtml.clearImageCache();
  });

  testWidgets('a bitmap takes its natural size once loaded, scaled by CSS', (
    tester,
  ) async {
    await tester.pumpWidget(_page('<img src="red.png">'));
    expect(_height(tester), lessThan(1));
    await _settle(tester);
    expect(_height(tester), 1);
    expect(_asked.single, Uri.parse('https://example.com/docs/red.png'));

    await tester.pumpWidget(
      _page('<img src="red.png">', css: 'img { width: 100% }'),
    );
    await _settle(tester);
    expect(_height(tester), 100);
    expect(await _pixelAt(tester, 100, 50), 0xFF0000FF);
    expect(_asked, hasLength(1));
  });

  testWidgets('an SVG is told by its content, not its address', (
    tester,
  ) async {
    await tester.pumpWidget(_page('<img src="badge">'));
    await _settle(tester);
    expect(_height(tester), 30);
    expect(await _pixelAt(tester, 20, 15), 0x0000FFFF);
  });

  testWidgets('an SVG filter a shader draws shows', (tester) async {
    await tester.pumpWidget(_page('<img src="noise">'));
    await _settle(tester);
    expect(await _pixelAt(tester, 20, 15), 0x00FF00FF);
  });

  testWidgets('a data: address never reaches the loader', (tester) async {
    final source = 'data:image/png;base64,${base64.encode(_bitmap)}';
    await tester.pumpWidget(_page('<img src="$source" width="20">'));
    await _settle(tester);
    expect(_height(tester), 10);
    expect(_asked, isEmpty);
  });

  testWidgets('a picture that cannot be had shows its alt text', (
    tester,
  ) async {
    for (final source in ['missing.png', 'throws']) {
      await tester.pumpWidget(
        _page('<img src="$source" alt="a cat">', css: 'img { height: auto }'),
      );
      await _settle(tester);
      expect(_height(tester), greaterThan(5), reason: source);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a CSS background is loaded and painted', (tester) async {
    await tester.pumpWidget(
      _page(
        '<div></div>',
        css: 'div { height: 30px; background: url(blue.svg) }',
      ),
    );
    await _settle(tester);
    expect(await _pixelAt(tester, 20, 15), 0x0000FFFF);
  });

  testWidgets('a picture loaded before shows in the first frame', (
    tester,
  ) async {
    await tester.pumpWidget(_page('<img src="blue.svg">'));
    await _settle(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_page('<p>again</p><img src="blue.svg">'));
    expect(_height(tester), greaterThan(30));
    expect(_asked, hasLength(1));
  });

  testWidgets('a view gone before its picture arrives is left alone', (
    tester,
  ) async {
    await tester.pumpWidget(_page('<img src="red.png">'));
    await tester.pumpWidget(const SizedBox());
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('links are resolved against the base address', (tester) async {
    final tapped = <String>[];
    await tester.pumpWidget(
      _host(
        FluffyHtml(
          '<a href="../more?x=1" style="display:block">more</a>',
          baseUrl: Uri.parse('https://example.com/docs/'),
          onTapLink: tapped.add,
        ),
      ),
    );
    await tester.tapAt(const Offset(10, 5));
    await tester.pump(const Duration(seconds: 1));
    expect(tapped, ['https://example.com/more?x=1']);
  });

  testWidgets('a slot replaces an element with a widget', (tester) async {
    await tester.pumpWidget(
      _page(
        '<p>before</p><my-chart data-points="3"></my-chart>',
        slotBuilder: (element) => switch (element.tag) {
          'my-chart' => HtmlSlot.block(
            SizedBox(
              height: 40,
              child: Text('${element.attribute('data-points')} points'),
            ),
          ),
          _ => null,
        },
      ),
    );
    await tester.pump();
    expect(find.text('3 points'), findsOneWidget);
    expect(_height(tester), greaterThan(40));
  });

  testWidgets('Markdown shows through its format, pictures too', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        FluffyHtml(
          '# Title\n\n![blue](blue.svg)',
          format: const MarkdownFormat(),
          baseUrl: Uri.parse('https://example.com/'),
          loadImage: _load,
        ),
      ),
    );
    await _settle(tester);
    final page = tester.renderObject<RenderHtmlDocument>(
      find.byType(FluffyHtml),
    );
    expect(page.size.height, greaterThan(40));
    expect(_asked, hasLength(1));
  });

  test('the cache keeps to its bytes and loads once for all who ask', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final cache = HtmlImageCache(maxBytes: 8);
    final both = await Future.wait([
      cache.load(_load, 'https://a.dev/red.png'),
      cache.load(_load, 'https://a.dev/red.png'),
    ]);
    expect(both, everyElement(isA<HtmlBitmap>()));
    expect(_asked, hasLength(1));
    expect(cache.bytes, 8);

    await cache.load(_load, 'https://b.dev/red.png');
    expect(cache.bytes, 8);
    expect(cache.take(_load, 'https://a.dev/red.png'), isNull);
    expect(cache.take(_load, 'https://b.dev/red.png'), isNotNull);
  });

  test('addresses are resolved as a browser resolves them', () {
    final base = Uri.parse('https://a.dev/x/y');
    expect(HtmlImages.addressOf('z.png', base), 'https://a.dev/x/z.png');
    expect(HtmlImages.addressOf('//b.dev/z', null), 'https://b.dev/z');
    expect(HtmlImages.addressOf('z.png', null), isNull);
    expect(HtmlImages.addressOf('asset:i/z.png', base), 'asset:i/z.png');
  });
}
