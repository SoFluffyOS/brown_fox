import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `start` and `end` name the sides of the writing mode, not of the flex
// lines: in a reversed row or column, or reversed wrapping, `end` packs the
// items or lines at the side `flex-start` does, and `start` at the side of
// `flex-end`, as Chrome packs them (starlight's "Next" link, a row-reverse
// justified to `end`, stood at the left of its box). The numbers are
// headless Chrome's.
void main() {
  const css =
      'body { margin: 0 } '
      '.r { display: flex; width: 300px; height: 20px } '
      '.r > div { width: 50px; height: 10px }';

  (double, double) at(String style) {
    final doc = layoutHtml(
      '<div class="r" style="$style"><div id="a"></div><div id="b"></div>'
      '</div>',
      css: css,
    );
    final a = doc.boxOf('a');
    final b = doc.boxOf('b');
    return switch (style.contains('column')) {
      true => (a.y, b.y),
      false => (a.x, b.x),
    };
  }

  test('row-reverse, end: at the right', () {
    expect(at('flex-direction:row-reverse;justify-content:end'), (250, 200));
  });

  test('row-reverse, start: at the left', () {
    expect(at('flex-direction:row-reverse;justify-content:start'), (50, 0));
  });

  test('column-reverse, end: at the bottom', () {
    expect(
      at('flex-direction:column-reverse;justify-content:end;height:100px'),
      (90, 80),
    );
  });

  test('column-reverse, start: at the top', () {
    expect(
      at('flex-direction:column-reverse;justify-content:start;height:100px'),
      (10, 0),
    );
  });

  test('right to left row-reverse, end: at the left', () {
    final doc = layoutHtml(
      '<div class="r" dir="rtl" style="flex-direction:row-reverse;'
      'justify-content:end"><div id="a"></div><div id="b"></div></div>',
      css: css,
    );
    expect((doc.boxOf('a').x, doc.boxOf('b').x), (0, 50));
  });

  test('flex-end and flex-start still follow the reversed line', () {
    expect(at('flex-direction:row-reverse;justify-content:flex-end'), (50, 0));
    expect(
      at('flex-direction:row-reverse;justify-content:flex-start'),
      (250, 200),
    );
  });

  test('wrap-reverse lines aligned to end: at the bottom', () {
    final doc = layoutHtml(
      '<div class="r" style="flex-wrap:wrap-reverse;align-content:end;'
      'height:60px"><div id="a"></div></div>',
      css: css,
    );
    expect(doc.boxOf('a').y, 50);
  });
}
