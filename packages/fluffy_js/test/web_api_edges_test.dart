import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(DomHarness dom, String expression) =>
    '${dom.run('result = $expression;')}';

DomHarness page() => DomHarness('<html><body><div id="a"></div></body></html>');

void main() {
  group('requestIdleCallback', () {
    test('hands the callback a deadline', () {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        requestIdleCallback(d => out.push(typeof d.timeRemaining(), d.didTimeout, d.timeRemaining() > 0));
      ''');
      dom.advance(10);
      expect(eval(dom, 'out.join()'), 'number,false,true');
    });

    test('can be cancelled and rejects non-functions', () {
      final dom = page();
      dom.run('''
        globalThis.n = 0;
        const id = requestIdleCallback(() => n++);
        cancelIdleCallback(id);
        globalThis.err = (() => { try { requestIdleCallback(1); } catch (e) { return e.name; } })();
      ''');
      dom.advance(10);
      expect(eval(dom, 'n + err'), '0TypeError');
    });
  });

  test('queueMicrotask rejects non-functions and runs before timers', () {
    final dom = page();
    dom.run('''
      globalThis.out = [];
      setTimeout(() => out.push('timer'), 0);
      queueMicrotask(() => out.push('micro'));
      out.push('sync');
      globalThis.err = (() => { try { queueMicrotask(1); } catch (e) { return e.name; } })();
    ''');
    dom.advance(5);
    expect(eval(dom, 'out.join() + err'), 'sync,micro,timerTypeError');
  });

  test('matchMedia lists and ports have empty handler properties', () {
    final dom = page();
    expect(eval(dom, 'matchMedia("(min-width: 1px)").onchange'), 'null');
    expect(eval(dom, 'new MessageChannel().port1.onmessage'), 'null');
    expect(eval(dom, 'new BroadcastChannel("c").onmessage'), 'null');
  });

  group('IntersectionObserver', () {
    test('reports its configuration', () {
      final dom = page();
      expect(
        eval(
          dom,
          'new IntersectionObserver(() => {}, { rootMargin: "10px" }).rootMargin',
        ),
        '10px 10px 10px 10px',
      );
      expect(
        eval(
          dom,
          'new IntersectionObserver(() => {}, { rootMargin: "5% 10px" }).rootMargin',
        ),
        '5% 10px 5% 10px',
      );
      expect(
        eval(
          dom,
          'new IntersectionObserver(() => {}, { threshold: [0.5, 0.25] }).thresholds.join()',
        ),
        '0.25,0.5',
      );
      expect(
        eval(dom, 'new IntersectionObserver(() => {}).thresholds.join()'),
        '0',
      );
      expect(eval(dom, 'new IntersectionObserver(() => {}).root'), 'null');
      expect(
        eval(
          dom,
          'new IntersectionObserver(() => {}, { root: document.getElementById("a") }).root.id',
        ),
        'a',
      );
    });

    test('rejects bad thresholds and margins', () {
      final dom = page();
      expect(
        eval(
          dom,
          '(() => { try { new IntersectionObserver(() => {}, { threshold: 2 }); } catch (e) { return e.name; } })()',
        ),
        'RangeError',
      );
      expect(
        eval(
          dom,
          '(() => { try { new IntersectionObserver(() => {}, { rootMargin: "10" }); } catch (e) { return e.name; } })()',
        ),
        'SyntaxError',
      );
      expect(
        eval(
          dom,
          '(() => { try { new IntersectionObserver(); } catch (e) { return e.name; } })()',
        ),
        'TypeError',
      );
    });

    test('entries are IntersectionObserverEntry', () {
      final dom = page();
      dom.environment
        ..viewportWidth = 400
        ..viewportHeight = 300
        ..boxes[dom.byId('a')] = (x: 0, y: 10, width: 100, height: 50);
      dom.run('''
        globalThis.out = [];
        new IntersectionObserver(entries => out.push(entries[0] instanceof IntersectionObserverEntry))
          .observe(document.getElementById('a'));
      ''');
      dom.advance(20);
      expect(eval(dom, 'out.join()'), 'true');
    });
  });

  group('MutationObserver', () {
    test('observe needs at least one kind of mutation', () {
      final dom = page();
      expect(
        eval(
          dom,
          '(() => { try { new MutationObserver(() => {}).observe(document.body, {}); } catch (e) { return e.name; } })()',
        ),
        'TypeError',
      );
      expect(
        eval(
          dom,
          '(() => { try { new MutationObserver(() => {}).observe(document.body); } catch (e) { return e.name; } })()',
        ),
        'TypeError',
      );
    });

    test('attributeFilter alone implies attributes', () {
      final dom = page();
      dom.run('''
        globalThis.out = [];
        new MutationObserver(r => out.push(r.length + r[0].attributeName + (r[0] instanceof MutationRecord)))
          .observe(document.body, { attributeFilter: ['title'] });
        document.body.setAttribute('title', 'x');
        document.body.setAttribute('lang', 'y');
      ''');
      dom.advance(5);
      expect(eval(dom, 'out.join()'), '1titletrue');
    });
  });
}
