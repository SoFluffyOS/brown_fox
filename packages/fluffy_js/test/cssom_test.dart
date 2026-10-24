import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness page() => DomHarness(
  '<html><head><style id="s">a { color: red; }\n@media (min-width: 100px) { b { margin: 0 } }\n@import url("x.css");</style>'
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
          const [a, m, i] = rules;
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
        "'1,true,X,700,loaded,true'",
      );
    });
  });
}
