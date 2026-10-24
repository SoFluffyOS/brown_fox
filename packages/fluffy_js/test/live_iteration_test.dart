import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('iterating a Map or Set while it changes', () {
    test('visits keys added meanwhile, once', () {
      expect(
        run('''
          const out = [], m = new Map([[1, 'a'], [2, 'b']]);
          for (const [k] of m) { out.push(k); if (k < 4) m.set(k + 2, 'x'); }
          const s = new Set([1]);
          for (const v of s) { out.push('s' + v); if (v < 3) s.add(v + 1); }
          result = out.join();'''),
        '1,2,3,4,5,s1,s2,s3',
      );
    });

    test('skips deleted keys and keeps a deleted and re-added one', () {
      expect(
        run('''
          const out = [], s = new Set(['a', 'b', 'c']);
          for (const v of s) {
            out.push(v);
            if (v === 'a') { s.delete('b'); s.delete('c'); s.add('c'); }
          }
          const m = new Map([[1, 1], [2, 2]]);
          for (const [k] of m) { out.push(k); m.delete(k); }
          result = out.join() + '|' + m.size;'''),
        'a,c,1,2|0',
      );
    });

    test('ends without a second pass over a large unchanged collection', () {
      final ms = speed.best('''
        var m = new Map(), s = new Set();
        for (var i = 0; i < 100000; i++) { m.set(i, i); s.add(i); }
        var t = 0;
        for (var k = 0; k < 20; k++) {
          for (const [a, b] of m) t += b;
          for (const v of s) t += v;
        }
        result = t;''');
      speed.report('4M map and set steps', ms);
      expect(ms, lessThan(4000));
    });
  });
}
