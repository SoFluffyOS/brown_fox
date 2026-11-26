import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

const _picture = '''
<svg id="root" viewBox="0 0 100 100" fill="navy">
  <style>
    .card { fill: url(#bg); stroke: #334; stroke-width: calc(1px + 1px); }
    g > .dot:not(.off), #dot:hover { fill: var(--dot, gold); opacity: .5; }
    @media (min-width: 10px) { text { font: bold 18px sans-serif; } }
    rect::before { content: 'x'; }
    circle:enabled, circle:checked, circle:valid { stroke: red; }
    circle:read-only { stroke-dasharray: 2 1; }
    ol { counter-reset: n; }
  </style>
  <defs><linearGradient id="bg"><stop offset="0" stop-color="red"/></linearGradient></defs>
  <rect id="card" class="card" x="5" y="5" width="90" height="40" rx="4"/>
  <g style="--dot: teal"><circle id="dot" class="dot" cx="50" cy="70" r="9"/></g>
  <text id="label" x="10" y="30" font-size="12">Styled</text>
</svg>
''';

/// The picture parsed into an arena of [atoms], styled by [make].
(DocumentArena, StyleEngine) _styled(
  AtomTable atoms,
  StyleEngine Function(DocumentArena arena) make,
) {
  final arena = DocumentArena(atoms);
  final result = HtmlParser(arena).parse(const StringSourceText(_picture));
  final engine = make(arena);
  for (final node in result.styleNodes) {
    engine.addAuthorSheet(arena.textContent(node));
  }
  engine.resolveAll();
  return (arena, engine);
}

void main() {
  test('an SVG engine styles an SVG document as the HTML engine does, '
      'less the box layout shorthands its parser leaves out and the borders '
      'only boxes read', () {
    final atoms = AtomTable();
    final (htmlArena, html) = _styled(atoms, StyleEngine.new);
    final (svgArena, svg) = _styled(atoms, StyleEngine.svg);
    // The HTML engine's generated boxes come after the parsed nodes.
    expect(htmlArena.length, greaterThanOrEqualTo(svgArena.length));
    final root = svgArena.elementById(atoms.intern('root'));
    // `svg:not(:root) { overflow: hidden }` of the page sheet, a shorthand;
    // and the borders, which the SVG engine leaves as cascaded: no border
    // of a style of none taken to no width, no colour of `currentcolor`
    // worked out.
    const leftOut = {
      Prop.overflowX,
      Prop.overflowY,
      Prop.borderTopWidth,
      Prop.borderRightWidth,
      Prop.borderBottomWidth,
      Prop.borderLeftWidth,
      Prop.borderTopColor,
      Prop.borderRightColor,
      Prop.borderBottomColor,
      Prop.borderLeftColor,
    };
    var elements = 0;
    for (var node = root; node < svgArena.length; node++) {
      if (!svgArena.isElement(node)) continue;
      elements++;
      for (var prop = 0; prop < Prop.count; prop++) {
        if (leftOut.contains(prop)) continue;
        final (ours, theirs) = (svg.styleOf(node), html.styleOf(node));
        final reason = 'node $node, ${PropertyTable.infos[prop].name}';
        expect(ours.kindOf(prop), theirs.kindOf(prop), reason: reason);
        expect(ours.numberOf(prop), theirs.numberOf(prop), reason: reason);
        expect(ours.pxOf(prop), theirs.pxOf(prop), reason: reason);
      }
    }
    expect(elements, greaterThan(8));
    final dot = svgArena.elementById(atoms.intern('dot'));
    expect(svg.styleOf(dot).numberOf(Prop.opacity), 0.5);
  });

  test('an SVG engine makes no generated boxes', () {
    final (arena, _) = _styled(AtomTable(), StyleEngine.svg);
    final card = arena.elementById(arena.atoms.intern('card'));
    expect(arena.pseudoOf(card, before: true), DocumentArena.noNode);
  });

  test('the pseudo-classes of forms match no element of an SVG document, '
      'as for the HTML matcher, and :read-only matches them all', () {
    final atoms = AtomTable();
    final arena = DocumentArena(atoms);
    HtmlParser(arena).parse(const StringSourceText(_picture));
    final dot = arena.elementById(atoms.intern('dot'));
    final selectors = StyleSheetParser(atoms)
        .parse(
          ':enabled, :disabled, :checked, :required, :optional, '
          ':placeholder-shown, :valid, :invalid, :in-range, :out-of-range, '
          ':default, :indeterminate, :user-valid, :user-invalid, '
          ':read-only, :read-write {}',
        )
        .rules
        .map((rule) => rule.selector)
        .toList();
    expect(selectors, hasLength(16));
    final html = SelectorMatcher(arena);
    final svg = SelectorMatcher.svg(arena);
    for (final selector in selectors) {
      expect(svg.matches(selector, dot), html.matches(selector, dot));
    }
    expect(
      [for (final selector in selectors) svg.matches(selector, dot)],
      [...List.filled(14, false), true, false],
    );
  });

  test('an SVG element with a popover or disabled attribute is styled as '
      'any other, as Chrome styles it: those rules are for HTML alone', () {
    final atoms = AtomTable();
    final arena = DocumentArena(atoms);
    HtmlParser(arena).parse(
      const StringSourceText(
        '<svg id="root" color="navy"><g id="pop" popover><rect id="off" '
        'disabled width="4" height="4" fill="currentColor"/></g></svg>',
      ),
    );
    final engine = StyleEngine.svg(arena)..resolveAll();
    final root = engine.styleOf(arena.elementById(atoms.intern('root')));
    final pop = engine.styleOf(arena.elementById(atoms.intern('pop')));
    final off = engine.styleOf(arena.elementById(atoms.intern('off')));
    expect(pop.keywordOf(Prop.display), isNot(Kw.none));
    expect(pop.keywordOf(Prop.position), Kw.staticPosition);
    expect(off.color, root.color);
  });
}
