import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(DomHarness dom, String expression) =>
    '${dom.run('result = $expression;')}';

DomHarness page() => DomHarness('<html><body></body></html>');

void main() {
  group('user timing', () {
    test('marks and measures land in the timeline', () {
      final dom = page();
      dom.run('''
        performance.mark('a');
        performance.mark('b', { startTime: 50, detail: { k: 1 } });
        const m = performance.measure('a-b', 'a', 'b');
        globalThis.out = [
          m.entryType, m.name, m.startTime <= 5, m.duration,
          performance.getEntriesByType('mark').length,
          performance.getEntriesByName('b')[0].detail.k,
          performance.getEntries().length,
        ].join(',');
      ''');
      expect(eval(dom, 'out'), startsWith('measure,a-b,true,'));
      expect(eval(dom, 'out'), endsWith(',2,1,4'));
    });

    test('clearMarks and clearMeasures remove by name or all', () {
      final dom = page();
      dom.run('''
        performance.mark('x'); performance.mark('y'); performance.mark('x');
        performance.measure('m1'); performance.measure('m2');
        performance.clearMarks('x');
        const afterName = performance.getEntriesByType('mark').length;
        performance.clearMeasures();
        const measures = performance.getEntriesByType('measure').length;
        performance.clearMarks();
        globalThis.out = [afterName, measures, performance.getEntriesByType('mark').length].join();
      ''');
      expect(eval(dom, 'out'), '1,0,0');
    });

    test('measure takes an options bag with duration', () {
      final dom = page();
      dom.run('''
        const a = performance.measure('d', { start: 10, duration: 5 });
        const b = performance.measure('e', { end: 40, duration: 15 });
        globalThis.out = [a.startTime, a.duration, b.startTime, b.duration].join();
      ''');
      expect(eval(dom, 'out'), '10,5,25,15');
    });

    test('measure with a missing mark throws a SyntaxError', () {
      final dom = page();
      dom.run('''
        try { performance.measure('x', 'nope'); globalThis.out = 'no throw'; }
        catch (e) { globalThis.out = e.name + ':' + (e instanceof DOMException); }
      ''');
      expect(eval(dom, 'out'), 'SyntaxError:true');
    });

    test('measure from a navigation timing name', () {
      final dom = page();
      dom.run('''
        const m = performance.measure('n', 'navigationStart');
        globalThis.out = String(m.startTime);
      ''');
      expect(eval(dom, 'out'), '0');
    });

    test('a mark can be built directly and stays out of the timeline', () {
      final dom = page();
      dom.run('''
        const m = new PerformanceMark('built', { detail: 7 });
        globalThis.out = [m instanceof PerformanceEntry, m.detail, m.entryType, performance.getEntriesByName('built').length].join();
      ''');
      expect(eval(dom, 'out'), 'true,7,mark,0');
    });

    test('entries serialise through toJSON', () {
      final dom = page();
      dom.run('''
        performance.mark('j');
        globalThis.out = JSON.stringify(performance.getEntriesByName('j')[0]).includes('"entryType":"mark"');
      ''');
      expect(eval(dom, 'out'), 'true');
    });
  });

  group('performance object', () {
    test('has timing, navigation and origin', () {
      final dom = page();
      expect(eval(dom, 'typeof performance.timeOrigin'), 'number');
      expect(eval(dom, 'performance.timeOrigin > 1e12'), 'true');
      expect(eval(dom, 'performance.timing.navigationStart > 0'), 'true');
      expect(
        eval(
          dom,
          'performance.timing.loadEventEnd >= performance.timing.navigationStart',
        ),
        'true',
      );
      expect(eval(dom, 'performance.navigation.type'), '0');
      expect(eval(dom, 'typeof performance.toJSON().timeOrigin'), 'number');
      expect(eval(dom, 'performance instanceof EventTarget'), 'true');
      expect(eval(dom, 'performance instanceof Performance'), 'true');
      expect(eval(dom, 'typeof performance.memory.usedJSHeapSize'), 'number');
    });

    test('exposes a navigation entry', () {
      final dom = page();
      dom.run('''
        const nav = performance.getEntriesByType('navigation')[0];
        globalThis.out = [nav instanceof PerformanceNavigationTiming, nav.type, nav.startTime, nav.duration >= 0, nav.entryType].join();
      ''');
      expect(eval(dom, 'out'), 'true,navigate,0,true,navigation');
    });

    test('resource timing buffer calls are accepted', () {
      final dom = page();
      dom.run(
        'performance.clearResourceTimings();'
        'performance.setResourceTimingBufferSize(10);'
        'globalThis.out = performance.getEntriesByType("resource").length;',
      );
      expect(eval(dom, 'out'), '0');
    });
  });

  group('PerformanceObserver', () {
    test('lists supported entry types', () {
      final dom = page();
      expect(
        eval(dom, 'PerformanceObserver.supportedEntryTypes.includes("mark")'),
        'true',
      );
    });

    test('delivers marks and measures as they are made', () {
      final dom = page();
      dom.run('''
        globalThis.seen = [];
        const po = new PerformanceObserver((list, obs) => {
          for (const e of list.getEntries()) seen.push(e.entryType + ':' + e.name);
          seen.push('same:' + (obs === po));
        });
        po.observe({ entryTypes: ['mark', 'measure'] });
        performance.mark('one');
        performance.measure('two');
      ''');
      dom.advance(5);
      expect(eval(dom, 'seen.join()'), 'mark:one,measure:two,same:true');
    });

    test('buffered type replays earlier entries', () {
      final dom = page();
      dom.run('''
        performance.mark('early');
        globalThis.seen = [];
        new PerformanceObserver((list) => {
          for (const e of list.getEntriesByType('mark')) seen.push(e.name);
        }).observe({ type: 'mark', buffered: true });
      ''');
      dom.advance(5);
      expect(eval(dom, 'seen.join()'), 'early');
    });

    test('disconnect stops delivery and takeRecords drains', () {
      final dom = page();
      dom.run('''
        globalThis.calls = 0;
        const po = new PerformanceObserver(() => { calls++; });
        po.observe({ type: 'mark' });
        performance.mark('a');
        globalThis.taken = po.takeRecords().length;
        po.disconnect();
        performance.mark('b');
      ''');
      dom.advance(5);
      expect(eval(dom, 'calls + ":" + taken'), '0:1');
    });

    test('observe validates its options', () {
      final dom = page();
      dom.run('''
        const po = new PerformanceObserver(() => {});
        const errors = [];
        try { po.observe({}); } catch (e) { errors.push(e.name); }
        try { po.observe({ type: 'mark', entryTypes: ['mark'] }); } catch (e) { errors.push(e.name); }
        try { new PerformanceObserver(); } catch (e) { errors.push(e.name); }
        globalThis.out = errors.join();
      ''');
      expect(eval(dom, 'out'), 'TypeError,TypeError,TypeError');
    });
  });
}
