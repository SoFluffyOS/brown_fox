import 'dart:ui' show Rect;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _css =
    'html { font-size: 10px } body { margin: 0 } p { margin: 0 0 4px } '
    '.layout { display: grid; '
    'grid-template-columns: minmax(0, 120px) minmax(0, 1fr); gap: 20px } '
    '.side { position: sticky; top: 0; max-height: 300px; overflow-y: auto; '
    'padding: 6px } '
    '.side ul { margin: 0; padding: 0 0 0 10px } '
    '.side li { display: list-item; padding: 2px 0 } '
    '.inline { position: relative } '
    '.row { display: flex }';

/// A page laid out as developer.mozilla.org's: a sidebar that scrolls on
/// its own beside a long article in a grid, its link [current] among
/// [items] links, the article [paragraphs] long.
String _page({
  int items = 200,
  int current = 150,
  int paragraphs = 1500,
  String sideClass = 'side',
  String early = '',
}) {
  final links = [
    for (var index = 0; index < items; index++)
      switch (index == current) {
        true => '<li><a id="current" href="#">page $index</a></li>',
        false => '<li><a href="#">page $index</a></li>',
      },
  ].join();
  final article = [
    for (var index = 0; index < paragraphs; index++)
      '<p>paragraph $index of the article, long enough to wrap once</p>',
  ].join();
  return '<div class="layout"><aside class="$sideClass" id="side">'
      '<h2>Pages</h2><ul id="early">$early</ul><ul>$links</ul></aside>'
      '<main id="main">$article</main></div>';
}

/// The page loaded and styled, its first frame not laid out yet.
FluffyDocument _unpainted(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  )..extraSheets.add(_css);
  return document..loadString(html);
}

final String _items = [
  for (var index = 0; index < 120; index++) '<li>new $index</li>',
].join();

Rect? _offset(FluffyDocument document, String id) =>
    ClientRects(document.layout).offsetBox(document.byId(id));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('before the first frame, an offsetTop read in a sidebar that scrolls '
      'beside a long article lays out the sidebar up to the link, not the '
      'article', () {
    final html = _page();
    final document = _unpainted(html);
    final fresh = layoutHtml(html, css: _css);
    final before = document.layout.blocksLaidOut;
    expect(document.layoutOffsetFor(document.byId('current')), isTrue);
    expect(document.offsetReads, 1);
    expect(_offset(document, 'current'), _offset(fresh, 'current'));
    expect(document.layout.blocksLaidOut - before, lessThan(400));
    // The first frame lays out the view as it would have.
    document.pump(400, 600, visibleBottom: 600);
    // Below the view the article's height is estimated until it shows.
    expect(document.rect('main').take(3), fresh.rect('main').take(3));
    expect(_offset(document, 'current'), _offset(fresh, 'current'));
  });

  test('on a shown page, links put in before the current one are laid out '
      'for the read, and the article is not', () {
    final document = layoutHtml(_page(items: 20, current: 10), css: _css)
      ..pump(400, 600, visibleBottom: 600)
      ..markPainted()
      ..restyleSlice = const Duration(milliseconds: 8);
    final early = document.byId('early');
    final added = HtmlParser(
      document.arena,
    ).parseFragment(StringSourceText(_items), early);
    document.arena.markDirty(early, DirtyFlags.all);
    for (final node in added) {
      document.arena.markDirty(node, DirtyFlags.all);
    }
    document.styles.resolveDirty();
    final before = document.layout.blocksLaidOut;
    expect(document.layoutOffsetFor(document.byId('current')), isTrue);
    expect(document.layout.blocksLaidOut - before, lessThan(400));
    final fresh = layoutHtml(
      _page(items: 20, current: 10, early: _items),
      css: _css,
    );
    expect(_offset(document, 'current'), _offset(fresh, 'current'));
  });

  test('a box whose offset parent shares its flow with what is around it, '
      'or that sits in a flex box, is read as before', () {
    final inFlow = _unpainted(_page(sideClass: 'inline'));
    expect(inFlow.layoutOffsetFor(inFlow.byId('current')), isFalse);
    final inFlex = _unpainted(
      '<div class="side"><div class="row"><span>a</span>'
      '<span id="current">b</span></div></div>',
    );
    expect(inFlex.layoutOffsetFor(inFlex.byId('current')), isFalse);
    expect(inFlow.offsetReads + inFlex.offsetReads, 0);
  });

  test('before the first frame, an offsetTop read of an item of a sidebar '
      'taller than the view places it as a full layout does', () {
    final items = [
      for (var index = 0; index < 300; index++)
        '<li id="i$index"><a style="display:inline-block">item $index</a></li>',
    ].join();
    final html =
        '<aside style="position:sticky;top:0;overflow-y:auto">'
        '<ol>$items</ol></aside>';
    const css = 'li { display: block }';
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    )..extraSheets.add('$_css $css');
    document.loadString(html);
    final fresh = layoutHtml(html, css: '$_css $css');
    final read = document.layoutOffsetFor(document.byId('i250'));
    expect(read, isTrue);
    expect(
      _offset(document, 'i250')?.topLeft,
      _offset(fresh, 'i250')?.topLeft,
    );
  });
}
