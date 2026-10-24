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
}
