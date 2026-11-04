import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

// An absolutely positioned box is made a block, and remembers whether it was
// inline-level before: Chrome keeps such a box on the line it is met on.
void main() {
  int byTag(DocumentArena arena, String tag) {
    final atom = arena.atoms.intern(tag);
    for (var node = 0; node < arena.length; node++) {
      if (arena.isElement(node) && arena.tagAtom[node] == atom) return node;
    }
    return -1;
  }

  ComputedStyle styleOf(String html, String tag) {
    final arena = DocumentArena(AtomTable());
    HtmlParser(arena).parse(StringSourceText(html));
    final engine = StyleEngine(arena)
      ..styleOnDemand = false
      ..resolveAll();
    return engine.styleOf(byTag(arena, tag));
  }

  test('an inline box taken out of flow is a block that was inline', () {
    final style = styleOf(
      '<p>a<span style="position:absolute">x</span></p>',
      'span',
    );
    expect(style.display, Kw.block);
    expect(style.numberOf(Prop.inlineOrigin), 1);
  });

  test('an inline-block taken out of flow was inline too', () {
    final style = styleOf(
      '<p>a<b style="position:fixed;display:inline-block">x</b></p>',
      'b',
    );
    expect(style.numberOf(Prop.inlineOrigin), 1);
  });

  test('a block or a float was never inline', () {
    expect(
      styleOf(
        '<p>a<div style="position:absolute">x</div></p>',
        'div',
      ).numberOf(Prop.inlineOrigin),
      0,
    );
    expect(
      styleOf(
        '<p>a<span style="float:left">x</span></p>',
        'span',
      ).numberOf(Prop.inlineOrigin),
      0,
    );
  });

  test('pages cannot write it', () {
    final parser = DeclarationParser(AtomTable());
    expect(parser.expand('-internal-inline-origin', '1'), isNull);
  });
}
