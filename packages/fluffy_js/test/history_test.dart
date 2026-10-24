import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(DomHarness dom, String expression) =>
    '${dom.run('result = $expression;')}';

DomHarness page() => DomHarness(
  '<html><body></body></html>',
  baseUrl: 'https://site.test/app/page?x=1#h',
);

void main() {
  group('location', () {
    test('reads its parts', () {
      final dom = page();
      expect(eval(dom, 'location.hash'), '#h');
      expect(eval(dom, 'location.search'), '?x=1');
      expect(eval(dom, 'location.host'), 'site.test');
      expect(eval(dom, 'location instanceof Location'), 'true');
      expect(eval(dom, 'typeof location.ancestorOrigins'), 'object');
      expect(eval(dom, 'document.location === location'), 'true');
    });

    test('setting the hash stays in the document and fires hashchange', () {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        addEventListener('hashchange', e => out.push(e.oldURL + ' -> ' + e.newURL));
        location.hash = '#n';
        out.push(location.href);
      ''');
      dom.advance(5);
      expect(
        eval(dom, 'out.join("|")'),
        'https://site.test/app/page?x=1#n|https://site.test/app/page?x=1#h -> https://site.test/app/page?x=1#n',
      );
      expect(dom.environment.navigations, isEmpty);
    });

    test('assigning another document goes to the host', () {
      final dom = page();
      dom.run('location.assign("/other");');
      expect(dom.environment.navigations, ['https://site.test/other']);
    });

    test('assigning only a new fragment does not load', () {
      final dom = page();
      dom.run('location.href = "#top";');
      expect(dom.environment.navigations, isEmpty);
      expect(eval(dom, 'location.hash'), '#top');
    });

    test('search and pathname setters navigate', () {
      final dom = page();
      dom.run('location.search = "?y=2";');
      expect(
        dom.environment.navigations.single,
        'https://site.test/app/page?y=2#h',
      );
    });
  });

  group('history', () {
    test('pushState adds an entry and replaceState keeps the count', () {
      final dom = page();
      dom.run('''
        history.pushState({ a: 1 }, '', '/p2');
        history.replaceState({ b: 2 }, '');
      ''');
      expect(eval(dom, 'history.length'), '2');
      expect(eval(dom, 'history.state.b'), '2');
      expect(eval(dom, 'location.pathname'), '/p2');
    });

    test('state is cloned', () {
      final dom = page();
      dom.run('const s = { n: 1 }; history.pushState(s, ""); s.n = 2;');
      expect(eval(dom, 'history.state.n'), '1');
    });

    test('back and forward fire popstate with the entry state', () {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        addEventListener('popstate', e => out.push(JSON.stringify(e.state) + ':' + location.pathname));
        history.pushState({ n: 1 }, '', '/one');
        history.pushState({ n: 2 }, '', '/two');
        history.back();
        out.push('sync');
      ''');
      dom.advance(5);
      dom.run('history.forward();');
      dom.advance(5);
      dom.run('history.go(-2);');
      dom.advance(5);
      expect(
        eval(dom, 'out.join("|")'),
        'sync|{"n":1}:/one|{"n":2}:/two|null:/app/page',
      );
    });

    test('pushing after going back drops the forward entries', () {
      final dom = page();
      dom.run('''
        history.pushState(1, '', '/a');
        history.pushState(2, '', '/b');
      ''');
      dom.run('history.back();');
      dom.advance(5);
      dom.run('history.pushState(3, "", "/c");');
      expect(eval(dom, 'history.length'), '3');
      expect(eval(dom, 'history.state'), '3');
    });

    test('a cross-origin url is a SecurityError', () {
      final dom = page();
      expect(
        eval(
          dom,
          '(() => { try { history.pushState(null, "", "https://evil.test/"); } catch (e) { return e.name; } })()',
        ),
        'SecurityError',
      );
    });

    test('scrollRestoration is settable', () {
      final dom = page();
      expect(eval(dom, 'history.scrollRestoration'), 'auto');
      dom.run('history.scrollRestoration = "manual";');
      expect(eval(dom, 'history.scrollRestoration'), 'manual');
      expect(eval(dom, 'history instanceof History'), 'true');
    });
  });
}
