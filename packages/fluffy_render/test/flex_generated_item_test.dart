import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The text a `::before` makes, even an empty string, is an item of the
// generated box when that box is a flex container: a box with no lines whose
// baseline is its bottom edge. A 5px square on the baseline after it shows
// where that baseline is; the offsets are headless Chrome's. A checkbox drawn
// as `label::before { content: ""; display: inline-flex }` stands on the line
// this way (hasguide's "Show caption" boxes 25px high, not 27).
void main() {
  const css =
      '.d { font-size: 0; line-height: 0 } '
      '.x::before { content: ""; display: inline-flex; width: 22px; '
      'height: 22px; border: 2px solid } '
      '.m { display: inline-block; width: 5px; height: 5px }';

  (double, double) measure(String before) {
    final doc = layoutHtml(
      '<style>.x::before { $before }</style>'
      '<div class="d" id="d"><span class="x"></span>'
      '<span class="m" id="m"></span></div>',
      css: css,
    );
    final line = doc.boxOf('d');
    return (doc.boxOf('m').y - line.y, line.height);
  }

  test('stretched across the box, its bottom is the bottom of the content '
      'box', () {
    expect(measure(''), (19, 26));
  });

  test('aligned to the start, it is an empty line at the top', () {
    expect(measure('align-items: flex-start'), (0, 29));
  });

  test('down a column, it is an empty line at the top', () {
    expect(measure('flex-direction: column'), (0, 29));
  });

  test('aligned to the end, its bottom is the bottom of the content box', () {
    expect(measure('align-items: flex-end'), (19, 26));
  });

  test('white space is an item too', () {
    expect(measure('content: " "'), (19, 26));
  });

  test('an empty element is no item: its box bottom is its baseline', () {
    final doc = layoutHtml(
      '<div class="d" id="d"><span style="display:inline-flex;width:22px;'
      'height:22px;border:2px solid"></span>'
      '<span class="m" id="m"></span></div>',
      css: css,
    );
    expect(doc.boxOf('m').y - doc.boxOf('d').y, 21);
  });
}
