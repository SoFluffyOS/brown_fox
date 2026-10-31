import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(DomHarness dom, String expression) =>
    '${dom.run('result = $expression;')}';

DomHarness page() => DomHarness(
  '<html><body></body></html>',
  baseUrl: 'https://site.test/app/',
);

void main() {
  group('URL', () {
    test('searchParams is linked to the url', () {
      final dom = page();
      expect(
        eval(
          dom,
          "(() => { const u = new URL('https://a.test/?a=1'); u.searchParams.set('b', '2 3'); return u.href; })()",
        ),
        'https://a.test/?a=1&b=2+3',
      );
      expect(
        eval(
          dom,
          "(() => { const u = new URL('https://a.test/?a=1'); u.searchParams.delete('a'); return u.href; })()",
        ),
        'https://a.test/',
      );
      expect(
        eval(
          dom,
          "(() => { const u = new URL('https://a.test/'); const p = u.searchParams; u.search = '?z=9'; return p.get('z') + (u.searchParams === p); })()",
        ),
        '9true',
      );
    });

    test('escapes survive a round trip through params', () {
      final dom = page();
      expect(
        eval(
          dom,
          "(() => { const u = new URL('https://a.test/?q=a%26b'); u.searchParams.append('n', '1'); return u.search + '|' + u.searchParams.get('q'); })()",
        ),
        '?q=a%26b&n=1|a&b',
      );
    });

    test('URL.parse returns null instead of throwing', () {
      final dom = page();
      expect(eval(dom, "URL.parse('nope')"), 'null');
      expect(
        eval(dom, "URL.parse('/x', 'https://a.test').href"),
        'https://a.test/x',
      );
    });

    test('non-ASCII hosts become punycode', () {
      final dom = page();
      expect(
        eval(dom, "new URL('https://münchen.test/').hostname"),
        'xn--mnchen-3ya.test',
      );
      expect(
        eval(dom, "new URL('https://bücher.example/').host"),
        'xn--bcher-kva.example',
      );
    });

    test('blob URLs carry the origin of their creator', () {
      final dom = page();
      expect(
        eval(dom, "new URL('blob:https://a.test/uuid').origin"),
        'https://a.test',
      );
      expect(eval(dom, "new URL('about:blank').origin"), 'null');
    });
  });

  group('links resolved against the page base', () {
    test('each page resolves against its own base', () {
      final first = page();
      final second = DomHarness(
        '<html><body></body></html>',
        baseUrl: 'https://other.test/docs/page.html',
      );
      String href(DomHarness dom) => eval(
        dom,
        "(() => { const a = document.createElement('a'); a.href = 'x.html#top'; return a.href; })()",
      );
      expect(href(first), 'https://site.test/app/x.html#top');
      expect(href(second), 'https://other.test/docs/x.html#top');
      expect(href(first), 'https://site.test/app/x.html#top');
    });
  });

  group('URLSearchParams', () {
    test('size, sort and has/delete with a value', () {
      final dom = page();
      expect(eval(dom, "new URLSearchParams('a=1&b=2').size"), '2');
      expect(
        eval(
          dom,
          "(() => { const p = new URLSearchParams('b=1&a=2&b=0'); p.sort(); return p.toString(); })()",
        ),
        'a=2&b=1&b=0',
      );
      expect(eval(dom, "new URLSearchParams('a=1').has('a', '2')"), 'false');
      expect(
        eval(
          dom,
          "(() => { const p = new URLSearchParams('a=1&a=2'); p.delete('a', '1'); return p.toString(); })()",
        ),
        'a=2',
      );
    });

    test('iterates as pairs', () {
      final dom = page();
      expect(
        eval(dom, "[...new URLSearchParams('a=1&b=2')].join('|')"),
        'a,1|b,2',
      );
      expect(
        eval(
          dom,
          "(() => { const r = []; for (const [k, v] of new URLSearchParams('a=1&b=2')) r.push(k + v); return r.join(); })()",
        ),
        'a1,b2',
      );
      expect(
        eval(dom, "new URLSearchParams('a=1').keys().next().value"),
        'a',
      );
      expect(
        eval(dom, "[...new URLSearchParams('a=1&b=2').values()].join()"),
        '1,2',
      );
    });

    test('init from maps, iterables and other params', () {
      final dom = page();
      expect(
        eval(dom, "new URLSearchParams(new Map([['a', '1']])).get('a')"),
        '1',
      );
      expect(
        eval(dom, "new URLSearchParams(new URLSearchParams('a=1')).get('a')"),
        '1',
      );
      expect(
        eval(dom, "new URLSearchParams([['a', 'b c']]).toString()"),
        'a=b+c',
      );
      expect(
        eval(
          dom,
          "(() => { try { new URLSearchParams([['a']]); } catch (e) { return e.name; } })()",
        ),
        'TypeError',
      );
    });

    test('serialises like application/x-www-form-urlencoded', () {
      final dom = page();
      expect(
        eval(dom, "new URLSearchParams({ q: 'a&b=c*~!\\'()é' }).toString()"),
        'q=a%26b%3Dc*%7E%21%27%28%29%C3%A9',
      );
    });

    test('decodes leniently', () {
      final dom = page();
      expect(eval(dom, "new URLSearchParams('a=%zz').get('a')"), '%zz');
      expect(
        eval(dom, "new URLSearchParams('a=1+2%20x%C3%A9').get('a')"),
        '1 2 xé',
      );
      expect(eval(dom, "new URLSearchParams('a').get('a')"), '');
    });

    test('set replaces the first and drops the rest', () {
      final dom = page();
      expect(
        eval(
          dom,
          "(() => { const p = new URLSearchParams('a=1&b=2&a=3'); p.set('a', '9'); return p.toString(); })()",
        ),
        'a=9&b=2',
      );
    });
  });
}
