import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument _load(String html, {String css = ''}) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  if (css.isNotEmpty) document.extraSheets.add(css);
  document.loadString(html);
  return document;
}

/// Every element's box, as a full layout of the same page gives it.
List<String> _boxes(FluffyDocument document) => [
  for (var node = 0; node < document.arena.length; node++)
    if (document.arena.isElement(node))
      '$node ${document.layout.borderBoxInDocument(node)}',
];

String _paragraphs(int count, {String prefix = 'p'}) => [
  for (var index = 0; index < count; index++)
    '<p id="$prefix$index">paragraph $index with some words to wrap '
        'over a line or two ${'word ' * (index % 7)}</p>',
].join();

/// A long page with the constructs block flow meets: floats, flex and grid
/// containers, tables, lists, clipping boxes, positioned boxes, margins
/// that collapse and text that wraps.
String _mixedPage() {
  final sections = StringBuffer();
  for (var index = 0; index < 40; index++) {
    sections.write(
      '<section id="s$index" style="margin:12px 0">'
      '<h2>Heading $index</h2>${_paragraphs(4, prefix: 's${index}p')}'
      '<div style="display:flex;gap:4px"><div style="flex:1">${_paragraphs(2, prefix: 'f${index}a')}</div>'
      '<div style="flex:2">${_paragraphs(3, prefix: 'f${index}b')}</div></div>'
      '<div style="display:grid;grid-template-columns:1fr 2fr">'
      '<div>${_paragraphs(2, prefix: 'g${index}a')}</div><div>cell</div></div>'
      '<div style="float:left;width:60px;height:30px"></div>'
      '<ul><li>one</li><li>two ${'x ' * index}</li></ul>'
      '<table><tr><td>a</td><td>b ${'y ' * index}</td></tr></table>'
      '<div style="overflow:hidden;height:40px">${_paragraphs(3, prefix: 'o$index')}</div>'
      '<div style="position:relative;height:20px"><span style="position:absolute;'
      'top:4px;left:4px">abs</span></div>'
      '</section>',
    );
  }
  return '<main>$sections</main>';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a viewport pump lays out the top and estimates the rest', () {
    final document = _load(_paragraphs(400));
    final height = document.pump(400, 600, visibleBottom: 600);
    final deferral = document.layout.deferral;
    expect(deferral.isComplete, isFalse);
    expect(deferral.estimated, greaterThan(300));
    expect(height, greaterThan(2000));
    final full = _load(_paragraphs(400))..pump(400, 600);
    for (final id in ['p0', 'p5', 'p20']) {
      expect(document.rect(id), full.rect(id));
    }
  });

  test('pumping without a visible bottom gives the full layout', () {
    final document = _load(_mixedPage())..pump(400, 600, visibleBottom: 600);
    expect(document.layout.deferral.isComplete, isFalse);
    final height = document.pump(400, 600);
    final full = _load(_mixedPage());
    final fullHeight = full.pump(400, 600);
    expect(document.layout.deferral.isComplete, isTrue);
    expect(height, fullHeight);
    expect(_boxes(document), _boxes(full));
  });

  test('scrolling down a screen at a time ends with the full layout', () {
    final document = _load(_mixedPage());
    var bottom = 600.0;
    var passes = 0;
    while (true) {
      final height = document.pump(400, 600, visibleBottom: bottom);
      passes++;
      if (document.layout.deferral.isComplete) break;
      bottom = (bottom + 600).clamp(0, height);
      expect(passes, lessThan(500));
    }
    expect(passes, greaterThan(3));
    final full = _load(_mixedPage())..pump(400, 600);
    expect(_boxes(document), _boxes(full));
  });

  test('what was laid out stays put as the rest is corrected', () {
    final document = _load(_mixedPage())..pump(400, 600, visibleBottom: 600);
    final before = document.rect('s0p1');
    document.pump(400, 600, visibleBottom: 3000);
    expect(document.rect('s0p1'), before);
  });

  test('a geometry read lays out exactly what places the box', () {
    final document = _load(_mixedPage())..pump(400, 600, visibleBottom: 600);
    final full = _load(_mixedPage())..pump(400, 600);
    for (final id in ['s20p2', 'f25b1', 'g30a0', 'o352']) {
      final node = document.byId(id);
      expect(document.layout.deferral.isExact(node), isFalse, reason: id);
      document.layoutFor(node);
      expect(document.layout.deferral.isExact(node), isTrue, reason: id);
      expect(
        document.layout.borderBoxInDocument(node),
        full.layout.borderBoxInDocument(full.byId(id)),
        reason: id,
      );
    }
    expect(document.layout.deferral.isComplete, isFalse);
  });

  test('a read of a box near the top lays out nothing more', () {
    final document = _load(_paragraphs(400))
      ..pump(400, 600, visibleBottom: 600);
    final laidOut = document.layout.blocksLaidOut;
    final node = document.byId('p3');
    expect(document.layout.deferral.isExact(node), isTrue);
    document.layoutFor(node);
    expect(document.layout.blocksLaidOut, laidOut);
  });

  test('the root height is exact once read', () {
    final document = _load(_mixedPage())..pump(400, 600, visibleBottom: 600);
    final root = document.layout.rootElement();
    document.layoutFor(root);
    final full = _load(_mixedPage())..pump(400, 600);
    expect(
      document.layout.borderBoxInDocument(root),
      full.layout.borderBoxInDocument(full.layout.rootElement()),
    );
  });

  test('a fixed box at the end of a long page is laid out', () {
    const html =
        '<div style="height:10px"></div><footer><div id="f" '
        'style="position:fixed;top:0;left:0;width:50px;height:50px"></div>'
        '</footer>';
    final document = _load(
      html.replaceFirst('<footer>', '${_paragraphs(300)}<footer>'),
    )..pump(400, 600, visibleBottom: 600);
    expect(document.layout.deferral.isComplete, isFalse);
    expect(document.layout.width(document.byId('f')), 50);
    expect(
      InteractionController(document).hitTest(10, 30, 0),
      document.byId('f'),
    );
  });

  test('an absolute box placed against the top of the page is laid out', () {
    final html =
        '<div style="position:relative">${_paragraphs(300)}'
        '<div id="a" style="position:absolute;top:10px;left:0;width:30px;'
        'height:30px"></div></div>';
    final document = _load(html)..pump(400, 600, visibleBottom: 600);
    expect(document.layout.deferral.isComplete, isFalse);
    final full = _load(html)..pump(400, 600);
    expect(document.rect('a'), full.rect('a'));
  });

  test('a heading far down with an absolute link of its own waits', () {
    final html =
        '${_paragraphs(200)}<h2 id="h" style="position:relative">Title'
        '<a id="self" style="position:absolute;left:-20px">#</a></h2>'
        '${_paragraphs(20, prefix: 'q')}';
    final document = _load(html)..pump(400, 600, visibleBottom: 600);
    expect(document.layout.deferral.isDeferred(document.byId('h')), isTrue);
    document.pump(400, 600);
    final full = _load(html)..pump(400, 600);
    expect(_boxes(document), _boxes(full));
  });

  test('a clipping box scrolled by script lays out its content', () {
    final html =
        '<div id="c" style="overflow:hidden;height:100px">'
        '${_paragraphs(200)}</div>';
    final document = _load(html)..pump(400, 600, visibleBottom: 600);
    final clip = document.byId('c');
    document.layout.setScroll(clip, 0, 4000);
    document.pump(400, 600, visibleBottom: 600);
    final full = _load(html)..pump(400, 600);
    full.layout.setScroll(full.byId('c'), 0, 4000);
    expect(
      document.layout.scrollOf(clip),
      full.layout.scrollOf(full.byId('c')),
    );
    final shown = [
      for (var index = 0; index < 200; index++)
        if (full.boxOf('p$index').y case final top
            when top > 3990 && top < 4110)
          'p$index',
    ];
    expect(shown, isNotEmpty);
    for (final id in shown) {
      expect(document.rect(id), full.rect(id), reason: id);
    }
  });

  test('a scroll box lays out what its own view shows', () {
    final html =
        '<div id="c" style="overflow:auto;height:200px">'
        '${_paragraphs(300)}</div>';
    final document = _load(html)..pump(400, 600, visibleBottom: 600);
    final full = _load(html)..pump(400, 600);
    expect(document.layout.deferral.isComplete, isFalse);
    expect(document.layout.deferral.isDeferred(document.byId('p290')), isTrue);
    expect(document.rect('p2'), full.rect('p2'));
    final box = document.byId('c');
    final target = full.boxOf('p200').y;
    document.layout.setScroll(box, 0, target);
    full.layout.setScroll(full.byId('c'), 0, target);
    document.pump(400, 600, visibleBottom: 600);
    expect(document.rect('p200'), full.rect('p200'));
    expect(document.rect('p203'), full.rect('p203'));
    document.pump(400, 600);
    expect(_boxes(document), _boxes(full));
  });

  test('a fixed sidebar that scrolls lays out only its view', () {
    final html =
        '<nav id="toc" style="position:fixed;top:0;bottom:0;left:0;'
        'width:100px;overflow:auto">${_paragraphs(300, prefix: 't')}</nav>'
        '<main style="margin-left:100px">${_paragraphs(20)}</main>';
    final document = _load(html)..pump(400, 600, visibleBottom: 600);
    expect(document.layout.deferral.isDeferred(document.byId('t250')), isTrue);
    final full = _load(html)..pump(400, 600);
    expect(document.rect('t3'), full.rect('t3'));
    document.layoutFor(document.byId('t250'));
    expect(document.rect('t250'), full.rect('t250'));
  });

  test('estimated boxes are not painted or hit', () async {
    final document = _load(
      '<div style="height:200px"></div>'
      '${_paragraphs(100)}<div id="late" style="height:50px;background:#f00">'
      '</div>',
    )..pump(400, 600, visibleBottom: 600);
    final late = document.byId('late');
    expect(document.layout.deferral.isDeferred(late), isTrue);
    final top = document.layout.borderBoxInDocument(late).top;
    final hit = InteractionController(document).hitTest(10, 10, top);
    expect(hit, isNot(late));
  });

  test('turned off, a viewport pump lays out everything', () {
    final document = _load(_paragraphs(400));
    document.layout.deferral.enabled = false;
    document.pump(400, 600, visibleBottom: 600);
    expect(document.layout.deferral.isComplete, isTrue);
    expect(document.layout.deferral.estimated, 0);
  });

  test('a viewport pump paints the view as a full layout does', () async {
    final document = _load(_mixedPage())..pump(400, 600, visibleBottom: 600);
    final full = _load(_mixedPage())..pump(400, 600);
    Future<List<int>> pixels(FluffyDocument page) async {
      final recorder = ui.PictureRecorder();
      HtmlPainter(page).paint(
        ui.Canvas(recorder),
        const ui.Rect.fromLTWH(0, 0, 400, 600),
      );
      final image = await recorder.endRecording().toImage(400, 600);
      final data = await image.toByteData();
      image.dispose();
      return data?.buffer.asUint8List().toList() ?? const [];
    }

    expect(await pixels(document), await pixels(full));
  });
}
