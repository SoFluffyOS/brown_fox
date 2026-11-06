import 'package:fluffy_js/fluffy_js.dart';
import 'package:test/test.dart';

/// getBoundingClientRect unites the rects that have an area, as Chrome
/// does: a zero-width rect, as the empty line a `<code>` starts on in a
/// `<pre>`, adds nothing.
void main() {
  test('a rect with no width or no height is left out of the union', () {
    final box = DomContext.boundsOf(const [
      (x: 10.0, y: 0.0, width: 0.0, height: 19.0),
      (x: 10.0, y: 24.0, width: 50.0, height: 19.0),
      (x: 60.0, y: 24.0, width: 30.0, height: 0.0),
    ]);
    expect(box, (x: 10.0, y: 24.0, width: 50.0, height: 19.0));
  });

  test('with none that has an area, the first stands', () {
    final box = DomContext.boundsOf(const [
      (x: 5.0, y: 6.0, width: 0.0, height: 19.0),
      (x: 10.0, y: 24.0, width: 0.0, height: 0.0),
    ]);
    expect(box, (x: 5.0, y: 6.0, width: 0.0, height: 19.0));
  });
}
