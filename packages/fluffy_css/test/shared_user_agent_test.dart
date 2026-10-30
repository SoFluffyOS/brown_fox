import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

const _html =
    '<!doctype html><html><body><h1 id="h">t</h1><ul><li id="li">x</li></ul>'
    '<a href="#" id="a">l</a><table><tr><td id="td">c</td></tr></table>'
    '<pre id="pre">p</pre></body></html>';

List<Object?> _styles(AtomTable atoms) {
  final arena = DocumentArena(atoms);
  HtmlParser(arena).parse(const StringSourceText(_html));
  final engine = StyleEngine(arena)..resolveAll();
  return [
    for (final id in ['h', 'li', 'a', 'td', 'pre'])
      () {
        final style = engine.styleOf(arena.elementById(arena.atoms.intern(id)));
        return (
          style.pxOf(Prop.fontSize),
          style.pxOf(Prop.marginTop),
          style.pxOf(Prop.paddingLeft),
          style.color,
        );
      }(),
  ];
}

void main() {
  test('documents on the shared user-agent sheet style like any other', () {
    final own = _styles(AtomTable());
    final shared = _styles(documentAtoms());
    expect(shared, own);
  });

  test('a table copied before the sheet was parsed still styles', () {
    final early = AtomTable.fromShared();
    documentAtoms();
    expect(_styles(early), _styles(AtomTable()));
  });

  test('author sheets add to the shared one without changing it', () {
    String color(String css) {
      final arena = DocumentArena(documentAtoms());
      HtmlParser(
        arena,
      ).parse(const StringSourceText('<a id="a" href="#">x</a>'));
      final engine = StyleEngine(arena)..addAuthorSheet(css);
      engine.resolveAll();
      final style = engine.styleOf(arena.elementById(arena.atoms.intern('a')));
      return style.color.toRadixString(16);
    }

    expect(color('a { color: #ff0000 }'), 'ffff0000');
    expect(color(''), 'ff0000ee');
  });

  test('creating a document needs no parse of the sheet', () {
    documentAtoms();
    final watch = Stopwatch()..start();
    for (var run = 0; run < 200; run++) {
      StyleEngine(DocumentArena(documentAtoms()));
    }
    // Parsing it each time costs over a millisecond.
    expect(watch.elapsedMicroseconds / 200, lessThan(900));
  });

  test('a document files only its own rules: the user-agent ones come from '
      'an index built once for every document', () {
    StyleEngine document(String css) {
      final arena = DocumentArena(documentAtoms());
      HtmlParser(arena).parse(
        const StringSourceText(
          '<p id="p">x</p><button id="b" disabled>b</button>',
        ),
      );
      return StyleEngine(arena)
        ..addAuthorSheet(css)
        ..resolveAll();
    }

    document('p { color: red }');
    final before = IndexedRule.made;
    final engine = document('p { color: blue } b { margin: 1px }');
    // Filing the user-agent sheet again made a few hundred.
    expect(IndexedRule.made - before, lessThan(10));
    final arena = engine.arena;
    final p = engine.styleOf(arena.elementById(arena.atoms.intern('p')));
    expect(p.color, 0xff0000ff);
    expect(p.pxOf(Prop.marginTop), 16);
  });

  test('documents sharing the user-agent index match its rules filed under '
      'several tags each on their own', () {
    const html =
        '<button id="b" disabled>b</button><input id="i" disabled>'
        '<select id="s" disabled></select>';
    (StyleEngine, DocumentArena) open() {
      final arena = DocumentArena(documentAtoms());
      HtmlParser(arena).parse(const StringSourceText(html));
      return (StyleEngine(arena), arena);
    }

    List<int> colors(StyleEngine engine, DocumentArena arena) => [
      for (final id in ['b', 'i', 's'])
        engine.styleOf(arena.elementById(arena.atoms.intern(id))).color,
    ];

    final (first, firstArena) = open();
    final (second, secondArena) = open();
    // Turn about, so each match of one runs between the other's.
    first.resolveAll();
    second.resolveAll();
    first
      ..addAuthorSheet('p { color: red }')
      ..resolveAll();
    second.resolveAll();
    final ownArena = DocumentArena(AtomTable());
    HtmlParser(ownArena).parse(const StringSourceText(html));
    final own = StyleEngine(ownArena)..resolveAll();
    expect(colors(first, firstArena), colors(own, ownArena));
    expect(colors(second, secondArena), colors(own, ownArena));
  });
}
