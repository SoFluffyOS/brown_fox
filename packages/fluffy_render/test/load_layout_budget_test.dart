import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// A page as a load meets it: a sidebar fixed beside the page that scrolls
/// on its own, a long article, and a paragraph of many inline blocks.
String _page() {
  final items = [
    for (var index = 0; index < 200; index++)
      '<li><a href="#s$index">Section $index</a></li>',
  ].join();
  final paragraphs = [
    for (var index = 0; index < 1500; index++)
      '<p id="s$index">Paragraph $index ${'word ' * (index % 13)}</p>',
  ].join();
  final cards = [
    for (var index = 0; index < 800; index++)
      '<span class="card"><b>Card $index</b> ${'text ' * (index % 5)}</span> ',
  ].join();
  return '<style>'
      'nav { position: fixed; top: 0; bottom: 0; left: 0; width: 100px; '
      'overflow: auto }'
      'main { margin-left: 110px }'
      '.card { display: inline-block; width: 90px; margin: 2px }'
      '</style>'
      '<nav><ul>$items</ul></nav>'
      '<main><article>$paragraphs</article><div>$cards</div></main>';
}

FluffyDocument _document() {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  document.loadString(_page());
  return document;
}

const _width = 600.0;
const _height = 400.0;

/// Lays [document] out as a load does: the first frame, idle slices ahead
/// of the view until the page is laid out, and the rest at once.
void _load(FluffyDocument document) {
  document.pump(_width, _height, visibleBottom: _height);
  for (var slice = 0; slice < 5000; slice++) {
    if (document.layoutAhead(_height / 2) == null) break;
  }
  document.pump(_width, _height);
}

List<String> _boxes(FluffyDocument document) => [
  for (var node = 0; node < document.arena.length; node++)
    if (document.arena.isElement(node))
      '$node ${document.layout.borderBoxInDocument(node)}',
];

void main() {
  test('a page laid out in idle slices as it loads lays each block out about '
      'once, not again for every slice', () {
    final whole = _document()..pump(_width, _height);
    final once = whole.layout.blocksLaidOut;

    final loaded = _document();
    _load(loaded);
    final tally = loaded.layoutTally;
    expect(tally.passes(LayoutTrigger.ahead), greaterThan(20));
    // Laid out again every slice, the sidebar alone came to 200 blocks a
    // slice.
    expect(loaded.layout.blocksLaidOut, lessThan(once * 1.5));
    expect(tally.totalLaidOut, loaded.layout.blocksLaidOut);
    expect(_boxes(loaded), _boxes(whole));
  });

  test('blocks beside a float are kept between slices while the floats they '
      'meet stay where they were', () {
    final paragraphs = [
      for (var index = 0; index < 600; index++)
        '<p>Paragraph $index ${'word ' * (index % 7)}</p>',
    ].join();
    final page =
        '<style>figure { float: right; width: 120px; height: 2400px; '
        'margin: 0 } p { margin: 4px 0 }</style>'
        '<main><figure></figure>$paragraphs</main>';
    FluffyDocument make() {
      final document = FluffyDocument(
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      );
      document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
      document.loadString(page);
      return document;
    }

    final whole = make()..pump(_width, _height);
    final once = whole.layout.blocksLaidOut;

    final loaded = make();
    _load(loaded);
    expect(loaded.layoutTally.passes(LayoutTrigger.ahead), greaterThan(20));
    // Laid out again every slice, the paragraphs beside the figure came to
    // more than a hundred blocks a slice.
    expect(loaded.layout.blocksLaidOut, lessThan(once * 1.5));
    expect(_boxes(loaded), _boxes(whole));
  });

  test('the tally counts passes by what asked for them', () {
    final document = _document()..pump(_width, _height, visibleBottom: _height);
    final tally = document.layoutTally;
    expect(tally.passes(LayoutTrigger.frame), 1);
    expect(tally.passes(LayoutTrigger.whole), 0);
    document.layoutAhead(_height);
    expect(tally.passes(LayoutTrigger.ahead), 1);
    document.pump(_width, _height);
    expect(tally.passes(LayoutTrigger.whole), 1);
    expect(tally.totalPasses, 3);
    document.loadString('<p>new page</p>');
    expect(document.layoutTally.totalPasses, 0);
  });

  test('a box that scrolls on its own is kept between slices while nothing '
      'in it changed, and laid out again once it scrolls', () {
    final document = _document()..pump(_width, _height, visibleBottom: _height);
    final arena = document.arena;
    final navTag = arena.atoms.intern('nav');
    final nav = [
      for (var node = 0; node < arena.length; node++)
        if (arena.tagAtom[node] == navTag) node,
    ].single;
    final layout = document.layout;
    expect(layout.deferral.isPartial(nav), isTrue);
    final kept = layout.blocksReused;
    final laid = layout.blocksLaidOut;
    document.layoutAhead(_height);
    // The sidebar comes from the cache whole: of what the slice laid out,
    // nothing is in it.
    expect(layout.blocksReused, greaterThan(kept));
    expect(layout.blocksLaidOut - laid, lessThan(60));
    layout.setScroll(nav, 0, 300);
    final scrolledFrom = layout.blocksLaidOut;
    document.pump(_width, _height, visibleBottom: _height);
    // What came into the sidebar's view is laid out.
    expect(layout.blocksLaidOut - scrolledFrom, greaterThan(20));
  });

  test('a paragraph of many inline blocks goes on from the lines the slice '
      'before laid out, slice after slice', () {
    final cards = [
      for (var index = 0; index < 1200; index++)
        '<span class="card"><b>Card $index</b> ${'text ' * (index % 5)}</span> ',
    ].join();
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    document.extraSheets.add(
      'html { font-size: 10px } body { margin: 0 }'
      '.card { display: inline-block; width: 280px; height: 60px; margin: 2px }',
    );
    document.loadString('<div>$cards</div>');
    document.pump(_width, _height, visibleBottom: _height);
    var slices = 0;
    while (slices < 5000 && document.layoutAhead(_height / 2) != null) {
      slices++;
    }
    expect(slices, greaterThan(20));
    // Every other slice built the paragraph from its first box again,
    // taking each box laid out before from the cache: tens of thousands.
    expect(document.layout.blocksReused, lessThan(1200));
  });
}
