import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

const _page =
    '<div><p align="center">a</p><p>b</p></div>'
    '<section><p>c</p></section>';

StyleEngine _styled(
  AtomTable atoms,
  StylePool pool, {
  bool share = true,
  String? sheet,
}) {
  final arena = DocumentArena(atoms, capacity: 64);
  HtmlParser(arena).parse(const StringSourceText(_page));
  final engine = StyleEngine(arena, pool: pool, sharedAtoms: true)
    ..sharesStylesAcrossDocuments = share;
  if (sheet != null) engine.addAuthorSheet(sheet);
  return engine..resolveAll();
}

List<int> _styles(StyleEngine engine) => [
  for (var node = 0; node < engine.arena.length; node++)
    if (engine.arena.isElement(node)) engine.arena.styleId[node],
];

void main() {
  test('documents over one atom table and pool with only the user-agent '
      'sheets share the styles worked out for one another', () {
    final atoms = documentAtoms();
    final pool = StylePool();
    final first = _styled(atoms, pool);
    final second = _styled(atoms, pool);
    final elements = _styles(second).length;
    // Every element but the root found its style among those the first
    // one worked out.
    expect(second.stats.styleShares, elements - 1);
    expect(_styles(second), _styles(first));
    // Without the sharing, it works them out as the first one did.
    final apart = _styled(atoms, pool, share: false);
    expect(apart.stats.styleShares, first.stats.styleShares);
    expect(_styles(apart), _styles(first));
  });

  test('a document with a sheet of its own keeps its styles to itself', () {
    final atoms = documentAtoms();
    final pool = StylePool();
    final plain = _styled(atoms, pool);
    final sheeted = _styled(atoms, pool, sheet: 'p { margin-left: 3px }');
    expect(sheeted.stats.styleShares, plain.stats.styleShares);
    final paragraph = [
      for (var node = 0; node < sheeted.arena.length; node++)
        if (sheeted.arena.isElement(node) &&
            sheeted.arena.atoms.resolve(sheeted.arena.tagAtom[node]) == 'p')
          node,
    ].first;
    expect(sheeted.styleOf(paragraph).pxOf(Prop.marginLeft), 3);
    final again = _styled(atoms, pool);
    expect(_styles(again), _styles(plain));
  });
}
