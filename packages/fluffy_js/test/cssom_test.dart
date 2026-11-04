import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness page() => DomHarness(
  '<html><head><style id="s">@import url("x.css");\na { color: red; }\n@media (min-width: 100px) { b { margin: 0 } }</style>'
  '<style id="t">p{margin:1px}</style></head><body><a id="a">x</a></body></html>',
);

void main() {
  group('style sheets', () {
    test('document.styleSheets lists style elements', () {
      expect(
        page().show('''
          const s = document.styleSheets;
          result = [s.length, s[0].ownerNode.id, s[1].ownerNode.id, s[0] === document.getElementById('s').sheet,
            s[0] instanceof CSSStyleSheet, s[0] instanceof StyleSheet, s[0].href, s[0].type].join();
        '''),
        "'2,s,t,true,true,true,,text/css'",
      );
    });

    test('cssRules splits rules and tells their kinds apart', () {
      expect(
        page().show('''
          const rules = document.styleSheets[0].cssRules;
          const [i, a, m] = rules;
          result = [rules.length, a.type, a.selectorText, a.style.color, a.cssText,
            m.type, m.conditionText, m.cssRules.length, m.cssRules[0].selectorText, m instanceof CSSMediaRule,
            i.type, i.href, a instanceof CSSStyleRule].join('|');
        '''),
        "'3|1|a|red|a { color: red; }|4|(min-width: 100px)|1|b|true|3|x.css|true'",
      );
    });

    test('insertRule and deleteRule rewrite the style element', () {
      final dom = page();
      expect(
        dom.show('''
          const sheet = document.getElementById('t').sheet;
          const i = sheet.insertRule('div { color: blue }', 0);
          sheet.insertRule('span { top: 0 }', 1);
          sheet.deleteRule(2);
          result = [i, sheet.cssRules.length, sheet.cssRules[0].cssText].join('|');
        '''),
        "'0|2|div { color: blue; }'",
      );
      expect(
        dom.show("result = document.getElementById('t').textContent"),
        "'div { color: blue; }\\nspan { top: 0; }'",
      );
    });

    test('rule.style writes through to the sheet', () {
      final dom = page();
      dom.run('''
        const rule = document.styleSheets[1].cssRules[0];
        rule.style.color = 'green';
        rule.style.setProperty('padding', '2px', 'important');
        rule.selectorText = 'p.x';
        globalThis.before = rule.style.cssText;
      ''');
      expect(
        dom.show(
          "result = [before, document.getElementById('t').textContent].join('|')",
        ),
        "'margin: 1px; color: green; padding: 2px !important;|p.x { margin: 1px; color: green; padding: 2px !important; }'",
      );
    });

    test('bad rules and indexes throw DOMExceptions', () {
      expect(
        page().show('''
          const sheet = document.styleSheets[1];
          const out = [];
          try { sheet.insertRule('a{} b{}') } catch (e) { out.push(e.name) }
          try { sheet.insertRule('a{}', 9) } catch (e) { out.push(e.name) }
          try { sheet.deleteRule(9) } catch (e) { out.push(e.name) }
          result = out.join();
        '''),
        "'SyntaxError,IndexSizeError,IndexSizeError'",
      );
    });

    test('changes made through the sheet reach the document style', () {
      final dom = page();
      dom.run(
        "document.getElementById('t').sheet.insertRule('a { color: blue }', 0);",
      );
      // Reading text flushes in the same task through the microtask queue.
      expect(
        dom.show(
          "result = document.getElementById('t').textContent.includes('color: blue')",
        ),
        'true',
      );
    });

    test('constructed sheets and adoptedStyleSheets', () {
      final dom = page();
      dom.run('''
        const s = new CSSStyleSheet();
        s.replaceSync('.c { color: red } .d { top: 1px }');
        document.adoptedStyleSheets = [s];
        globalThis.sheet = s;
      ''');
      expect(
        dom.show(
          'result = [sheet.cssRules.length, sheet.ownerNode, document.adoptedStyleSheets.length].join()',
        ),
        "'2,,1'",
      );
      expect(dom.runtime.adoptedStyleText().single, contains('.c'));
    });

    test('sheet.disabled turns a style sheet off and writes no attribute', () {
      final dom = DomHarness(
        '<html><head><style id="t">#b { color: red }</style></head>'
        '<body><div id="b"></div></body></html>',
      );
      expect(
        dom.show('''
          const st = document.getElementById('t');
          const b = document.getElementById('b');
          st.sheet.disabled = true;
          const off = [getComputedStyle(b).color, st.hasAttribute('disabled'), st.sheet.disabled];
          st.sheet.disabled = false;
          result = [...off, getComputedStyle(b).color].join('|');
        '''),
        "'rgb(0, 0, 0)|false|true|rgb(255, 0, 0)'",
      );
    });

    test('a style rule has a styleMap over its declarations', () {
      final dom = DomHarness(
        '<html><head><style id="t">.a { color: red; margin-top: 2px }</style>'
        '</head><body></body></html>',
      );
      expect(
        dom.show('''
          const r = document.getElementById('t').sheet.cssRules[0];
          const m = r.styleMap;
          const before = [Object.prototype.toString.call(m), m.size, m.has('color'),
            String(m.get('color')), Object.prototype.toString.call(m.get('color')),
            m === r.styleMap, m.get('margin-top').value, m.get('margin-top').unit,
            m.get('top'), [...m.keys()].join(' ')];
          m.set('top', '3px');
          m.delete('color');
          result = [...before, r.style.cssText].join('|');
        '''),
        "'[object StylePropertyMap]|2|true|red|[object CSSStyleValue]|true|2|px|"
        "|color margin-top|margin-top: 2px; top: 3px;'",
      );
    });

    test('a constructed sheet holds no @import rule', () {
      final dom = page();
      expect(
        dom.show('''
          const s = new CSSStyleSheet();
          s.replaceSync('@import url(x.css); .a {}');
          let error = '';
          try { s.insertRule('@import url(y.css)'); } catch (e) { error = e.name + ': ' + e.message; }
          result = [s.cssRules.length, s.cssRules[0].selectorText, error].join('|');
        '''),
        '"1|.a|SyntaxError: Failed to execute \'insertRule\' on \'CSSStyleSheet\': '
        "Can't insert @import rules into a constructed stylesheet.\"",
      );
      dom.run('''
        globalThis.later = new CSSStyleSheet();
        later.replace('@import url(x.css); .a {} .b {}');
      ''');
      expect(dom.show('result = later.cssRules.length'), '2');
    });

    test('a link sheet is read through the host', () {
      final dom = DomHarness(
        '<html><head><link id="l" rel="stylesheet" href="x.css"></head></html>',
        scripts: {'x.css': 'h1 { font-size: 2em }'},
      );
      dom.runtime.cssom.readSheet = (href) => 'h1 { font-size: 2em }';
      expect(
        dom.show(
          "const sh = document.getElementById('l').sheet; result = [sh.cssRules.length, sh.cssRules[0].selectorText, sh.href].join()",
        ),
        "'1,h1,x.css'",
      );
    });
  });

  group('@position-try', () {
    DomHarness tryPage(String css) => DomHarness(
      '<html><head><style id="s">$css</style></head><body></body></html>',
    );

    test('is a CSSPositionTryRule with a name and descriptors', () {
      expect(
        tryPage('@position-try --y { top: 3px; left: 7px }').show('''
          const r = document.getElementById('s').sheet.cssRules[0];
          result = [r.constructor.name, r.type, r.name, r.cssText,
            r.style.constructor.name, r.style.cssText, r.style.length,
            r.style.item(0), r.style.getPropertyValue('top'), r.style.top,
            r.parentRule, r instanceof CSSRule,
            Object.prototype.toString.call(r.style)].join('|');
        '''),
        "'CSSPositionTryRule|0|--y|@position-try --y { top: 3px; left: 7px; }"
        '|CSSPositionTryDescriptors|top: 3px; left: 7px;|2|top|3px|3px||true'
        "|[object CSSPositionTryDescriptors]'",
      );
    });

    test('holds what the rule allows and nothing marked !important', () {
      expect(
        tryPage('''@position-try --y { top: 1px !important; display: block;
          color: red; padding: 1px; position-try-fallbacks: flip-block;
          anchor-name: --a; place-self: start end; inset-inline: 2px;
          margin-block: 4px 5px; block-size: 6px; position-area: top;
          left: 3px }''').show('''
          const r = document.getElementById('s').sheet.cssRules[0];
          result = [r.cssText, r.style.length].join('|');
        '''),
        "'@position-try --y { place-self: start end; inset-inline: 2px; "
        'margin-block: 4px 5px; block-size: 6px; position-area: top; '
        "left: 3px; }|9'",
      );
    });

    test('reads position-area with the horizontal keyword first', () {
      expect(
        tryPage('''@position-try --a { position-area: TOP  right }
          @position-try --b { position-area: top center }
          @position-try --c { position-area: inline-end block-start }
          @position-try --d { position-area: span-all top }
          @position-try --e { position-area: center left }
          @position-try --f { position-area: start end }''').show('''
          result = Array.from(document.getElementById('s').sheet.cssRules)
            .map((r) => r.style.positionArea).join('|');
        '''),
        "'right top|center top|block-start inline-end|top|left center"
        "|start end'",
      );
    });

    test(
      'changes through style, insertRule and deleteRule, and not by name',
      () {
        final dom = tryPage('@position-try --y { top: 3px; left: 7px }');
        expect(
          dom.show('''
          const sheet = document.getElementById('s').sheet;
          const r = sheet.cssRules[0];
          r.style.top = '9px';
          r.style.setProperty('width', '5px');
          r.style.removeProperty('left');
          r.style.color = 'red';
          r.style.setProperty('padding', '1px');
          r.name = '--z';
          r.cssText = '@position-try --z { top: 1px }';
          const a = [r.name, r.cssText];
          r.style.cssText = 'left: 4px; color: red; top: 7px !important';
          a.push(r.style.cssText);
          sheet.insertRule('@position-try --n { top: 3px !important; left: 5px }', 1);
          a.push(sheet.cssRules[1].cssText, sheet.cssRules.length);
          sheet.deleteRule(0);
          a.push(sheet.cssRules.length);
          result = a.join('|');
        '''),
          "'--y|@position-try --y { top: 9px; width: 5px; }|left: 4px;"
          "|@position-try --n { left: 5px; }|2|1'",
        );
        expect(
          dom.show("result = document.getElementById('s').textContent"),
          "'@position-try --n { left: 5px; }'",
        );
      },
    );

    test('a rule without a dashed name is not a rule', () {
      expect(
        tryPage('''@position-try y { top: 3px } @position-try --Y { top: 3px }
          @position-try  --spaced   { top: 3px } @position-try --a,--b { top: 1px }
          @position-try { top: 1px } @position-try --x''').show('''
          const sheet = document.getElementById('s').sheet;
          let thrown = '';
          try { sheet.insertRule('@position-try q { top: 1px }', 0) }
          catch (e) { thrown = e.name }
          result = Array.from(sheet.cssRules).map((r) => r.cssText)
            .concat(thrown).join('|');
        '''),
        "'@position-try --Y { top: 3px; }|@position-try --spaced { top: 3px; }"
        "|SyntaxError'",
      );
    });

    test('in a @media rule, it is a rule of that rule', () {
      expect(
        tryPage('@media screen { @position-try --y { top: 3px } }').show('''
          const m = document.getElementById('s').sheet.cssRules[0];
          const r = m.cssRules[0];
          result = [m.constructor.name, r.constructor.name,
            r.parentRule.constructor.name, r.cssText].join('|');
        '''),
        "'CSSMediaRule|CSSPositionTryRule|CSSMediaRule"
        "|@position-try --y { top: 3px; }'",
      );
    });
  });

  group('CSS', () {
    test('supports tests properties and conditions', () {
      expect(
        page().show('''
          result = [CSS.supports('display', 'grid'), CSS.supports('nonsense', '1'),
            CSS.supports('(display: flex)'), CSS.supports('(display: flex) and (color: red)'),
            CSS.supports('--custom', '1'), CSS.escape('a.b#c'), CSS.escape('1x')].join();
        '''),
        "'true,false,true,true,true,a\\\\.b\\\\#c,\\\\31 x'",
      );
    });
  });

  group('document.fonts', () {
    test('FontFaceSet answers the usual questions', () {
      expect(
        page().show('''
          const f = new FontFace('X', 'url(x.woff2)', { weight: '700' });
          document.fonts.add(f);
          result = [document.fonts.size, document.fonts.check('12px X'), f.family, f.weight,
            document.fonts.status, document.fonts.has(f)].join();
        '''),
        "'1,false,X,700,loaded,true'",
      );
    });
  });
}
