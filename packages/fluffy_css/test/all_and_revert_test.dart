import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

ComputedStyle _style(String html, String css, [String id = 't']) =>
    StyledDocument(html, extraCss: css).styleOfId(id);

void main() {
  group('invalid at computed-value time', () {
    test('a declaration whose variable is missing makes the property unset, '
        'not the value an earlier rule gave', () {
      final style = _style(
        '<div id="p" style="color:#00f"><div id="t">x</div></div>',
        '#t { padding: 4px 6px; margin-left: 3px; color: #f00 } '
            '#t { padding: var(--missing); margin-left: var(--gone) 1px; '
            'color: var(--none) }',
      );
      expect(style.pxOf(Prop.paddingLeft), 0);
      expect(style.pxOf(Prop.paddingTop), 0);
      expect(style.pxOf(Prop.marginLeft), 0);
      expect(style.color, 0xFF0000FF);
    });
  });

  group('all', () {
    const page = '<div id="p"><div id="t">x</div></div>';
    const parent =
        '#p { color: #ff0000; font-size: 20px; margin: 10px; '
        'display: inline-block; width: 300px }';

    test('initial resets every property the parent and the sheet set', () {
      final style = _style(page, '$parent #t { color: #00ff00; all: initial }');
      expect(style.color, 0xFF000000);
      expect(style.fontSize, 16);
      expect(style.display, Kw.inline);
      expect(style.pxOf(Prop.marginTop), 0);
    });

    test('inherit takes every property from the parent', () {
      final style = _style(page, '$parent #t { all: inherit }');
      expect(style.color, 0xFFFF0000);
      expect(style.fontSize, 20);
      expect(style.display, Kw.inlineBlock);
      expect(style.pxOf(Prop.marginTop), 10);
      expect(style.pxOf(Prop.width), 300);
    });

    test('unset inherits what inherits and resets the rest', () {
      final style = _style(page, '$parent #t { all: unset }');
      expect(style.color, 0xFFFF0000);
      expect(style.fontSize, 20);
      expect(style.display, Kw.inline);
      expect(style.pxOf(Prop.marginTop), 0);
    });

    test('a declaration after all wins and one before it loses', () {
      final style = _style(
        page,
        '$parent #t { color: #00ff00; all: initial; margin-top: 3px }',
      );
      expect(style.color, 0xFF000000);
      expect(style.pxOf(Prop.marginTop), 3);
    });

    test('a later rule of lower specificity does not undo it', () {
      final style = _style(
        page,
        '$parent #t { all: initial } div { color: #00ff00 }',
      );
      expect(style.color, 0xFF000000);
    });

    test('custom properties are untouched', () {
      final style = _style(
        '<div id="p" style="--w: 9px"><div id="t">x</div></div>',
        '#t { all: unset; width: var(--w) }',
      );
      expect(style.pxOf(Prop.width), 9);
    });

    test('direction and unicode-bidi are left alone', () {
      final style = _style(
        '<div id="t">x</div>',
        '#t { direction: rtl; unicode-bidi: embed; all: initial }',
      );
      expect(style.keywordOf(Prop.direction), Kw.rtl);
      expect(style.keywordOf(Prop.unicodeBidi), Kw.embed);
    });

    test('white-space and text wrapping reset together', () {
      final style = _style(
        '<pre id="t">x</pre>',
        '#t { all: initial }',
      );
      expect(style.whiteSpace, Kw.normal);
    });

    test('a value that is not a keyword for the whole set is dropped', () {
      final style = _style(page, '$parent #t { all: 5px; color: #00ff00 }');
      expect(style.color, 0xFF00FF00);
      expect(style.display, Kw.block);
    });

    test('revert falls back to the user agent sheet', () {
      final style = _style(
        '<h1 id="t">x</h1>',
        '#t { all: revert; margin-top: 0 } h1 { color: #ff0000 }',
      );
      expect(style.fontSize, 32);
      expect(style.fontWeight, 700);
      expect(style.display, Kw.block);
      expect(style.color, 0xFF000000);
    });
  });

  group('revert', () {
    test('a property goes back to the user agent value', () {
      final style = _style(
        '<a id="t" href="/x">x</a>',
        'a { color: #ff0000; text-decoration: none } '
            '#t { color: revert; text-decoration: revert }',
      );
      expect(style.color, 0xFF0000EE);
      expect(style.decorationLine, DecorationLine.underline);
    });

    test('display goes back to what the element has by default', () {
      final style = _style(
        '<div id="t">x</div>',
        '#t { display: inline-block; display: revert }',
      );
      expect(style.display, Kw.block);
    });

    test('with nothing below it, an inherited property inherits', () {
      final style = _style(
        '<p id="p"><span id="t">x</span></p>',
        '#p { color: #0000ff } #t { color: #ff0000; color: revert }',
      );
      expect(style.color, 0xFF0000FF);
    });

    test('with nothing below it, a property that does not inherit resets', () {
      final style = _style(
        '<span id="t">x</span>',
        '#t { margin-top: 5px; margin-top: revert }',
      );
      expect(style.pxOf(Prop.marginTop), 0);
    });

    test('a later rule still overrides it', () {
      final style = _style(
        '<a id="t" href="/x">x</a>',
        'a { color: revert } a { color: #ff0000 }',
      );
      expect(style.color, 0xFFFF0000);
    });

    test('the style attribute can revert too', () {
      final style = _style(
        '<a id="t" href="/x" style="color: revert">x</a>',
        'a { color: #ff0000 }',
      );
      expect(style.color, 0xFF0000EE);
    });

    test('from the fallback of a var()', () {
      final style = _style(
        '<a id="t" href="/x">x</a>',
        'a { color: #ff0000 } #t { color: var(--none, revert) }',
      );
      expect(style.color, 0xFF0000EE);
    });

    test('a custom property that reverts is unset', () {
      final style = _style(
        '<p id="p"><span id="t">x</span></p>',
        '#p { --w: 3px } #t { --w: revert; margin-left: var(--w, 9px) }',
      );
      expect(style.pxOf(Prop.marginLeft), 3);
    });
  });

  group('revert-layer', () {
    const page = '<p id="t">x</p>';

    test('goes back to the previous layer', () {
      final style = _style(
        page,
        '@layer a { #t { color: #aaaaaa } } '
        '@layer b { #t { color: #bbbbbb; color: revert-layer } }',
      );
      expect(style.color, 0xFFAAAAAA);
    });

    test('drops the whole layer, not only the rule', () {
      final style = _style(
        page,
        '@layer a { #t { color: #aaaaaa } } '
        '@layer b { p { color: #bbbbbb } #t { color: revert-layer } }',
      );
      expect(style.color, 0xFFAAAAAA);
    });

    test('skips a layer that does not set the property', () {
      final style = _style(
        page,
        '@layer a { #t { color: #aaaaaa } } @layer b { #t { width: 5px } } '
        '@layer c { #t { color: revert-layer } }',
      );
      expect(style.color, 0xFFAAAAAA);
    });

    test('in unlayered rules goes back to the layers', () {
      final style = _style(
        page,
        '@layer a { #t { color: #aaaaaa } } '
        '#t { color: #cccccc } #t { color: revert-layer }',
      );
      expect(style.color, 0xFFAAAAAA);
    });

    test('with no layer below it, reaches the user agent value', () {
      final style = _style(
        '<a id="t" href="/x">x</a>',
        '#t { color: #ff0000; color: revert-layer }',
      );
      expect(style.color, 0xFF0000EE);
    });

    test('later layers are ignored by it, not used', () {
      final style = _style(
        page,
        '@layer a, b; @layer b { #t { color: #bbbbbb } } '
        '@layer a { #t { color: #aaaaaa; color: revert-layer } }',
      );
      expect(style.color, 0xFFBBBBBB);
    });

    test('all: revert-layer rolls every property back', () {
      final style = _style(
        page,
        '@layer a { #t { color: #aaaaaa; margin-top: 4px } } '
        '@layer b { #t { color: #bbbbbb; margin-top: 8px; '
        'all: revert-layer } }',
      );
      expect(style.color, 0xFFAAAAAA);
      expect(style.pxOf(Prop.marginTop), 4);
    });
  });
}
