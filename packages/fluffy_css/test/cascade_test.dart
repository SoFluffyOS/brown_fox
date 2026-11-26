import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  group('user agent defaults', () {
    test('block, inline and hidden elements', () {
      final doc = StyledDocument(
        '<title>t</title><div id="d">x</div><span id="s">y</span><ul><li id="li">z</li></ul>'
        '<script>1</script>',
      );
      expect(doc.styleOfId('d').display, Kw.block);
      expect(doc.styleOfId('s').display, Kw.inline);
      expect(doc.styleOfId('li').display, Kw.listItem);
      expect(doc.styleOf(doc.byTag('title')).isDisplayNone, isTrue);
      expect(doc.styleOf(doc.byTag('script')).isDisplayNone, isTrue);
    });

    test('a popover is not shown until it opens, as Chrome has it', () {
      final doc = StyledDocument(
        '<div id="tip" popover="manual">7 contributions</div>'
        '<dialog id="d" open popover>x</dialog>'
        '<div id="authored" popover style="display:block">y</div>',
      );
      expect(doc.styleOfId('tip').isDisplayNone, isTrue);
      expect(doc.styleOfId('d').isDisplayNone, isFalse);
      expect(doc.styleOfId('authored').display, Kw.block);
    });

    test('flex and grid items are blockified', () {
      final doc = StyledDocument(
        '<div style="display:flex"><span id="s">a</span>'
        '<b id="f" style="display:inline-flex">b</b></div>'
        '<div style="display:inline-grid"><i id="g" '
        'style="display:inline-grid">c</i><em id="c" '
        'style="display:contents">d</em></div>'
        '<p><span id="plain">e</span></p>',
      );
      expect(doc.styleOfId('s').display, Kw.block);
      expect(doc.styleOfId('f').display, Kw.flex);
      expect(doc.styleOfId('g').display, Kw.grid);
      expect(doc.styleOfId('c').display, Kw.contents);
      expect(doc.styleOfId('plain').display, Kw.inline);
    });

    test('body margin, headings and paragraphs', () {
      final doc = StyledDocument('<h1 id="h">T</h1><p id="p">x</p>');
      final body = doc.styleOf(doc.byTag('body'));
      expect(body.pxOf(Prop.marginTop), 8);
      final h1 = doc.styleOfId('h');
      expect(h1.fontSize, 32);
      expect(h1.fontWeight, 700);
      expect(h1.pxOf(Prop.marginTop), closeTo(21.44, 1e-6));
      expect(doc.styleOfId('p').pxOf(Prop.marginBottom), 16);
    });

    test('links are blue and underlined, bold and italic apply', () {
      final doc = StyledDocument(
        '<a id="a" href="/x">l</a><b id="b">b</b><i id="i">i</i><a id="n">no href</a>',
      );
      expect(doc.styleOfId('a').color, 0xFF0000EE);
      expect(doc.styleOfId('a').decorationLine, DecorationLine.underline);
      expect(doc.styleOfId('n').decorationLine, 0);
      expect(doc.styleOfId('b').fontWeight, 700);
      expect(doc.styleOfId('i').isItalic, isTrue);
    });

    test('b and strong are a step bolder than the text around, as Chrome '
        'sets them', () {
      final doc = StyledDocument(
        '<p style="font-weight:300"><b id="l">l</b></p>'
        '<p><strong id="s">s<b id="n">n</b></strong></p>',
      );
      expect(doc.styleOfId('l').fontWeight, 400);
      expect(doc.styleOfId('s').fontWeight, 700);
      expect(doc.styleOfId('n').fontWeight, 900);
    });
  });

  group('custom property scopes', () {
    test('a value set again on every element still reaches and changes', () {
      final doc = StyledDocument(
        '<div id="a"><div id="b"><p id="c" class="o">x</p><p id="d">y</p></div></div>',
        extraCss:
            'div, p { --gap: 4px } #b { --gap: 9px } .o { --gap: 4px } '
            'p { margin-left: var(--gap) }',
      );
      // #c and #d repeat the value #b gave or set their own again.
      expect(doc.styleOfId('c').pxOf(Prop.marginLeft), 4);
      expect(doc.styleOfId('d').pxOf(Prop.marginLeft), 4);
      expect(doc.styleOfId('b').pxOf(Prop.marginLeft), 0);
    });
  });

  group('rule index', () {
    test(':is() on the subject and attribute-only subjects still match', () {
      final doc = StyledDocument(
        '<p id="both" class="a b">x</p><p id="one" class="b">y</p>'
        '<p id="none" class="c">z</p><p id="attr" data-x="1">w</p>'
        '<span id="tag">v</span>',
        extraCss:
            ':is(.a, .b) { color: red } [data-x] { margin-left: 7px } '
            ':is(span, em) { color: blue } :where(#none) { color: green }',
      );
      expect(doc.styleOfId('both').color, 0xFFFF0000);
      expect(doc.styleOfId('one').color, 0xFFFF0000);
      expect(doc.styleOfId('none').color, 0xFF008000);
      expect(doc.styleOfId('attr').pxOf(Prop.marginLeft), 7);
      expect(doc.styleOfId('none').pxOf(Prop.marginLeft), 0);
      expect(doc.styleOfId('tag').color, 0xFF0000FF);
    });
  });

  group('cascade order', () {
    test('specificity beats source order, later wins ties', () {
      final doc = StyledDocument(
        '<p id="a" class="c">x</p><p id="b" class="c">y</p>',
        extraCss:
            '#a { color: red } .c { color: blue } p { color: green } .c { color: pink }',
      );
      expect(doc.styleOfId('a').color, 0xFFFF0000);
      expect(doc.styleOfId('b').color, 0xFFFFC0CB);
    });

    test('inline style beats author rules, important beats inline', () {
      final doc = StyledDocument(
        '<p id="a" style="color: red">x</p><p id="b" style="color: red">y</p>',
        extraCss: '#a { color: blue } #b { color: blue !important }',
      );
      expect(doc.styleOfId('a').color, 0xFFFF0000);
      expect(doc.styleOfId('b').color, 0xFF0000FF);
    });

    test('author rules beat the user agent sheet', () {
      final doc = StyledDocument(
        '<div id="d">x</div>',
        extraCss: 'div { display: flex }',
      );
      expect(doc.styleOfId('d').display, Kw.flex);
    });

    test('style elements in the document are applied in order', () {
      final doc = StyledDocument(
        '<style>p { color: red }</style><p id="p">x</p><style>p { color: blue }</style>',
      );
      expect(doc.styleOfId('p').color, 0xFF0000FF);
    });

    test('shorthand then longhand follows declaration order', () {
      final doc = StyledDocument(
        '<div id="d">x</div>',
        extraCss: '#d { margin: 10px; margin-left: 3px }',
      );
      final style = doc.styleOfId('d');
      expect(style.pxOf(Prop.marginTop), 10);
      expect(style.pxOf(Prop.marginLeft), 3);
    });
  });

  group('inheritance and units', () {
    test('inherited properties flow down, others reset', () {
      final doc = StyledDocument(
        '<div id="a"><span id="b">x</span></div>',
        extraCss:
            '#a { color: red; font-style: italic; margin-top: 9px; background-color: blue }',
      );
      final child = doc.styleOfId('b');
      expect(child.color, 0xFFFF0000);
      expect(child.isItalic, isTrue);
      expect(child.pxOf(Prop.marginTop), 0);
      expect(child.backgroundColor, 0);
    });

    test('ex and ch follow the metrics of a typical sans-serif font', () {
      final doc = StyledDocument(
        '<div id="a">x</div>',
        extraCss: '#a { font-size: 20px; margin-left: 10ex; margin-top: 10ch }',
      );
      final style = doc.styleOfId('a');
      expect(style.pxOf(Prop.marginLeft), closeTo(105.6, 0.01));
      expect(style.pxOf(Prop.marginTop), closeTo(111.2, 0.01));
    });

    test('font-variant keeps its caps part and inherits', () {
      final doc = StyledDocument(
        '<div id="a"><span id="b">x</span></div><p id="c">y</p><p id="d">z</p>',
        extraCss:
            '#a { font-variant: small-caps } #c { font: small-caps 12px serif } '
            '#d { font-variant: all-small-caps; font-variant: common-ligatures }',
      );
      expect(doc.styleOfId('a').fontVariantCaps, Kw.smallCaps);
      expect(doc.styleOfId('b').fontVariantCaps, Kw.smallCaps);
      expect(doc.styleOfId('c').fontVariantCaps, Kw.smallCaps);
      expect(doc.styleOfId('d').fontVariantCaps, Kw.normal);
    });

    test('em resolves against the font size, font-size against the parent', () {
      final doc = StyledDocument(
        '<div id="a"><p id="b">x</p></div>',
        extraCss:
            '#a { font-size: 20px } #b { font-size: 1.5em; margin-left: 2em; padding-top: 50%; width: calc(100% - 1em) }',
      );
      final child = doc.styleOfId('b');
      expect(child.fontSize, 30);
      expect(child.pxOf(Prop.marginLeft), 60);
      expect(child.percentOf(Prop.paddingTop), 50);
      expect(child.percentOf(Prop.width), 100);
      expect(child.pxOf(Prop.width), -30);
    });

    test('rem uses the root font size and vw the viewport', () {
      final doc = StyledDocument(
        '<div id="a">x</div>',
        extraCss:
            'html { font-size: 10px } #a { margin-left: 2rem; width: 10vw }',
        environment: const MediaEnvironment(width: 500),
      );
      final style = doc.styleOfId('a');
      expect(style.pxOf(Prop.marginLeft), 20);
      expect(style.pxOf(Prop.width), 50);
    });

    test('large, small and dynamic viewport units, vmin and vmax', () {
      final doc = StyledDocument(
        '<div id="a">x</div>',
        extraCss:
            '#a { width: 10lvw; height: 10dvh; margin-left: 10vmin; '
            'margin-right: 10vmax; padding-top: calc(5svh + 1vmin) }',
        environment: const MediaEnvironment(width: 500, height: 300),
      );
      final style = doc.styleOfId('a');
      expect(style.pxOf(Prop.width), 50);
      expect(style.pxOf(Prop.height), 30);
      expect(style.pxOf(Prop.marginLeft), 30);
      expect(style.pxOf(Prop.marginRight), 50);
      expect(style.pxOf(Prop.paddingTop), 18);
    });

    test(':lang() follows the closest lang attribute and matches subtags', () {
      final doc = StyledDocument(
        '<div lang="en-US"><p id="a">x</p><p id="b" lang="fr">y</p></div>'
        '<p id="c">z</p>',
        extraCss:
            ':lang(en) p { width: 10px } :lang(fr, de) p { width: 20px } '
            ':lang("en") p { height: 7px } p:lang(fr) { margin-top: 3px }',
      );
      expect(doc.styleOfId('a').pxOf(Prop.width), 10);
      expect(doc.styleOfId('a').pxOf(Prop.height), 7);
      expect(doc.styleOfId('b').pxOf(Prop.width), 10);
      expect(doc.styleOfId('b').pxOf(Prop.marginTop), 3);
      expect(doc.styleOfId('c').kindOf(Prop.width), isNot(ValueKind.length));
    });

    test('border widths are whole pixels, and a thin border is one pixel', () {
      final doc = StyledDocument(
        '<div id="a">x</div>',
        extraCss:
            '#a { border-style: solid; border-top-width: 1.4px; '
            'border-right-width: 0.3px; border-bottom-width: 2.9px; '
            'border-left-width: 0 }',
      );
      final style = doc.styleOfId('a');
      expect(style.pxOf(Prop.borderTopWidth), 1);
      expect(style.pxOf(Prop.borderRightWidth), 1);
      expect(style.pxOf(Prop.borderBottomWidth), 2);
      expect(style.pxOf(Prop.borderLeftWidth), 0);
    });

    test('a comment inside a rule may hold semicolons and quotes', () {
      final doc = StyledDocument(
        '<div id="a">x</div>',
        extraCss:
            '#a { margin-top: 3px; /* spacing; don\'t drop the next one */ '
            'padding-top: 4px; /* "open */ padding-left: 5px }',
      );
      final style = doc.styleOfId('a');
      expect(style.pxOf(Prop.marginTop), 3);
      expect(style.pxOf(Prop.paddingTop), 4);
      expect(style.pxOf(Prop.paddingLeft), 5);
    });

    test('form controls do not inherit the line height around them', () {
      final doc = StyledDocument(
        '<div style="line-height: 2"><button id="b">x</button>'
        '<input id="i"><span id="s">y</span></div>',
      );
      expect(
        doc.styleOfId('b').kindOf(Prop.lineHeight),
        isNot(ValueKind.number),
      );
      expect(
        doc.styleOfId('i').kindOf(Prop.lineHeight),
        isNot(ValueKind.number),
      );
      expect(doc.styleOfId('s').numberOf(Prop.lineHeight), 2);
    });

    test('inherit, initial and unset keywords', () {
      final doc = StyledDocument(
        '<div id="a"><p id="b">x</p><p id="c">y</p><p id="d">z</p></div>',
        extraCss:
            '#a { color: red; margin-top: 7px } #b { margin-top: inherit } #c { color: initial } #d { color: unset; margin-top: unset }',
      );
      expect(doc.styleOfId('b').pxOf(Prop.marginTop), 7);
      expect(doc.styleOfId('c').color, 0xFF000000);
      expect(doc.styleOfId('d').color, 0xFFFF0000);
      expect(doc.styleOfId('d').pxOf(Prop.marginTop), 0);
    });

    test('currentcolor follows the element color', () {
      final doc = StyledDocument(
        '<div id="a">x</div>',
        extraCss: '#a { color: #123456; border: 2px solid }',
      );
      expect(doc.styleOfId('a').numberOf(Prop.borderTopColor), 0xFF123456);
    });

    test('border widths collapse to zero without a style', () {
      final doc = StyledDocument(
        '<div id="a">x</div><div id="b">y</div>',
        extraCss: '#a { border-width: 4px } #b { border: 4px solid }',
      );
      expect(doc.styleOfId('a').pxOf(Prop.borderTopWidth), 0);
      expect(doc.styleOfId('b').pxOf(Prop.borderTopWidth), 4);
    });

    test('relative font weights and line-height inherit as numbers', () {
      final doc = StyledDocument(
        '<div id="a"><b id="b">x</b><span id="c">y</span></div>',
        extraCss:
            '#a { font-weight: 400; line-height: 1.5; font-size: 10px } #b { font-weight: bolder } #c { font-size: 20px }',
      );
      expect(doc.styleOfId('b').fontWeight, 700);
      expect(doc.styleOfId('c').lineHeightPx, 30);
    });

    test('absolute positioning blockifies inline elements', () {
      final doc = StyledDocument(
        '<span id="s">x</span>',
        extraCss: '#s { position: absolute }',
      );
      expect(doc.styleOfId('s').display, Kw.block);
    });
  });

  group('custom properties', () {
    test('var() substitutes with inheritance and fallbacks', () {
      final doc = StyledDocument(
        '<div id="a"><p id="b">x</p><p id="c">y</p></div>',
        extraCss:
            ':root { --accent: #ff0000; --gap: 4px } '
            '#a { --gap: 10px } '
            '#b { color: var(--accent); margin-left: var(--gap) } '
            '#c { color: var(--missing, blue); margin-left: calc(var(--gap) * 2) }',
      );
      expect(doc.styleOfId('b').color, 0xFFFF0000);
      expect(doc.styleOfId('b').pxOf(Prop.marginLeft), 10);
      expect(doc.styleOfId('c').color, 0xFF0000FF);
      expect(doc.styleOfId('c').pxOf(Prop.marginLeft), 20);
    });

    test('nested variables and shorthand with var', () {
      final doc = StyledDocument(
        '<p id="p">x</p>',
        extraCss:
            ':root { --w: 3px; --b: var(--w) solid red } #p { border: var(--b); margin: var(--w) 0 }',
      );
      final style = doc.styleOfId('p');
      expect(style.pxOf(Prop.borderTopWidth), 3);
      expect(style.numberOf(Prop.borderTopColor), 0xFFFF0000);
      expect(style.pxOf(Prop.marginTop), 3);
    });

    test('a variable may name one that is declared later', () {
      final doc = StyledDocument(
        '<p id="p">x</p>',
        extraCss:
            ':root { --c: rgb(var(--base) / var(--alpha)); --base: 0 0 255; --alpha: 100%; --d: var(--e, 1px); --e: 7px } '
            '#p { color: var(--c); margin-left: var(--d) }',
      );
      expect(doc.styleOfId('p').color, 0xFF0000FF);
      expect(doc.styleOfId('p').pxOf(Prop.marginLeft), 7);
    });

    test('initial makes var() fall back, the space toggle trick', () {
      final doc = StyledDocument(
        '<p id="p">x</p>',
        extraCss:
            ':root { --light: initial; --toggle: var(--light) red; --c: var(--toggle, blue) } '
            '#p { color: var(--c) }',
      );
      expect(doc.styleOfId('p').color, 0xFF0000FF);
      final dark = StyledDocument(
        '<p id="p">x</p>',
        extraCss:
            ':root { --light: ; --toggle: var(--light) red; --c: var(--toggle, blue) } '
            '#p { color: var(--c) }',
      );
      expect(dark.styleOfId('p').color, 0xFFFF0000);
    });

    test('inherit keeps the parent value of a custom property', () {
      final doc = StyledDocument(
        '<div id="a"><p id="p">x</p></div>',
        extraCss:
            ':root { --w: 3px } #a { --w: 9px } p { --w: inherit; margin-left: var(--w) }',
      );
      expect(doc.styleOfId('p').pxOf(Prop.marginLeft), 9);
    });

    // Chrome: rgb(0, 0, 0) for both, the color unset and inherited.
    test('variables in a cycle are invalid, so the property is unset', () {
      final doc = StyledDocument(
        '<p id="p">x</p>',
        extraCss:
            ':root { --a: var(--b); --b: var(--a) } #p { color: red; color: var(--a) }',
      );
      expect(doc.styleOfId('p').color, 0xFF000000);
    });

    test('an unresolved variable makes the property unset', () {
      final doc = StyledDocument(
        '<p id="p">x</p>',
        extraCss: '#p { color: red; color: var(--nope) }',
      );
      expect(doc.styleOfId('p').color, 0xFF000000);
    });

    test('self-referencing variables do not loop', () {
      final doc = StyledDocument(
        '<p id="p">x</p>',
        extraCss: '#p { --a: var(--a); color: var(--a, green) }',
      );
      expect(() => doc.styleOfId('p'), returnsNormally);
    });
  });

  group('media queries', () {
    test('rules follow the environment', () {
      final doc = StyledDocument(
        '<p id="p">x</p>',
        extraCss:
            'p { color: red } @media (min-width: 600px) { p { color: blue } }',
        environment: const MediaEnvironment(width: 400),
      );
      expect(doc.styleOfId('p').color, 0xFFFF0000);
      expect(
        doc.engine.setEnvironment(const MediaEnvironment(width: 800)),
        isTrue,
      );
      doc.engine.resolveAll();
      expect(doc.styleOfId('p').color, 0xFF0000FF);
      expect(
        doc.engine.setEnvironment(const MediaEnvironment(width: 800)),
        isFalse,
      );
    });

    test('dark mode media query', () {
      final doc = StyledDocument(
        '<p id="p">x</p>',
        extraCss:
            'p { color: black } @media (prefers-color-scheme: dark) { p { color: white } }',
        environment: const MediaEnvironment(prefersDark: true),
      );
      expect(doc.styleOfId('p').color, 0xFFFFFFFF);
    });

    test('dark defaults give an unstyled page light text and links', () {
      const html =
          '<p id="p">x <a id="a" href="#">y</a></p><input id="i">'
          '<button id="b">z</button>';
      final light = StyledDocument(html);
      final dark = StyledDocument(
        html,
        environment: const MediaEnvironment(darkDefaults: true),
      );
      expect(light.styleOfId('p').color, 0xFF000000);
      expect(dark.styleOfId('p').color, 0xFFFFFFFF);
      expect(dark.styleOfId('a').color, 0xFF9E9EFF);
      expect(dark.styleOfId('i').color, 0xFFFFFFFF);
      expect(dark.styleOfId('i').backgroundColor, 0xFF3B3B3B);
      expect(dark.styleOfId('b').backgroundColor, 0xFF6B6B6B);
    });

    test('a page that colours itself keeps its colours in dark', () {
      final doc = StyledDocument(
        '<p id="p">x <a id="a" href="#">y</a></p>',
        extraCss: 'body { color: #333 } a { color: green }',
        environment: const MediaEnvironment(darkDefaults: true),
      );
      expect(doc.styleOfId('p').color, 0xFF333333);
      expect(doc.styleOfId('a').color, 0xFF008000);
    });

    test('dark defaults leave prefers-color-scheme to its own flag', () {
      final doc = StyledDocument(
        '<p id="p">x</p>',
        extraCss: '@media (prefers-color-scheme: dark) { p { color: red } }',
        environment: const MediaEnvironment(darkDefaults: true),
      );
      expect(doc.styleOfId('p').color, 0xFFFFFFFF);
      expect(
        doc.engine.setEnvironment(
          const MediaEnvironment(prefersDark: true, darkDefaults: true),
        ),
        isTrue,
      );
      doc.engine.resolveAll();
      expect(doc.styleOfId('p').color, 0xFFFF0000);
    });
  });

  group('flyweight pool', () {
    test('equal styles share one id', () {
      final html = StringBuffer();
      for (var index = 0; index < 100; index++) {
        html.write('<p class="x">row $index</p>');
      }
      final doc = StyledDocument(
        html.toString(),
        extraCss: '.x { color: red }',
      );
      final ids = {
        for (final node in doc.arena.descendants(doc.result.root))
          if (doc.arena.tagAtom[node] == Atoms.p) doc.arena.styleId[node],
      };
      expect(ids.length, 1);
      expect(doc.engine.pool.length, lessThan(10));
    });
  });

  group('incremental restyle', () {
    test('a class change restyles that element and flags layout', () {
      final doc = StyledDocument(
        '<div id="a" class="off">x</div><div id="b">y</div>',
        extraCss: '.on { width: 50px; color: red } .off { color: blue }',
      );
      final arena = doc.arena;
      final a = doc.byId('a');
      arena.clearDirty();
      doc.engine.stats.reset();
      arena.setAttribute(a, Atoms.classAttr, 'on');
      expect(doc.engine.resolveDirty(), isTrue);
      expect(doc.styleOf(a).color, 0xFFFF0000);
      expect(doc.styleOf(a).pxOf(Prop.width), 50);
      expect(arena.dirtyFlags[a] & DirtyFlags.layout, isNonZero);
      expect(doc.engine.stats.nodesStyled, lessThan(arena.length));
      expect(doc.engine.resolveDirty(), isFalse);
    });

    test('a paint-only change does not flag layout', () {
      final doc = StyledDocument(
        '<div id="a" class="x">x</div>',
        extraCss: '.x { color: blue } .y { color: red }',
      );
      final arena = doc.arena;
      final a = doc.byId('a');
      arena.clearDirty();
      arena.setAttribute(a, Atoms.classAttr, 'y');
      arena.dirtyFlags[a] = DirtyFlags.style;
      arena.pipelineDirtyMask = DirtyFlags.style;
      arena.dirtyFlags[arena.parentIdx[a]] = DirtyFlags.subtreeStyle;
      expect(doc.engine.resolveDirty(), isTrue);
      expect(arena.dirtyFlags[a] & DirtyFlags.layout, 0);
      expect(arena.dirtyFlags[a] & DirtyFlags.paint, isNonZero);
    });

    test('descendant selectors follow an ancestor class change', () {
      final doc = StyledDocument(
        '<div id="a"><p id="p"><span id="s">x</span></p></div>',
        extraCss: '.dark span { color: white } span { color: black }',
      );
      final arena = doc.arena;
      expect(doc.styleOfId('s').color, 0xFF000000);
      arena.clearDirty();
      arena.setAttribute(doc.byId('a'), Atoms.classAttr, 'dark');
      doc.engine.resolveDirty();
      expect(doc.styleOfId('s').color, 0xFFFFFFFF);
    });

    test('inherited changes reach descendants only through changed styles', () {
      final doc = StyledDocument(
        '<div id="a"><p id="p"><span id="s">x</span></p></div>',
        extraCss: '.red { color: red }',
      );
      final arena = doc.arena;
      arena.clearDirty();
      arena.setAttribute(doc.byId('a'), Atoms.classAttr, 'red');
      doc.engine.resolveDirty();
      expect(doc.styleOfId('s').color, 0xFFFF0000);
    });

    test('sibling combinators restyle following siblings', () {
      final doc = StyledDocument(
        '<div><p id="a">1</p><p id="b">2</p><p id="c">3</p></div>',
        extraCss: '.on + p { color: red } .on ~ p { margin-left: 5px }',
      );
      final arena = doc.arena;
      expect(doc.styleOfId('b').color, 0xFF000000);
      arena.clearDirty();
      arena.setAttribute(doc.byId('a'), Atoms.classAttr, 'on');
      doc.engine.resolveDirty();
      expect(doc.styleOfId('b').color, 0xFFFF0000);
      expect(doc.styleOfId('c').pxOf(Prop.marginLeft), 5);
      expect(doc.styleOfId('c').color, 0xFF000000);
    });

    test('inline style edits restyle', () {
      final doc = StyledDocument('<p id="p">x</p>');
      doc.arena.clearDirty();
      doc.arena.setAttribute(
        doc.byId('p'),
        Atoms.style,
        'color: #00ff00; width: 10px',
      );
      doc.engine.resolveDirty();
      expect(doc.styleOfId('p').color, 0xFF00FF00);
      expect(doc.styleOfId('p').pxOf(Prop.width), 10);
    });

    test('appended elements get styles', () {
      final doc = StyledDocument(
        '<div id="a">x</div>',
        extraCss: '.n { color: red }',
      );
      final arena = doc.arena;
      arena.clearDirty();
      final fresh = arena.createElement(Atoms.span);
      arena.setAttribute(fresh, Atoms.classAttr, 'n');
      arena.appendChild(doc.byId('a'), fresh);
      doc.engine.resolveDirty();
      expect(doc.styleOf(fresh).color, 0xFFFF0000);
      expect(doc.styleOf(fresh).display, Kw.inline);
    });

    test('hover state restyles through :hover rules', () {
      final doc = StyledDocument(
        '<button id="b">x</button>',
        extraCss: 'button:hover { color: red }',
      );
      final arena = doc.arena;
      final button = doc.byId('b');
      expect(doc.styleOf(button).color, isNot(0xFFFF0000));
      arena.clearDirty();
      arena.stateFlags[button] |= StateFlags.hover;
      arena.markDirty(button, DirtyFlags.style);
      doc.engine.resolveDirty();
      expect(doc.styleOf(button).color, 0xFFFF0000);
    });

    test('the fullscreen element fills the viewport by user agent rules', () {
      final doc = StyledDocument(
        '<div id="v" style="width:300px;height:200px;margin:20px">x</div>'
        '<div id="o">y</div>',
        extraCss: '#v:fullscreen { color: red }',
      );
      final arena = doc.arena;
      final video = doc.byId('v');
      expect(doc.styleOf(video).position, isNot(Kw.fixed));
      expect(doc.styleOf(video).pxOf(Prop.width), 300);
      arena.clearDirty();
      arena.stateFlags[video] |= StateFlags.fullscreen;
      arena.markDirty(video, DirtyFlags.style);
      doc.engine.resolveDirty();
      final shown = doc.styleOf(video);
      expect(shown.color, 0xFFFF0000);
      expect(shown.position, Kw.fixed);
      expect(shown.percentOf(Prop.width), 100);
      expect(shown.percentOf(Prop.height), 100);
      expect(shown.pxOf(Prop.marginLeft), 0);
      expect(doc.styleOf(doc.byId('o')).position, isNot(Kw.fixed));

      arena.stateFlags[video] &= ~StateFlags.fullscreen;
      arena.markDirty(video, DirtyFlags.style);
      doc.engine.resolveDirty();
      expect(doc.styleOf(video).position, isNot(Kw.fixed));
      expect(doc.styleOf(video).pxOf(Prop.width), 300);
    });
  });

  group('math functions', () {
    test('min, max and clamp without percentages resolve to pixels', () {
      final doc = StyledDocument(
        '<div id="a" style="width: min(25vw, 350px); padding-left: max(1em, 5px); '
        'margin-left: clamp(10px, 2vw, 30px)">x</div>',
        environment: const MediaEnvironment(width: 800, height: 600),
      );
      final a = doc.styleOfId('a');
      expect(a.pxOf(Prop.width), 200);
      expect(a.pxOf(Prop.paddingLeft), 16);
      expect(a.pxOf(Prop.marginLeft), 16);
    });

    test('a percentage inside min waits for the layout basis', () {
      final doc = StyledDocument(
        '<div id="a" style="width: min(100%, 600px); max-width: calc(100% - min(20px, 1vw))">x</div>',
      );
      final a = doc.styleOfId('a');
      expect(a.lengthOf(Prop.width, 1000), 600);
      expect(a.lengthOf(Prop.width, 400), 400);
      expect(a.percentOf(Prop.width), isNot(0));
      expect(a.lengthOf(Prop.maxWidth, 1000), 992);
    });

    test('a resize recomputes viewport math', () {
      final doc = StyledDocument(
        '<div id="a" style="width: min(25vw, 350px)">x</div>',
      );
      expect(doc.styleOfId('a').pxOf(Prop.width), 200);
      doc.engine.setEnvironment(
        const MediaEnvironment(width: 2000, height: 600),
      );
      doc.engine.resolveAll();
      expect(doc.styleOfId('a').pxOf(Prop.width), 350);
    });
  });

  group('generated content', () {
    test('::before and ::after become boxes with text and a style', () {
      final doc = StyledDocument(
        '<p id="p">mid</p>',
        extraCss:
            'p::before { content: "<<"; color: red } p::after { content: attr(id) }',
      );
      final p = doc.byId('p');
      final before = doc.arena.pseudoOf(p, before: true);
      final after = doc.arena.pseudoOf(p, before: false);
      expect(before, isNot(DocumentArena.noNode));
      expect(doc.arena.textContent(before), '<<');
      expect(doc.styleOf(before).color, 0xFFFF0000);
      expect(doc.arena.textContent(after), 'p');
      expect(doc.arena.firstChildIdx[p], isNot(before));
    });

    test('content none or normal makes no box', () {
      final doc = StyledDocument(
        '<p id="p">x</p>',
        extraCss: 'p::before { content: none } p::after { content: normal }',
      );
      final p = doc.byId('p');
      expect(doc.arena.pseudoOf(p, before: true), DocumentArena.noNode);
      expect(doc.arena.pseudoOf(p, before: false), DocumentArena.noNode);
    });

    test('empty content still makes a box and escapes are decoded', () {
      final doc = StyledDocument(
        '<div id="d"></div>',
        extraCss:
            r'div::before { content: "" } div::after { content: "\201C a\A b" }',
      );
      final d = doc.byId('d');
      final before = doc.arena.pseudoOf(d, before: true);
      expect(before, isNot(DocumentArena.noNode));
      expect(doc.arena.textContent(before), '');
      expect(
        doc.arena.textContent(doc.arena.pseudoOf(d, before: false)),
        '\u201Ca\nb',
      );
    });

    test('restyling does not grow the arena with boxes that were dropped', () {
      final doc = StyledDocument(
        '<p id="p">x</p><p>y</p><p>z</p>',
        extraCss: 'p::before { display: block } p::after { content: none }',
      );
      doc.engine.resolveAll();
      final settled = doc.arena.length;
      for (var pass = 0; pass < 10; pass++) {
        doc.engine.resolveAll();
      }
      expect(doc.arena.length, settled);
    });

    test('a hover rule adds and removes the box', () {
      final doc = StyledDocument(
        '<a id="a">x</a>',
        extraCss: 'a:hover::after { content: "!" }',
      );
      final a = doc.byId('a');
      expect(doc.arena.pseudoOf(a, before: false), DocumentArena.noNode);
    });
  });

  group('calc of plain numbers', () {
    test('z-index and opacity accept calc()', () {
      final doc = StyledDocument(
        '<div id="d" style="position:relative;z-index:calc(2 + 3);opacity:calc(1 / 4)">x</div>',
      );
      final style = doc.styleOfId('d');
      expect(style.numberOf(Prop.zIndex), 5);
      expect(style.opacity, 0.25);
    });
  });

  group('percentage line-height', () {
    test('is a length that children inherit as is', () {
      final doc = StyledDocument(
        '<div id="p" style="font-size:20px;line-height:150%"><span id="c" style="font-size:40px">x</span></div>',
      );
      expect(doc.styleOfId('p').lineHeightPx, 30);
      expect(doc.styleOfId('c').lineHeightPx, 30);
    });
  });
}
