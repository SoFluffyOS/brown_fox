import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness page() => DomHarness('''
<html><body>
<div id="root" class="box">
  <ul id="list"><li class="a" data-n="1">one</li><li class="b" data-n="2">two</li><li class="a" data-n="3">three</li></ul>
  <p>Hello <b>bold</b> text</p>
  <a href="/x" id="link">link</a>
</div>
<span>after</span>
</body></html>
''');

String eval(String source) => page().show(source);

void main() {
  group('document.evaluate', () {
    test('absolute and descendant paths', () {
      expect(
        eval('''
          const r = document.evaluate('//li', document, null, XPathResult.ORDERED_NODE_SNAPSHOT_TYPE, null);
          const b = document.evaluate('/html/body/div/p/b', document, null, XPathResult.FIRST_ORDERED_NODE_TYPE, null);
          result = [r.snapshotLength, r.snapshotItem(1).textContent, b.singleNodeValue.tagName].join();
        '''),
        "'3,two,B'",
      );
    });

    test('predicates by attribute, position and text', () {
      expect(
        eval('''
          const ids = (xp) => { const r = document.evaluate(xp, document, null, 7, null); const out = []; for (let i = 0; i < r.snapshotLength; i++) out.push(r.snapshotItem(i).textContent); return out.join('|'); };
          result = [ids("//li[@class='a']"), ids("//li[2]"), ids("//li[last()]"), ids("//li[position()<3]"), ids("//li[@data-n>1]"),
            ids("//li[contains(text(),'t')]"), ids("//li[not(@class='a')]"), ids("//*[@id='link']")].join('#');
        '''),
        "'one|three#two#three#one|two#two|three#two|three#two#link'",
      );
    });

    test('numbers, strings and booleans', () {
      expect(
        eval('''
          const n = document.evaluate('count(//li)', document, null, XPathResult.NUMBER_TYPE, null).numberValue;
          const s = document.evaluate('string(//p)', document, null, XPathResult.STRING_TYPE, null).stringValue;
          const b = document.evaluate('//li[@class="b"]', document, null, XPathResult.BOOLEAN_TYPE, null).booleanValue;
          const sum = document.evaluate('sum(//li/@data-n)', document, null, 1, null).numberValue;
          result = [n, s, b, sum].join('|');
        '''),
        "'3|Hello bold text|true|6'",
      );
    });

    test('relative paths, axes, attributes and unions', () {
      expect(
        eval('''
          const list = document.getElementById('list');
          const names = (xp, ctx) => { const r = document.evaluate(xp, ctx, null, 7, null); const out = []; for (let i = 0; i < r.snapshotLength; i++) { const n = r.snapshotItem(i); out.push(n.nodeType === 2 ? '@' + n.value : (n.id || n.tagName || n.data)); } return out.join(','); };
          result = [names('li', list), names('./li[1]', list), names('..', list), names('following-sibling::*', list), names('//li/@data-n', document),
            names('//ul | //span', document), names('ancestor::div', list), names('li[1]/following-sibling::li', list), names('//p/text()', document)].join('#');
        '''),
        "'LI,LI,LI#LI#root#P,link#@1,@2,@3#list,SPAN#root#LI,LI#Hello , text'",
      );
    });

    test('createExpression and XPathEvaluator', () {
      expect(
        eval('''
          const e = document.createExpression('//li[@class="a"]');
          const r = e.evaluate(document, XPathResult.ORDERED_NODE_ITERATOR_TYPE);
          const seen = []; let n; while ((n = r.iterateNext())) seen.push(n.textContent);
          const ev = new XPathEvaluator();
          const r2 = ev.evaluate('count(//li)', document, null, XPathResult.NUMBER_TYPE, null);
          result = [seen.join(), r2.numberValue, r.resultType].join('|');
        '''),
        "'one,three|3|5'",
      );
    });

    test('ANY_TYPE picks the natural type, bad syntax throws', () {
      expect(
        eval('''
          const t = [document.evaluate('1+2', document, null, 0, null).resultType, document.evaluate('"x"', document, null, 0, null).resultType,
            document.evaluate('//li', document, null, 0, null).resultType].join();
          let err; try { document.evaluate('//[', document, null, 0, null) } catch (e) { err = e.name }
          result = t + '|' + err;
        '''),
        "'1,2,4|SyntaxError'",
      );
    });

    test('string functions', () {
      expect(
        eval('''
          const s = x => document.evaluate(x, document, null, 2, null).stringValue;
          result = [s("concat('a','b')"), s("substring('hello', 2, 3)"), s("normalize-space('  a   b ')"), s("translate('abc','ab','xy')"),
            s("substring-before('a-b','-')"), s("substring-after('a-b','-')"), s('name(//li)'), s('string-length("four")')].join('|');
        '''),
        "'ab|ell|a b|xyc|a|b|li|4'",
      );
    });
  });
}
