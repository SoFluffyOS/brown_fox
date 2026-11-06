import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A resize across a media query's breakpoint restyles the elements the
/// rules that switched may match, by the tag, id or class their subjects
/// name, and what inherits from them, instead of every element: a split
/// pane dragged across a breakpoint restyled all of a large page.
void main() {
  const sheet =
      '.plain { padding: 4px } '
      '@media (min-width: 900px) { '
      '.wide { padding-left: 30px; font-size: 20px } '
      '#side { width: 300px } '
      'aside { border-left: 3px solid } '
      '.wide b { color: red } '
      '.box::before { content: "wide"; display: block } '
      '.wide + p { margin-top: 12px } } '
      '@media (max-width: 899px) { .narrow > .inner { padding-left: 7px } }';
  final cards = [
    for (var index = 0; index < 400; index++)
      '<div class="plain"><span>card $index <em>em</em></span></div>',
  ].join();
  const body =
      '<div id="wide" class="wide">big <b id="bold">text</b> '
      '<span id="em">x</span></div><p id="after">after</p>'
      '<div id="side">side</div><aside id="aside">a</aside>'
      '<div id="box" class="box"></div>'
      '<div class="narrow" id="narrow"><div id="inner" class="inner">i</div></div>';

  FluffyDocument load(double width) {
    final document = FluffyDocument(
      fonts: FontResolver(
        sansSerif: 'Ahem',
        monospace: 'Ahem',
        serif: 'Ahem',
      ),
    )..styles.styleOnDemand = false;
    document.loadString(
      '<html><head><style>$sheet</style></head>'
      '<body>$body$cards</body></html>',
    );
    document.pump(width, 600);
    return document;
  }

  test('a breakpoint crossed restyles what its rules name, not the page', () {
    final document = load(1000);
    final styled = document.styles.stats.nodesStyled;
    document.pump(800, 600);
    expect(document.styles.stats.nodesStyled - styled, lessThan(40));
    final back = document.styles.stats.nodesStyled;
    document.pump(1000, 600);
    expect(document.styles.stats.nodesStyled - back, lessThan(40));
  });

  for (final (from, to) in [(1000.0, 800.0), (800.0, 1000.0)]) {
    test(
      'styles and boxes after crossing $from to $to are a fresh page\'s',
      () {
        final document = load(from)..pump(to, 600);
        final fresh = load(to);
        final arena = document.arena;
        // Generated boxes a page made at one size stay, unused, after it.
        for (var node = 0; node < fresh.arena.length; node++) {
          if (!arena.isElement(node) || arena.isPseudo(node)) continue;
          expect(
            document.styles.styleOf(node),
            fresh.styles.styleOf(node),
            reason: 'style of node $node',
          );
          expect(
            document.layout.borderBoxInDocument(node),
            fresh.layout.borderBoxInDocument(node),
            reason:
                'box of node $node ${arena.atoms.resolve(arena.tagAtom[node])}',
          );
        }
      },
    );
  }

  test('a switched rule whose subject names nothing restyles everything', () {
    final document = FluffyDocument(
      fonts: FontResolver(
        sansSerif: 'Ahem',
        monospace: 'Ahem',
        serif: 'Ahem',
      ),
    )..styles.styleOnDemand = false;
    document.loadString(
      '<html><head><style>@media (min-width: 900px) { * { padding: 1px } }'
      '</style></head><body><p id="first">x</p>$cards</body></html>',
    );
    document.pump(1000, 600);
    final top = document.rect('first');
    document.pump(800, 600);
    expect(document.rect('first'), isNot(top));
  });
}
