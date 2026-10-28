import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _css = 'body { margin: 0 } p { margin: 0 }';

/// The restyle slice of the pages read: set, a view lays the page out in
/// frames and a read lays out only what places its box.
Duration? _slice;

/// Lays out [html], gives each element of [changes] the `style` it names,
/// reads the geometry of [target] as script does, and checks it against
/// the same page loaded with the changes in it. Returns the document after
/// the read, before any other restyle.
FluffyDocument _readAfter(
  String html,
  Map<String, String> changes,
  String target,
) {
  final doc = layoutHtml(html, css: _css)
    ..pump(400, 600)
    ..markPainted()
    ..restyleSlice = _slice;
  final style = doc.arena.atoms.intern('style');
  for (final MapEntry(key: id, value: value) in changes.entries) {
    doc.arena.setAttribute(doc.byId(id), style, value);
  }
  doc.layoutFor(doc.byId(target));
  final read = doc.rect(target);
  var expected = html;
  for (final MapEntry(key: id, value: value) in changes.entries) {
    expected = expected.replaceFirst('id="$id"', 'id="$id" style="$value"');
  }
  final fresh = layoutHtml(expected, css: _css)..pump(400, 600);
  expect(read, fresh.rect(target), reason: 'the read of $target');
  return doc;
}

double _height(FluffyDocument doc, String id) =>
    doc.styles.styleOf(doc.byId(id)).pxOf(Prop.height);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a read in one pass:', () {
    setUp(() => _slice = null);
    _cases();
  });
  group('a read on a page a view lays out:', () {
    setUp(() => _slice = const Duration(milliseconds: 8));
    _cases();
  });
}

void _cases() {
  test('a geometry read of a block restyles what comes before it and what '
      'it holds, and leaves what follows it to the next frame', () {
    final doc = _readAfter(
      '<div id="before"></div><div id="target"><p id="inside">x</p></div>'
          '<div id="after"></div>',
      {'before': 'height:30px', 'inside': 'height:20px', 'after': 'height:7px'},
      'target',
    );
    expect(_height(doc, 'after'), isNot(7));
    expect(doc.arena.pipelineDirtyMask & DirtyFlags.style, isNot(0));
    doc.pump(400, 600);
    expect(_height(doc, 'after'), 7);
    expect(doc.rect('after'), [0, 50, 400, 7]);
  });

  test('a flex item is read after its later siblings are restyled', () {
    _readAfter(
      '<div style="display:flex;width:400px"><div id="target" '
          'style="flex:1">x</div><div id="later"></div></div>',
      {'later': 'width:300px'},
      'target',
    );
  });

  test('a box in a line is read after the rest of the line is restyled', () {
    _readAfter(
      '<p><span id="target" style="display:inline-block">x</span> '
          '<span id="later">y</span></p>',
      {'later': 'font-size:40px'},
      'target',
    );
  });

  test('a block in a box sized to its content is read after the rest of '
      'that box is restyled', () {
    _readAfter(
      '<div style="float:left"><div id="target">x</div>'
          '<div id="later"></div></div>',
      {'later': 'width:300px'},
      'target',
    );
  });

  test('a box placed against the bottom of its containing block is read '
      'after that block is restyled, and only that block', () {
    final doc = _readAfter(
      '<div style="position:relative"><div id="target" '
          'style="position:absolute;bottom:0">x</div><div id="later"></div></div>'
          '<div id="outside"></div>',
      {'later': 'height:500px', 'outside': 'height:9px'},
      'target',
    );
    expect(_height(doc, 'outside'), isNot(9));
  });

  test('a sticky box is read after its parent is restyled', () {
    _readAfter(
      '<div style="height:20px"></div><div><div id="target" '
          'style="position:sticky;top:0">x</div><div id="later"></div></div>',
      {'later': 'height:900px'},
      'target',
    );
  });

  test('a table cell is read after the rest of its table is restyled', () {
    _readAfter(
      '<table style="border-spacing:0;width:300px"><tr><td id="target">x</td>'
          '<td id="later">y</td></tr></table>',
      {'later': 'width:200px'},
      'target',
    );
  });

  test('a read leaves what is below a hidden or out-of-flow box before it '
      'to the next frame, and not what is below one that holds it', () {
    final doc = _readAfter(
      '<div style="position:absolute"><p id="menu">m</p></div>'
          '<div style="display:none"><p id="hidden">h</p></div>'
          '<div style="position:absolute"><div id="target">x</div>'
          '<p id="inside">i</p></div><div id="after"></div>',
      {
        'menu': 'height:31px',
        'hidden': 'height:32px',
        'inside': 'height:33px',
        'target': 'width:40px',
      },
      'target',
    );
    expect(_height(doc, 'menu'), isNot(31));
    expect(_height(doc, 'hidden'), isNot(32));
    expect(_height(doc, 'inside'), 33);
    doc.pump(400, 600);
    expect(_height(doc, 'menu'), 31);
    expect(_height(doc, 'hidden'), 32);
  });

  test('a computed style read restyles the element and its ancestors '
      'alone', () {
    final doc =
        layoutHtml(
            '<div id="before"><p id="deep">d</p></div>'
            '<div id="outer"><p id="target">t</p></div>',
            css: _css,
          )
          ..pump(400, 600)
          ..markPainted()
          ..restyleSlice = _slice;
    final style = doc.arena.atoms.intern('style');
    doc.arena
      ..setAttribute(doc.byId('deep'), style, 'height:9px')
      ..setAttribute(doc.byId('outer'), style, 'font-size:30px')
      ..setAttribute(doc.byId('target'), style, 'height:12px');
    doc.styleFor(doc.byId('target'));
    expect(_height(doc, 'target'), 12);
    expect(doc.styles.styleOf(doc.byId('target')).fontSize, 30);
    expect(_height(doc, 'deep'), isNot(9));
    doc.pump(400, 600);
    expect(_height(doc, 'deep'), 9);
    expect(doc.rect('deep'), [0, 0, 400, 9]);
  });

  test('a computed style read restyles as far as the element and lays out '
      'nothing', () {
    final doc =
        layoutHtml(
            '<div id="before"></div><div id="target"></div><div id="after"></div>',
            css: _css,
          )
          ..pump(400, 600)
          ..markPainted()
          ..restyleSlice = _slice;
    final style = doc.arena.atoms.intern('style');
    doc.arena
      ..setAttribute(doc.byId('target'), style, 'height:12px')
      ..setAttribute(doc.byId('after'), style, 'height:7px');
    final layoutBefore = doc.layoutMicros;
    doc.styleFor(doc.byId('target'));
    expect(_height(doc, 'target'), 12);
    expect(_height(doc, 'after'), isNot(7));
    expect(doc.layoutMicros, layoutBefore);
  });

  test('before the first paint a read restyles the whole page, which that '
      'paint restyles anyway', () {
    final doc = layoutHtml(
      '<div id="target"></div><div id="after"></div>',
      css: _css,
    )..pump(400, 600);
    doc.arena.setAttribute(
      doc.byId('after'),
      doc.arena.atoms.intern('style'),
      'height:7px',
    );
    doc.layoutFor(doc.byId('target'));
    expect(_height(doc, 'after'), 7);
  });
}
