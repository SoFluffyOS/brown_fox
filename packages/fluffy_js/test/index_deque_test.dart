import 'package:fluffy_js/src/dom/index_deque.dart';
import 'package:test/test.dart';

void main() {
  test('it matches a plain list through random inserts and removals', () {
    var seed = 7;
    int next(int bound) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed % bound;
    }

    final plain = <int>[1, 2, 3];
    final deque = IndexDeque.of(plain);
    for (var step = 0; step < 5000; step++) {
      final grow = plain.isEmpty || next(5) < 3;
      switch (grow) {
        case true:
          final index = switch (next(4)) {
            0 => 0,
            1 => plain.length,
            _ => next(plain.length + 1),
          };
          plain.insert(index, step);
          deque.insert(index, step);
        case false:
          final index = switch (next(4)) {
            0 => 0,
            1 => plain.length - 1,
            _ => next(plain.length),
          };
          expect(deque.removeAt(index), plain.removeAt(index));
      }
      expect(deque.length, plain.length);
      if (step % 50 == 0) expect(deque, plain);
    }
    expect(deque, plain);
    expect(deque.indexOf(plain.last), plain.length - 1);
  });

  test('prepending thousands of items stays linear', () {
    final deque = IndexDeque.of(const []);
    final watch = Stopwatch()..start();
    for (var index = 0; index < 100000; index++) {
      deque.insert(0, index);
    }
    for (var index = 0; index < 50000; index++) {
      deque.removeAt(deque.length - 1);
    }
    expect(deque.length, 50000);
    expect(deque.first, 99999);
    expect(watch.elapsedMilliseconds, lessThan(1000));
  });

  test('indexes outside the list are rejected', () {
    final deque = IndexDeque.of(const [4, 5]);
    expect(() => deque[2], throwsRangeError);
    expect(() => deque.insert(3, 1), throwsRangeError);
    expect(() => deque.removeAt(-1), throwsRangeError);
  });
}
