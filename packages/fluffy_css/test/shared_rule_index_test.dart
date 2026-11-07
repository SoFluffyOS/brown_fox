import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

const _page =
    '<div class="wide"><p class="lead">a</p><p>b</p></div>'
    '<section><p class="lead">c</p></section>';

/// A page loaded again, as each edit of a previewed file loads it, files
/// the same parsed sheets into its rule index: the index of the document
/// it replaced is taken as it is, and copied only where the new one must
/// change it.
void main() {
  // Text no other test parses, so the process's caches start without it.
  const sheet =
      '.wide .lead { margin-left: 3px } section p { margin-top: 2px } '
      '@media (min-width: 700px) { .lead { color: #f00 } } '
      'p:hover, .lead:focus { margin-right: 5px }';

  StyleEngine styled(double width) {
    final arena = DocumentArena(documentAtoms(), capacity: 64);
    HtmlParser(arena).parse(const StringSourceText(_page));
    return StyleEngine(arena, environment: MediaEnvironment(width: width))
      ..addAuthorSheet(sheet)
      ..resolveAll();
  }

  List<(double, double, int)> leads(StyleEngine engine) {
    final arena = engine.arena;
    return [
      for (var node = 0; node < arena.length; node++)
        if (arena.isElement(node) &&
            arena.atoms.resolve(arena.tagAtom[node]) == 'p')
          (
            engine.styleOf(node).pxOf(Prop.marginLeft),
            engine.styleOf(node).pxOf(Prop.marginTop),
            engine.styleOf(node).color,
          ),
    ];
  }

  const narrow = [
    (3.0, 16.0, 0xFF000000),
    (0.0, 16.0, 0xFF000000),
    (0.0, 2.0, 0xFF000000),
  ];
  const wide = [
    (3.0, 16.0, 0xFFFF0000),
    (0.0, 16.0, 0xFF000000),
    (0.0, 2.0, 0xFFFF0000),
  ];

  test('a document over the same sheets takes the index of one let go '
      'of', () {
    // The second document to parse the sheet takes a copy of the first's
    // with its own atoms, which the documents after it take as it is.
    styled(800).dispose();
    final made = IndexedRule.made;
    final first = styled(800);
    final filed = IndexedRule.made - made;
    expect(filed, greaterThan(0));
    expect(leads(first), wide);
    first.dispose();

    final hits = StyleEngine.sharedIndexHits;
    final again = IndexedRule.made;
    // In another environment, its media rule switches off in a copy.
    final second = styled(500);
    expect(StyleEngine.sharedIndexHits, hits + 1);
    expect(IndexedRule.made, again);
    expect(leads(second), narrow);
    // The kept index did not switch with it.
    final third = styled(800);
    expect(IndexedRule.made, again);
    expect(leads(third), wide);
    // Nor with one that changes its environment after taking it.
    third.applyEnvironment(const MediaEnvironment(width: 500));
    third.resolveAll();
    expect(leads(third), narrow);
    expect(leads(styled(800)), wide);
    expect(StyleEngine.sharedIndexHits, hits + 3);
    expect(
      StyleEngine.keptRules,
      lessThanOrEqualTo(StyleEngine.keptIndexRules),
    );
  });

  test('an index a rule was filed into after it was built is not kept', () {
    const extra = '.lead { padding-left: 1px }';
    StyleEngine alone(String css) {
      final arena = DocumentArena(documentAtoms(), capacity: 64);
      HtmlParser(arena).parse(const StringSourceText(_page));
      return StyleEngine(arena)
        ..addAuthorSheet(css)
        ..resolveAll();
    }

    // Both sheets parsed until documents take them as they are.
    for (final css in [sheet, extra, sheet, extra]) {
      alone(css).dispose();
    }
    final first = styled(800);
    first
      ..clearAuthorSheets()
      ..addAuthorSheet(sheet)
      ..addAuthorSheet(extra);
    // The added sheet is filed into the index in place.
    expect(first.keepIndex(), isTrue);
    first
      ..resolveDirty()
      ..dispose();
    final hits = StyleEngine.sharedIndexHits;
    final arena = DocumentArena(documentAtoms(), capacity: 64);
    HtmlParser(arena).parse(const StringSourceText(_page));
    StyleEngine(arena)
      ..addAuthorSheet(sheet)
      ..addAuthorSheet(extra)
      ..resolveAll();
    expect(StyleEngine.sharedIndexHits, hits);
  });

  test('what the engine let go of worked out for styling left for later '
      'is read by the next one, not filed again', () {
    // A long page whose bottom waits, over text no other test parses.
    const lazySheet =
        '.gone { display: none } .lift { margin-top: -4px } '
        '.tag::before { content: "*" } p { color: #00f }';
    final rows = [
      for (var index = 0; index < 400; index++)
        '<p class="${switch (index % 3) {
          0 => 'gone',
          1 => 'lift',
          _ => 'plain',
        }}">$index</p>',
    ].join();
    StyleEngine lazy() {
      final arena = DocumentArena(documentAtoms(), capacity: 2048);
      HtmlParser(arena).parse(StringSourceText('<body>$rows</body>'));
      return StyleEngine(arena)
        ..onDemandBudget = 50
        ..addAuthorSheet(lazySheet)
        ..resolveAll();
    }

    List<bool> waits(StyleEngine engine) => [
      for (var node = 0; node < engine.arena.length; node++)
        if (engine.arena.isElement(node)) engine.waitsUnstyled(node),
    ];

    lazy().dispose();
    final first = lazy();
    final expected = waits(first);
    expect(expected.where((wait) => wait), isNotEmpty);
    expect(first.stats.reachRules, greaterThan(0));
    first.dispose();
    final second = lazy();
    expect(second.stats.reachRules, 0);
    expect(waits(second), expected);
    second.dispose();
    // One that files a rule of its own does it in its own copy, not the
    // kept one.
    final added = lazy();
    expect(added.stats.reachRules, 0);
    added.addAuthorSheet('.plain { position: absolute }');
    expect(added.keepIndex(), isTrue);
    added.resolveDirty();
    final plain = [
      for (var node = 0; node < added.arena.length; node++)
        if (added.arena.isElement(node) &&
            added.arena.attribute(node, Atoms.classAttr) == 'plain')
          node,
    ];
    expect(added.waitsUnstyled(plain.last), isFalse);
    final third = lazy();
    expect(waits(third), expected);
  });
  test('the sets a change of class reads are read by the next engine over '
      'the same sheets, not again from every rule', () {
    // Text no other test parses.
    const classSheet =
        '.open .lead { margin-left: 7px } .shut p { margin-top: 1px }';
    StyleEngine open() {
      final arena = DocumentArena(documentAtoms(), capacity: 64);
      HtmlParser(arena).parse(const StringSourceText(_page));
      return StyleEngine(arena)
        ..addAuthorSheet(classSheet)
        ..resolveAll();
    }

    /// Sets the classes of the page's first div and restyles; answers
    /// each paragraph's left and top margins added up.
    List<double> margins(StyleEngine engine, String classes) {
      final arena = engine.arena;
      bool named(int node, String tag) =>
          arena.isElement(node) &&
          arena.atoms.resolve(arena.tagAtom[node]) == tag;
      var div = 0;
      while (!named(div, 'div')) {
        div++;
      }
      arena.setAttribute(div, Atoms.classAttr, classes);
      engine.resolveDirty();
      return [
        for (var node = 0; node < arena.length; node++)
          if (named(node, 'p'))
            engine.styleOf(node).pxOf(Prop.marginLeft) +
                engine.styleOf(node).pxOf(Prop.marginTop),
      ];
    }

    open().dispose();
    final first = open();
    final expected = margins(first, 'wide open');
    expect(first.invalidationRulesRead, greaterThan(0));
    first.dispose();
    final second = open();
    expect(margins(second, 'wide open'), expected);
    expect(second.invalidationRulesRead, 0);
    // One that reads a sheet of its own reads it into its own copy.
    second.addAuthorSheet('.shut .lead { margin-left: 9px }');
    second.resolveAll();
    expect(margins(second, 'shut'), [10.0, 1.0, 16.0]);
    expect(second.invalidationRulesRead, 1);
    second.dispose();
    final third = open();
    expect(margins(third, 'wide open'), expected);
    expect(third.invalidationRulesRead, 0);
  });
}
