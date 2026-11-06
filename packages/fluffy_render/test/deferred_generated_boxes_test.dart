import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// Elements left unstyled below the view get the generated boxes their
/// rules give them; a rule that needs an ancestor's name is ruled out for
/// elements with no such ancestor before it is matched, with the boxes of
/// a page styled all at once.
void main() {
  const sheet =
      '.hlist li::after { content: " / " } '
      '.nav .menu > a::before { content: ">" } '
      'ul ul li::before { content: "-" } '
      '#main p span::after { content: "!" }';
  final rows = [
    for (var index = 0; index < 900; index++)
      switch (index % 4) {
        0 => '<ul class="hlist"><li>a $index</li><li>b</li></ul>',
        1 => '<ul><li>plain $index<ul><li>nested</li></ul></li></ul>',
        2 => '<div class="nav"><p class="menu"><a href="#">x</a></p></div>',
        _ => '<p><span>outside $index</span></p>',
      },
  ].join();
  final html =
      '<html><head><style>$sheet</style></head><body>'
      '<div id="main"><p><span>in main</span></p></div>$rows</body></html>';

  List<(int, bool)> boxes(FluffyDocument document) {
    final arena = document.arena;
    return [
      for (var node = 0; node < arena.length; node++)
        if (arena.isElement(node) && !arena.isPseudo(node))
          for (final before in [true, false])
            (
              node,
              arena.pseudoOf(node, before: before) != DocumentArena.noNode,
            ),
    ];
  }

  FluffyDocument load({required bool onDemand}) {
    final document = FluffyDocument(
      fonts: FontResolver(
        sansSerif: 'Ahem',
        monospace: 'Ahem',
        serif: 'Ahem',
      ),
    )..styles.styleOnDemand = onDemand;
    document.loadString(html);
    document.pump(800, 600, visibleBottom: 600);
    return document;
  }

  test('deferred elements get the boxes a full styling gives them', () {
    final lazy = load(onDemand: true);
    final eager = load(onDemand: false);
    expect(
      lazy.styles.stats.nodesStyled,
      lessThan(eager.styles.stats.nodesStyled),
    );
    final made = boxes(lazy).where((entry) => entry.$2).length;
    expect(made, greaterThan(900));
    expect(boxes(lazy), boxes(eager));
  });
}
