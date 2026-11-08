import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The text a `::before` generates, even an empty string, is an item of the
// generated box when that box is a grid container, as when it is a flex
// container: a box with no lines whose baseline is its bottom edge. A 5px
// square on the baseline after it shows where that baseline is; the offsets
// and line heights are headless Chrome's.
void main() {
  const css =
      '.d { font-size: 0; line-height: 0 } '
      '.m { display: inline-block; width: 5px; height: 5px } '
      '.y::before { content: ""; display: inline-grid; width: 22px; '
      'height: 22px; border: 2px solid }';

  (double, double) measure(String inside) {
    final doc = layoutHtml(
      '<div class="d" id="d">$inside<span class="m" id="m"></span></div>',
      css: css,
    );
    final line = doc.boxOf('d');
    return (doc.boxOf('m').y - line.y, line.height);
  }

  test('the empty text a ::before generates stretches across its row', () {
    expect(measure('<span class="y"></span>'), (19, 26));
  });

  test('the empty text a ::before generates aligned to the start is an '
      'empty line at the top', () {
    expect(
      measure(
        '<style>.s::before { align-items: start }</style>'
        '<span class="y s"></span>',
      ),
      (0, 29),
    );
  });
}
