import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart';

void main() {
  test('arrays built by natives accept any value afterwards', () {
    final js = JsHarness();
    expect(
      js.run('''
        const short = 'a b c'.split(' ');
        short.push(1, null, {});
        const long = 'x'.repeat(200).split('');
        long.push(7);
        result = [short.length, long.length, long[200]].join();'''),
      '6,201,7',
    );
  });

  test('creating many small arrays through natives stays quick', () {
    final ms = best('''
      var s = 0, text = 'the quick brown fox';
      for (var i = 0; i < 60000; i++) { s += text.split(' ').length; }
      var m = new Map(); for (var i = 0; i < 100; i++) m.set('k' + i, i);
      for (var k = 0; k < 600; k++) for (const e of m) s += e[1];
      result = s;''');
    report('60k splits and 60k entry pairs', ms);
    expect(ms, lessThan(1500));
  });
}
