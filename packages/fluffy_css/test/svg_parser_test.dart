import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_css/src/grammar/grammar.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

void main() {
  group('DeclarationParser.svg', () {
    final atoms = AtomTable();
    final page = DeclarationParser(atoms);
    final svg = DeclarationParser.svg(atoms);

    String? written(
      DeclarationParser parser,
      String name,
      String value,
    ) => parser
        .expand(name, value)
        ?.map((longhand) {
          final value = longhand.value;
          return '${longhand.prop}=${value.kind}:${value.number}:${value.px}';
        })
        .join(' ');

    test('reads what SVG drawing and text read as the page parser does', () {
      const declarations = {
        'fill': 'url(#paint) red',
        'stroke-width': 'calc(1px + 2px)',
        'font': 'italic bold 12px/1.5 serif',
        'font-variant': 'small-caps',
        'text-decoration': 'underline wavy red',
        'background': 'url(a.png) red',
        'mask': 'url(#mask)',
        'white-space': 'pre',
        'text-wrap': 'nowrap',
        'transform': 'rotate(10deg)',
        'filter': 'blur(2px)',
        'display': 'inline flow-root',
        'width': '10px',
      };
      for (final MapEntry(:key, :value) in declarations.entries) {
        final ours = written(svg, key, value);
        expect(ours, isNotNull, reason: key);
        expect(ours, written(page, key, value), reason: key);
      }
    });

    test('leaves out what only box layout, scrolling and animation read', () {
      const declarations = {
        'margin': '1px 2px',
        'border': '1px solid red',
        'grid': 'auto / 1fr',
        'flex': '1',
        'animation': 'spin 1s',
        'list-style': 'square inside',
        'overflow': 'hidden',
        'background-position-x': 'left 10px',
        'align-items': 'safe center',
        'border-top-left-radius': '4px',
        'touch-action': 'pan-x',
      };
      for (final MapEntry(:key, :value) in declarations.entries) {
        expect(written(page, key, value), isNotNull, reason: key);
        expect(written(svg, key, value), isNull, reason: key);
      }
    });

    test('@supports takes what it leaves out as supported', () {
      expect(svg.supports('margin', '1px'), isTrue);
      expect(svg.supports('gap', '1px'), isTrue);
      expect(svg.supports('fill', 'red'), isTrue);
      expect(svg.supports('fill', '12 q'), isFalse);
      expect(svg.supports('no-such-property', '1px'), isFalse);
      expect(svg.supports('all', 'red'), isFalse);
      expect(page.supports('margin', 'nonsense'), isFalse);
    });
  });

  test('StyleSheetParser.svg keeps the rules and @property, and skips the '
      'at-rules only pages read', () {
    const css = '''
      @import url(other.css);
      @keyframes spin { to { transform: rotate(1turn) } }
      @font-face { font-family: F; src: url(f.woff2) }
      @font-feature-values F { @swash { fancy: 1 } }
      @position-try --below { top: anchor(bottom) }
      @property --size { syntax: '<length>'; inherits: false; initial-value: 2px }
      @supports (display: grid) and (gap: 1px) { rect { fill: red } }
      circle { fill: blue; margin: 1px }
    ''';
    final page = StyleSheetParser(AtomTable()).parse(css);
    final svg = StyleSheetParser.svg(AtomTable()).parse(css);
    expect(page.keyframes, isNotEmpty);
    expect(page.fontFaces, isNotEmpty);
    expect(page.imports, isNotEmpty);
    expect(svg.keyframes, isEmpty);
    expect(svg.fontFaces, isEmpty);
    expect(svg.fontFeatureValues, isEmpty);
    expect(svg.positionTry, isEmpty);
    expect(svg.imports, isEmpty);
    expect(svg.propertyRules.single.name, '--size');
    expect(svg.rules, hasLength(2));
    // `margin` is left out; `fill` stays.
    expect(svg.rules.last.block.declarations, hasLength(1));
    expect(page.rules.last.block.declarations, hasLength(5));
  });

  group('an SVG engine', () {
    (DocumentArena, StyleEngine) styled(String source) {
      final arena = DocumentArena(svgDocumentAtoms());
      HtmlParser(arena).parse(StringSourceText(source));
      final engine = StyleEngine.svg(arena)..resolveAll();
      return (arena, engine);
    }

    test('is styled by the SVG user-agent sheet', () {
      final (arena, engine) = styled(
        '<svg><style id="s">a{}</style><title id="t">T</title>'
        '<a id="a" href="#x"><text>link</text></a>'
        '<g id="g" hidden></g><p id="p"></p></svg>',
      );
      int byId(String id) => arena.elementById(arena.atoms.intern(id));
      expect(engine.styleOf(byId('s')).isDisplayNone, isTrue);
      expect(engine.styleOf(byId('t')).isDisplayNone, isTrue);
      expect(engine.styleOf(byId('g')).isDisplayNone, isTrue);
      // `svg a:link` keeps the colour and draws no underline.
      final link = engine.styleOf(byId('a'));
      expect(link.numberOf(Prop.textDecorationLine), 0);
      // No page rule reaches an element of an SVG document.
      expect(engine.styleOf(byId('p')).display, Kw.inline);
    });

    test('takes no hints from old HTML attributes, and those of SVG', () {
      final (arena, engine) = styled(
        '<svg><font id="f" color="red"><rect id="r" fill="lime"/></font>'
        '</svg>',
      );
      int byId(String id) => arena.elementById(arena.atoms.intern(id));
      final font = engine.styleOf(byId('f'));
      expect(font.color, isNot(0xFFFF0000));
      final rect = engine.styleOf(byId('r'));
      expect(rect.kindOf(Prop.fill), ValueKind.color);
      expect(rect.numberOf(Prop.fill), 0xFF00FF00);
    });
  });

  test('the definitions an SVG document checks name only one another', () {
    expect(PropertyChecks.drawing.verifyDefinitions(), isEmpty);
    expect(PropertyChecks.drawing.covers('fill'), isTrue);
    expect(PropertyChecks.drawing.covers('grid-template-areas'), isFalse);
    expect(
      PropertyChecks.drawing.accepts('filter', 'blur(2px) nonsense'),
      isFalse,
    );
    expect(PropertyChecks.all.accepts('filter', 'blur(2px) nonsense'), isFalse);
    expect(PropertyChecks.drawing.accepts('mask', 'url(#m) luminance'), isTrue);
  });
}
