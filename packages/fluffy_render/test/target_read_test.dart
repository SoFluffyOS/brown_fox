import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _css = 'body { margin: 0 } p { margin: 0; height: 20px }';

String _paragraphs(int from, int to) => [
  for (var index = from; index < to; index++) '<p id="p$index">$index</p>',
].join();

/// A shown page of ten paragraphs to which a script then appends 300 more,
/// as a page puts in a large fragment.
FluffyDocument _grown({Duration? slice}) {
  final doc = layoutHtml(_paragraphs(0, 10), css: _css)
    ..pump(400, 600, visibleBottom: 600)
    ..markPainted()
    ..restyleSlice = slice;
  final arena = doc.arena;
  final body = arena.parentIdx[doc.byId('p0')];
  final p = arena.atoms.intern('p');
  final id = arena.atoms.intern('id');
  for (var index = 10; index < 310; index++) {
    final paragraph = arena.createElement(p);
    arena
      ..setAttribute(paragraph, id, 'p$index')
      ..appendChild(paragraph, arena.createTextNode('$index'))
      ..appendChild(body, paragraph);
  }
  // Styled already, as by a frame's restyle: only their layout waits.
  doc.styles.resolveDirty();
  return doc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a read on a shown page lays out what places its box and leaves the '
      'boxes below it to the view', () {
    final doc = _grown(slice: const Duration(milliseconds: 8));
    final before = doc.layout.blocksLaidOut;
    doc.layoutFor(doc.byId('p3'));
    expect(doc.rect('p3'), [0, 60, 400, 20]);
    expect(doc.layout.blocksLaidOut - before, lessThan(10));
    // A box the read laid out exactly is read again with no pass.
    final passes = doc.layout.pass;
    doc.layoutFor(doc.byId('p2'));
    expect(doc.rect('p2'), [0, 40, 400, 20]);
    expect(doc.layout.pass, passes);
    // The view's next frame lays out what is in sight, as a fresh load.
    doc.pump(400, 600, visibleBottom: 600);
    final fresh = layoutHtml(_paragraphs(0, 310), css: _css)..pump(400, 600);
    for (final id in ['p0', 'p3', 'p12', 'p40']) {
      expect(doc.rect(id), fresh.rect(id), reason: id);
    }
    doc.layoutFor(doc.byId('p250'));
    expect(doc.rect('p250'), fresh.rect('p250'));
  });

  test('a frame of a page the user moves lays out its view and a little '
      'past it, and idle layout the rest of the margin', () {
    final doc = _grown(slice: const Duration(milliseconds: 8));
    doc.pump(400, 600, visibleBottom: 600, sliced: true);
    final deferral = doc.layout.deferral;
    expect(deferral.laidOutTo, 600 + 600 * FluffyDocument.firstAheadScreens);
    for (var slice = 0; slice < 20 && doc.hasEstimates; slice++) {
      doc.layoutAhead(300);
    }
    expect(
      deferral.laidOutTo,
      greaterThanOrEqualTo(600 + 600 * FluffyDocument.aheadScreens),
    );
    // A frame that stands still lays out the whole margin at once.
    final still = _grown(slice: const Duration(milliseconds: 8))
      ..pump(400, 600, visibleBottom: 600);
    expect(
      still.layout.deferral.laidOutTo,
      600 + 600 * FluffyDocument.aheadScreens,
    );
  });

  test('a read of a box in a part of the page not shown restyles its '
      'ancestors and lays out nothing', () {
    final doc =
        layoutHtml(
            '${_paragraphs(0, 10)}<div id="closed" style="display:none">'
            '<p id="inside">x</p></div>',
            css: _css,
          )
          ..pump(400, 600, visibleBottom: 600)
          ..markPainted()
          ..restyleSlice = const Duration(milliseconds: 8);
    final style = doc.arena.atoms.intern('style');
    doc.arena
      ..setAttribute(doc.byId('p0'), style, 'height:50px')
      ..setAttribute(doc.byId('inside'), style, 'height:40px');
    final passes = doc.layout.pass;
    doc.layoutFor(doc.byId('inside'));
    expect(doc.layout.pass, passes);
    expect(doc.rect('inside'), [0, 0, 0, 0]);
    // Shown again, it is laid out where it is.
    doc.arena.setAttribute(doc.byId('closed'), style, 'display:block');
    doc.layoutFor(doc.byId('inside'));
    expect(doc.rect('inside'), [0, 230, 400, 40]);
  });

  test('a read before the first frame lays out what places its box and '
      'leaves the view to that frame', () {
    // As a session loads a page into a view that gave it its size.
    final doc =
        FluffyDocument(
            fonts: FontResolver(
              sansSerif: 'Ahem',
              monospace: 'Ahem',
              serif: 'Ahem',
            ),
          )
          ..extraSheets.add('html { font-size: 10px } $_css')
          ..pump(400, 600)
          ..loadString(_paragraphs(0, 310));
    final before = doc.layout.blocksLaidOut;
    doc.layoutFor(doc.byId('p3'));
    expect(doc.rect('p3'), [0, 60, 400, 20]);
    expect(doc.layout.blocksLaidOut - before, lessThan(10));
    doc.pump(400, 600, visibleBottom: 600);
    final fresh = layoutHtml(_paragraphs(0, 310), css: _css)..pump(400, 600);
    for (final id in ['p0', 'p3', 'p12', 'p30']) {
      expect(doc.rect(id), fresh.rect(id), reason: id);
    }
    doc.layoutFor(doc.byId('p250'));
    expect(doc.rect('p250'), fresh.rect('p250'));
  });

  test('before the first frame, a read of a box in a page that is a flex '
      'column lays out only what is before the box', () {
    // As go.dev, whose body is a column of the header, the main part and
    // the footer, reads where a slide of a carousel is.
    const css =
        'body { display: flex; flex-direction: column; min-height: 100vh } '
        '.row { display: flex } .row > div { flex: 1 }';
    final page =
        '<main>${_paragraphs(0, 20)}'
        '<div class="row"><div id="slide">a</div><div>b</div></div>'
        '${_paragraphs(20, 300)}</main><footer>${_paragraphs(300, 400)}'
        '</footer>';
    final doc =
        FluffyDocument(
            fonts: FontResolver(
              sansSerif: 'Ahem',
              monospace: 'Ahem',
              serif: 'Ahem',
            ),
          )
          ..extraSheets.add('html { font-size: 10px } $_css $css')
          ..pump(400, 600)
          ..loadString(page);
    final before = doc.layout.blocksLaidOut;
    doc.layoutFor(doc.byId('slide'));
    expect(doc.layout.blocksLaidOut - before, lessThan(40));
    final fresh = layoutHtml(page, css: '$_css $css')..pump(400, 600);
    expect(doc.rect('slide'), fresh.rect('slide'));
    doc.pump(400, 600, visibleBottom: 600);
    for (final id in ['slide', 'p25', 'p350']) {
      doc.layoutFor(doc.byId(id));
      expect(doc.rect(id), fresh.rect(id), reason: id);
    }
  });

  test('before the first frame, a read of a box in a flex column that '
      'places its items as a whole lays out the column', () {
    const css =
        '.col { display: flex; flex-direction: column; '
        'justify-content: flex-end; aspect-ratio: 1 / 8 }';
    final page =
        '<div class="col">${_paragraphs(0, 20)}'
        '<div id="box">a</div><div>${_paragraphs(20, 100)}</div></div>';
    final doc =
        FluffyDocument(
            fonts: FontResolver(
              sansSerif: 'Ahem',
              monospace: 'Ahem',
              serif: 'Ahem',
            ),
          )
          ..extraSheets.add('html { font-size: 10px } $_css $css')
          ..pump(400, 600)
          ..loadString(page);
    doc.layoutFor(doc.byId('box'));
    final fresh = layoutHtml(page, css: '$_css $css')..pump(400, 600);
    expect(doc.rect('box'), fresh.rect('box'));
    expect(doc.fullReads, 0);
  });

  test('without a view the read lays out the view as a frame would', () {
    final doc = _grown();
    final before = doc.layout.blocksLaidOut;
    doc.layoutFor(doc.byId('p3'));
    expect(doc.rect('p3'), [0, 60, 400, 20]);
    expect(doc.layout.blocksLaidOut - before, greaterThan(20));
  });
}
