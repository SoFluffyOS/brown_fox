import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

const _css = '.big { margin-left: 7px } ul > li.x { padding-left: 3px }';

/// Styles [html] in a document over [atoms] and [pool], as document views
/// over one atom table do, and returns the engine and the first element
/// with class [name].
(StyleEngine, int) _styled(
  AtomTable atoms,
  StylePool pool,
  String html,
  String name,
) {
  final arena = DocumentArena(atoms, capacity: 64);
  HtmlParser(arena).parse(StringSourceText(html));
  final engine = StyleEngine(arena, pool: pool, sharedAtoms: true)
    ..addAuthorSheet(_css)
    ..resolveAll();
  final atom = atoms.intern(name);
  for (var node = 0; node < arena.length; node++) {
    if (arena.isElement(node) && arena.hasClass(node, atom)) {
      return (engine, node);
    }
  }
  return (engine, -1);
}

void main() {
  test('engines over one atom table style each page as its own', () {
    final atoms = documentAtoms();
    final pool = StylePool();
    final (first, big) = _styled(atoms, pool, '<p class="big">a</p>', 'big');
    expect(first.styleOf(big).pxOf(Prop.marginLeft), 7);
    // A page with names the table has not seen grows it between the two.
    final (second, item) = _styled(
      atoms,
      pool,
      '<ul class="fresh-name"><li class="x other-new">b</li></ul>'
          '<p class="big">c</p>',
      'x',
    );
    expect(second.styleOf(item).pxOf(Prop.paddingLeft), 3);
    final (third, again) = _styled(atoms, pool, '<p class="big">d</p>', 'big');
    expect(third.styleOf(again).pxOf(Prop.marginLeft), 7);
    expect(identical(first.pool, third.pool), isTrue);
  });
}
