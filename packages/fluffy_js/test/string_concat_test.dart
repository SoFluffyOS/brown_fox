import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

/// Milliseconds the best of [runs] takes to run [source].
int _best(String source, {int runs = 3}) {
  var best = 1 << 30;
  for (var run = 0; run < runs; run++) {
    final js = JsHarness()..vm.fuel = 1 << 40;
    final watch = Stopwatch()..start();
    js.run(source);
    best = watch.elapsedMilliseconds < best ? watch.elapsedMilliseconds : best;
  }
  return best;
}

void main() {
  group('repeated concatenation is linear', () {
    const budgetMs = 1000;

    test('global variable', () {
      final took = _best('''
        var s = '';
        for (var i = 0; i < 200000; i++) { s += 'ab'; }
        result = s.length;
      ''');
      expect(took, lessThan(budgetMs));
    });

    test('function local', () {
      final took = _best('''
        function build() {
          let s = '';
          for (let i = 0; i < 200000; i++) { s += 'ab'; }
          return s;
        }
        result = build().length;
      ''');
      expect(took, lessThan(budgetMs));
    });

    test('captured variable', () {
      final took = _best('''
        let s = '';
        function build() {
          let out = '';
          const add = (piece) => { out += piece; };
          for (let i = 0; i < 200000; i++) add('ab');
          return out;
        }
        result = build().length;
      ''');
      expect(took, lessThan(budgetMs));
    });
  });
}
