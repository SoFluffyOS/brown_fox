import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A grid item with a set min-width brings that, not its content, to the
// least size of an `auto` or `1fr` track, as in Chrome; picocss.com gives
// the items of its docs grid `min-width: 0`, so a long line of code in the
// middle column scrolls instead of pushing the table of contents away.
void main() {
  const css =
      '.g { display: grid; width: 500px; '
      'grid-template-columns: 100px 1fr 100px } '
      'pre { overflow: auto; margin: 0 }';
  final long = 'x' * 80;

  test('min-width: 0 lets a 1fr column shrink below its content', () {
    final doc = layoutHtml(
      '<div class="g"><div>a</div><div id="m" style="min-width: 0">'
      '<pre>$long</pre></div><div id="r">c</div></div>',
      css: css,
    );
    expect(doc.boxOf('m').width, 300);
    expect(doc.boxOf('r').x, 400);
  });

  test('a set min-width is the least the column takes', () {
    final doc = layoutHtml(
      '<div class="g" style="grid-template-columns: 100px minmax(auto, 50px)">'
      '<div>a</div><div id="m" style="min-width: 120px">b</div></div>',
      css: css,
    );
    expect(doc.boxOf('m').width, 120);
  });

  test('without a min-width the content still holds the column open', () {
    final doc = layoutHtml(
      '<div class="g"><div>a</div><div id="m"><pre>$long</pre></div>'
      '<div>c</div></div>',
      css: css,
    );
    expect(doc.boxOf('m').width, 800);
  });
}
