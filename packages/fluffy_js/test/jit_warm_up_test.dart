import 'package:fluffy_js/fluffy_js.dart';
import 'package:test/test.dart';

void main() {
  test('the warm-up runs its script once per isolate, quickly after that', () {
    final first = Stopwatch()..start();
    expect(JitWarmUp.run(), isTrue);
    first.stop();
    final again = Stopwatch()..start();
    expect(JitWarmUp.run(), isFalse);
    again.stop();
    expect(again.elapsedMicroseconds, lessThan(1000));
    // The first run compiles the engine's own code in a JIT, so its bound
    // is loose; it must still finish well inside a page load.
    expect(first.elapsedMilliseconds, lessThan(2000));
  });
}
