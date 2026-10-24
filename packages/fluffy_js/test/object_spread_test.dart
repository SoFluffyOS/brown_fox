import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('object spread', () {
    test('copies data properties and leaves the source alone', () {
      expect(
        run(
          '''
          const a = {x: 1, y: 'two', z: null};
          const b = {...a};
          b.x = 10; b.w = 4; delete b.y;
          a.q = 5;
          result = [JSON.stringify(a), JSON.stringify(b), Object.keys(b).join()].join('|');''',
        ),
        '{"x":1,"y":"two","z":null,"q":5}|{"x":10,"z":null,"w":4}|x,z,w',
      );
    });

    test('later spreads and literal keys override earlier ones in order', () {
      expect(
        run('''
          const base = {a: 1, b: 2};
          const out = {z: 0, ...base, b: 3, ...{a: 9, c: 8}, d: 7};
          result = JSON.stringify(out);'''),
        '{"z":0,"a":9,"b":3,"c":8,"d":7}',
      );
    });

    test('runs getters, skips hidden and symbol keys and reads index keys', () {
      expect(
        run(
          '''
          let reads = 0;
          const sym = Symbol('s');
          const src = {get g() { reads++; return 'got'; }, [sym]: 1, 2: 'b', 1: 'a', n: 1};
          Object.defineProperty(src, 'hidden', {value: 1, enumerable: false});
          const copy = {...src};
          result = [Object.keys(copy).join(), reads, copy.g, copy[sym], 'hidden' in copy,
            Object.getOwnPropertyDescriptor(copy, 'g').get === undefined].join('|');''',
        ),
        '1,2,g,n|1|got|1|false|true',
      );
    });

    test('spreads strings, arrays, null and class instances', () {
      expect(
        run('''
          class P { constructor() { this.a = 1; this.b = 2; } get c() { return 3; } }
          const parts = [{...'hi'}, {...[7, 8]}, {...null}, {...undefined}, {...new P()}, {...(() => 1)}];
          result = parts.map(o => JSON.stringify(o)).join('|');'''),
        '{"0":"h","1":"i"}|{"0":7,"1":8}|{}|{}|{"a":1,"b":2}|{}',
      );
    });

    test('copies of one shape stay fast', () {
      final ms = speed.best('''
        var s = 0, base = {p: 1, q: 2, r: 3, t: 4};
        for (var i = 0; i < 200000; i++) { var o = {...base}; o.q = i; s += o.p + o.q; var m = {k: 1, ...base}; s += m.k; }
        result = s;''');
      speed.report('400k object spreads', ms);
      expect(ms, lessThan(2000));
    });
  });
}
