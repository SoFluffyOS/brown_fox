import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

void main() {
  test('integer arithmetic loops stay fast with the 2^53 checks', () {
    const source = '''
      function run(n) {
        var s = 0, a = 1;
        for (var i = 1; i < n; i++) {
          a = (a * 7) % 1000003;
          s = s + i * 3 - a * 2 + i * i;
        }
        return s;
      }
      result = run(1500000);
    ''';
    var best = double.infinity;
    final watch = Stopwatch();
    for (var round = 0; round < 4; round++) {
      final js = JsHarness();
      watch
        ..reset()
        ..start();
      final value = js.run(source);
      watch.stop();
      expect(value, isA<num>());
      final ms = watch.elapsedMicroseconds / 1000;
      if (ms < best) best = ms;
    }
    // ignore: avoid_print
    print('1.5M iterations of integer math: ${best.toStringAsFixed(0)} ms');
    expect(best, lessThan(2500));
  });
}
