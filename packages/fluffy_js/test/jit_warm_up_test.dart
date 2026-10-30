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

  test('the document warm-up runs every DOM call it makes without an error, '
      'so each class it means to show the loop reaches it', () {
    expect(JitWarmUp.runDocument(), isEmpty);
  });

  test('the document warm-up script reaches nodes, collections, events, '
      'observers and timers', () {
    for (final call in [
      'querySelectorAll',
      'getBoundingClientRect',
      'MutationObserver',
      'IntersectionObserver',
      'ResizeObserver',
      'CustomEvent',
      'setTimeout',
      'requestAnimationFrame',
      'FormData',
      'createElementNS',
    ]) {
      expect(JitWarmUp.domScript, contains(call));
    }
  });
}
