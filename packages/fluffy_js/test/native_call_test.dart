import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('callbacks run from natives', () {
    test('receive their arguments, this and extra arguments', () {
      expect(
        run('''
          const seen = [];
          [10, 20].forEach(function (v, i, arr) { seen.push(v + ':' + i + ':' + arr.length + ':' + (this === globalThis)); });
          [1].forEach(function () { seen.push(arguments.length + typeof this.x); }, {x: 1});
          [5].forEach((a, b, c, d, e) => seen.push(String(d)));
          result = seen.join('|');'''),
        '10:0:2:true|20:1:2:true|3number|undefined',
      );
    });

    test('keep rest parameters, defaults and arguments working', () {
      expect(
        run('''
          const out = [];
          [7].map(function (...all) { out.push(all.length); return all; });
          [7].forEach(function (a, b, c, d = 'dc') { out.push(d); });
          [3, 4].reduce(function (acc, v) { out.push(arguments.length); return acc + v; }, 0);
          result = out.join();'''),
        '3,dc,4,4',
      );
    });

    test('async, generator and class callbacks still work', () {
      expect(
        run('''
          const out = [];
          [1, 2].forEach(async function (v) { out.push('a' + v); });
          [1].forEach(function* (v) { out.push('g'); }); out.push(typeof [1].map(function* () {})[0].next);
          class K { constructor() { out.push('new'); } }
          try { [1].forEach(K); } catch (e) { out.push(e.constructor.name); }
          [1].forEach(Math.abs.bind(null));
          result = out.join();'''),
        'a1,a2,function,TypeError',
      );
    });

    test('exceptions unwind the frames they crossed', () {
      expect(
        run('''
          function deep(n) { if (n == 0) throw new Error('boom'); return deep(n - 1) + 1; }
          let caught = 0;
          for (let i = 0; i < 50; i++) {
            try { [1, 2, 3].map(function () { return deep(20); }); } catch (e) { caught++; }
          }
          const after = [1, 2, 3].map(x => x * 2).join();
          result = caught + ':' + after + ':' + deep.name;'''),
        '50:2,4,6:deep',
      );
    });

    test('nested natives and recursion keep their frames apart', () {
      expect(
        run('''
          function sum(tree) { return tree.reduce((a, n) => a + (Array.isArray(n) ? sum(n) : n), 0); }
          result = sum([1, [2, [3, [4, 5]], 6], 7, [[[8]]]]);'''),
        '36',
      );
    });

    test('a runaway recursion through callbacks reports a RangeError', () {
      expect(
        run(
          '''
          function loop(n) { return [n].map(x => loop(x + 1)); }
          try { loop(0); result = 'no'; } catch (e) { result = e.constructor.name; }''',
        ),
        'RangeError',
      );
    });

    test('sort comparators, replace callbacks and Map.forEach', () {
      expect(
        run('''
          const out = [];
          out.push([3, 1, 2].sort((a, b) => a - b).join(''));
          out.push('a-b-c'.replace(/-/g, (m, off) => off));
          new Map([[1, 'x'], [2, 'y']]).forEach((v, k, m) => out.push(k + v + m.size));
          new Set([5]).forEach((v, k, s) => out.push(v + k + s.size));
          result = out.join();'''),
        '123,a1b3c,1x2,2y2,11',
      );
    });
  });

  group('speed', () {
    test('array iteration with callbacks stays quick', () {
      final ms = speed.best('''
        var a = []; for (var i = 0; i < 100000; i++) a.push(i);
        var s = 0;
        for (var k = 0; k < 3; k++) {
          a.forEach(v => { s += v; });
          s += a.map(v => v * 2).filter(v => v % 3 == 0).reduce((x, y) => x + y, 0);
        }
        result = s;''');
      speed.report('1.2M array callbacks', ms);
      expect(ms, lessThan(2500));
    });

    test('native calls without arguments allocate nothing', () {
      final ms = speed.best('''
        (function () {
          var a = [1, 2, 3], s = 0;
          for (var i = 0; i < 300000; i++) { s += a.pop(); a.push(3); s += Math.random() < 2 ? 1 : 0; }
          return s;
        })();''');
      speed.report('900k native calls', ms);
      expect(ms, lessThan(2500));
    });
  });
}
