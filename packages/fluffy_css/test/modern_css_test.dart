import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

int colorOf(String html, String css, {String id = 't'}) =>
    StyledDocument(html, extraCss: css).styleOfId(id).color;

double widthOf(String html, String css, {String id = 't'}) =>
    StyledDocument(html, extraCss: css).styleOfId(id).pxOf(Prop.width);

void main() {
  group('@property', () {
    const registered =
        '@property --w { syntax: "*"; inherits: false; initial-value: 10px }';

    test('a variable nobody sets reads the initial value', () {
      expect(
        widthOf('<p id="t">x</p>', '$registered p { width: var(--w) }'),
        10,
      );
    });

    test('a value that does not inherit stays on the element that set it', () {
      const html = '<div class="p"><span id="t">x</span></div>';
      const css =
          '$registered .p { --w: 20px; display: block; width: var(--w) } '
          'span { display: block; width: var(--w) }';
      final doc = StyledDocument(html, extraCss: css);
      expect(doc.styleOfId('t').pxOf(Prop.width), 10);
    });

    test('a registered property that inherits passes its value down', () {
      const html = '<div class="p"><span id="t">x</span></div>';
      const css =
          '@property --w { syntax: "*"; inherits: true; initial-value: 10px } '
          '.p { --w: 20px } span { display: block; width: var(--w) }';
      expect(widthOf(html, css), 20);
    });
  });

  group('nesting', () {
    const page = '<div class="a"><span class="b" id="t">x</span></div>';

    test('& stands for the parent, a bare selector is a descendant', () {
      expect(
        colorOf(page, '.a { color: #111111; & .b { color: #222222 } }'),
        0xFF222222,
      );
      expect(colorOf(page, '.a { .b { color: #333333 } }'), 0xFF333333);
      expect(colorOf(page, '.a { > .b { color: #444444 } }'), 0xFF444444);
    });

    test('compound & and pseudo-classes', () {
      final doc = StyledDocument(
        '<p class="x y" id="t">x</p>',
        extraCss: '.x { &.y { color: #555555 } }',
      );
      expect(doc.styleOfId('t').color, 0xFF555555);
    });

    test('parent declarations still apply, with lists on both sides', () {
      const html =
          '<div class="a"><i class="c" id="t">x</i></div><div class="b"></div>';
      expect(
        colorOf(html, '.a, .b { color: #666666; .c, .d { width: 9px } }'),
        0xFF666666,
      );
      expect(
        widthOf(html, '.a, .b { .c, .d { width: 9px; display: block } }'),
        9,
      );
    });

    test('nested media queries restyle the parent', () {
      expect(
        colorOf(
          '<p class="m" id="t">x</p>',
          '.m { color: #111111; @media (min-width: 100px) { color: #777777 } }',
        ),
        0xFF777777,
      );
    });

    test('nesting goes several levels deep', () {
      expect(
        colorOf(
          '<div class="a"><div class="b"><p class="c" id="t">x</p></div></div>',
          '.a { .b { .c { color: #888888 } } }',
        ),
        0xFF888888,
      );
    });
  });

  group('@layer', () {
    const page = '<p id="t">x</p>';

    test('unlayered rules beat layered ones whatever the order', () {
      expect(
        colorOf(
          page,
          '#t { color: #111111 } @layer base { #t { color: #222222 } }',
        ),
        0xFF111111,
      );
    });

    test('a later layer beats an earlier one, as declared', () {
      expect(
        colorOf(
          page,
          '@layer a, b; @layer b { #t { color: #bbbbbb } } @layer a { #t { color: #aaaaaa } }',
        ),
        0xFFBBBBBB,
      );
    });

    test('layers order across stylesheets', () {
      final doc = StyledDocument(
        page,
        extraCss:
            '@layer theme, utilities; @layer utilities { #t { width: 5px } } @layer theme { #t { width: 9px } }',
      );
      expect(doc.styleOfId('t').pxOf(Prop.width), 5);
    });

    test('specificity decides inside one layer', () {
      expect(
        colorOf(
          page,
          '@layer x { p { color: #111111 } #t { color: #222222 } }',
        ),
        0xFF222222,
      );
    });
  });

  group('text-wrap', () {
    int whiteSpaceOf(String css) => StyledDocument(
      '<p id="t">x</p>',
      extraCss: css,
    ).styleOfId('t').whiteSpace;

    test('turns wrapping off and on as white-space does', () {
      expect(whiteSpaceOf('#t { text-wrap: nowrap }'), Kw.nowrap);
      expect(
        whiteSpaceOf('#t { white-space: nowrap; text-wrap: wrap }'),
        Kw.normal,
      );
      expect(
        whiteSpaceOf('#t { white-space: pre; text-wrap: wrap }'),
        Kw.preWrap,
      );
      expect(
        whiteSpaceOf('#t { white-space: pre-wrap; text-wrap-mode: nowrap }'),
        Kw.pre,
      );
      expect(
        whiteSpaceOf('#t { text-wrap: nowrap; white-space: normal }'),
        Kw.normal,
      );
      expect(whiteSpaceOf('#t { text-wrap: balance }'), Kw.normal);
      expect(
        whiteSpaceOf('#t { white-space: nowrap; text-wrap: balance }'),
        Kw.normal,
      );
      expect(whiteSpaceOf('#t { text-wrap: banana }'), Kw.normal);
    });

    test('balance is inherited and set alone or with the mode', () {
      final doc = StyledDocument(
        '<div id="a"><p id="t">x</p></div><p id="b">y</p><p id="c">z</p>',
        extraCss:
            '#a { text-wrap: balance } #b { text-wrap: nowrap balance } '
            '#c { text-wrap-style: pretty }',
      );
      expect(doc.styleOfId('t').balancesLines, isTrue);
      expect(doc.styleOfId('b').balancesLines, isTrue);
      expect(doc.styleOfId('b').whiteSpace, Kw.nowrap);
      expect(doc.styleOfId('c').balancesLines, isFalse);
    });
  });

  group('@supports', () {
    const page = '<p id="t">x</p>';

    test('known properties are supported, unknown ones are not', () {
      expect(
        widthOf(page, '@supports (display: grid) { #t { width: 7px } }'),
        7,
      );
      expect(
        widthOf(page, '@supports (no-such-property: 1) { #t { width: 7px } }'),
        0,
      );
    });

    test('font-variation-settings is supported and checked', () {
      expect(
        widthOf(
          page,
          '@supports (font-variation-settings: normal) { #t { width: 7px } }',
        ),
        7,
      );
      expect(
        widthOf(
          page,
          '@supports not (font-variation-settings: normal) { #t { width: 7px } }',
        ),
        0,
      );
      final doc = StyledDocument(
        '<div id="a"><p id="t">x</p></div><p id="b">y</p>',
        extraCss:
            "#a { font-variation-settings: 'wght' 450, \"opsz\" 32 } "
            '#b { font-variation-settings: wght 450 }',
      );
      final inherited = doc.styleOfId('t').rawAtom(Prop.fontVariationSettings);
      expect(doc.arena.atoms.resolve(inherited), "'wght' 450, \"opsz\" 32");
      expect(doc.styleOfId('b').rawAtom(Prop.fontVariationSettings), -1);
    });

    test('not, and, or and nested conditions', () {
      expect(
        widthOf(page, '@supports not (no-such: 1) { #t { width: 3px } }'),
        3,
      );
      expect(
        widthOf(
          page,
          '@supports (display: grid) and (not (no-such: 1)) { #t { width: 4px } }',
        ),
        4,
      );
      expect(
        widthOf(
          page,
          '@supports (no-such: 1) or (display: flex) { #t { width: 6px } }',
        ),
        6,
      );
      expect(
        widthOf(
          page,
          '@supports (display: grid) and (no-such: 1) { #t { width: 8px } }',
        ),
        0,
      );
    });
  });

  group('@container', () {
    test('a query without a container around the element holds nowhere', () {
      expect(
        widthOf(
          '<p id="t">x</p>',
          '@container (min-width: 100px) { #t { width: 7px } }',
        ),
        0,
      );
    });

    test('before layout the viewport stands in for the container', () {
      const page = '<div class="c"><p id="t">x</p></div>';
      const base = '.c { container-type: inline-size } ';
      expect(
        widthOf(
          page,
          '$base@container (min-width: 100px) { #t { width: 7px } }',
        ),
        7,
      );
      expect(
        widthOf(
          page,
          '$base@container card (min-width: 99999px) { #t { width: 7px } }',
        ),
        0,
      );
    });
  });
}
