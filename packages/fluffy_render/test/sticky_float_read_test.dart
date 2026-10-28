import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _css =
    'body { margin: 0 } p { margin: 0; height: 20px } '
    '.names { float: left; position: sticky; top: 0; width: 100% } '
    '.avatar { height: 50px } '
    '.grid { display: grid; grid-auto-flow: column; '
    'grid-template-columns: 100px 1fr } '
    '.flex { display: flex } .flex > div:first-child { width: 100px } '
    '.card { margin-top: -10px }';

String _paragraphs(int from, int to) => [
  for (var index = from; index < to; index++) '<p>$index</p>',
].join();

/// A page with a side column, as github.com's profile: a card whose name
/// floats and sticks, more of the card below it, and a main column.
String _page(String container, {int main = 10}) =>
    '<div class="$container"><div><div class="card" id="card">'
    '<div class="clearfix"><div class="avatar"></div>'
    '<div class="names" id="names">Simon</div></div>'
    '<div>${_paragraphs(0, 5)}</div></div></div>'
    '<div id="main">${_paragraphs(0, main)}</div></div>';

/// The page shown, then its card restyled and 300 paragraphs put in its
/// main column, so the column is far taller than the side one.
FluffyDocument _changed(String container) {
  final doc = layoutHtml(_page(container), css: _css)
    ..pump(400, 600, visibleBottom: 600)
    ..markPainted()
    ..restyleSlice = const Duration(milliseconds: 8);
  final arena = doc.arena;
  arena.setAttribute(
    doc.byId('card'),
    arena.atoms.intern('style'),
    'padding-top: 2px',
  );
  final main = doc.byId('main');
  final p = arena.atoms.intern('p');
  for (var index = 10; index < 310; index++) {
    final paragraph = arena.createElement(p);
    arena
      ..appendChild(paragraph, arena.createTextNode('$index'))
      ..appendChild(main, paragraph);
  }
  doc.styles.resolveDirty();
  return doc;
}

/// As [_page], with the avatar on a line before the float, so the float
/// is placed after the line and comes from the cache, and more after it.
String _trailingPage({int main = 10}) =>
    '<div class="grid"><div><div class="card" id="card">'
    '<div class="clearfix" id="clearfix">'
    '<div class="avatar" style="display:inline-block;width:100%"></div>'
    '<div class="names" id="names">Simon</div>'
    '<div>${_paragraphs(0, 3)}</div></div>'
    '<div>${_paragraphs(0, 5)}</div></div></div>'
    '<div id="main">${_paragraphs(0, main)}</div></div>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a read of a float the cache gives again as a grid stretches its '
      'item to its row lays out what places it, not the page', () {
    final doc = layoutHtml(_trailingPage(), css: _css)
      ..pump(400, 600, visibleBottom: 600)
      ..markPainted()
      ..restyleSlice = const Duration(milliseconds: 8);
    final arena = doc.arena;
    final style = arena.atoms.intern('style');
    arena.setAttribute(doc.byId('clearfix'), style, 'padding-top: 2px');
    final main = doc.byId('main');
    final p = arena.atoms.intern('p');
    for (var index = 10; index < 310; index++) {
      final paragraph = arena.createElement(p);
      arena
        ..appendChild(paragraph, arena.createTextNode('$index'))
        ..appendChild(main, paragraph);
    }
    doc.styles.resolveDirty();
    doc.layoutFor(doc.byId('names'));
    expect(doc.fullReads, 0);
    final fresh = layoutHtml(
      _trailingPage(main: 310).replaceFirst(
        'id="clearfix"',
        'id="clearfix" style="padding-top: 2px"',
      ),
      css: _css,
    );
    expect(doc.rect('names'), fresh.rect('names'));
  });

  test('a read of a box in a column item of a set height lays out none '
      'of the items after it', () {
    String page(int more) =>
        '<div id="column" style="display:flex;flex-direction:column">'
        '<div style="flex:0 0 60px;min-height:0"><div style="display:flex">'
        '<div id="box">x</div></div></div>${_paragraphs(0, more)}</div>';
    final doc = layoutHtml(page(10), css: _css)
      ..pump(400, 600, visibleBottom: 600)
      ..markPainted()
      ..restyleSlice = const Duration(milliseconds: 8);
    final arena = doc.arena;
    final column = doc.byId('column');
    final p = arena.atoms.intern('p');
    for (var index = 10; index < 300; index++) {
      final paragraph = arena.createElement(p);
      arena
        ..appendChild(paragraph, arena.createTextNode('$index'))
        ..appendChild(column, paragraph);
    }
    doc.styles.resolveDirty();
    final before = doc.layout.blocksLaidOut;
    doc.layoutFor(doc.byId('box'));
    expect(doc.layout.blocksLaidOut - before, lessThan(20));
    expect(doc.fullReads, 0);
    expect(doc.rect('box'), layoutHtml(page(300), css: _css).rect('box'));
  });

  test('a read of a box in a column item measured from the cache, which '
      'a grid lays out again as it stretches the item holding it, lays out '
      'what places it, not the page', () {
    String page(int main, {String more = ''}) =>
        '<div class="grid"><div><div id="column" '
        'style="display:flex;flex-direction:column"><p>first</p>'
        '<div><div style="display:flex"><div id="box">x</div></div></div>'
        '$more</div></div><div id="main">${_paragraphs(0, main)}</div></div>';
    final doc = layoutHtml(page(10), css: _css)
      ..pump(400, 600, visibleBottom: 600)
      ..markPainted()
      ..restyleSlice = const Duration(milliseconds: 8);
    final arena = doc.arena;
    final p = arena.atoms.intern('p');
    arena.appendChild(doc.byId('column'), arena.createElement(p));
    final main = doc.byId('main');
    for (var index = 10; index < 300; index++) {
      final paragraph = arena.createElement(p);
      arena
        ..appendChild(paragraph, arena.createTextNode('$index'))
        ..appendChild(main, paragraph);
    }
    doc.styles.resolveDirty();
    doc.layoutFor(doc.byId('box'));
    expect(doc.fullReads, 0);
    final fresh = layoutHtml(page(300, more: '<p></p>'), css: _css);
    expect(doc.rect('box'), fresh.rect('box'));
  });

  for (final container in ['grid', 'flex']) {
    test('a read of a float in a $container item the $container stretches '
        'to its row lays out what places it, not the page', () {
      final doc = _changed(container);
      doc.layoutFor(doc.byId('names'));
      expect(doc.fullReads, 0);
      final fresh = layoutHtml(
        _page(container, main: 310).replaceFirst(
          'id="card"',
          'id="card" style="padding-top: 2px"',
        ),
        css: _css,
      );
      expect(doc.rect('names'), fresh.rect('names'));
      // The read leaves the box exact: read again, it lays out nothing.
      final passes = doc.layout.pass;
      doc.layoutFor(doc.byId('names'));
      expect(doc.layout.pass, passes);
    });
  }
}
