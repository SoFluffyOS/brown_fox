import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The space between a cell's text and an inline box in it is the cell's
// own text: it stands on the line as the cell's text does, not raised or
// lowered by the cell's `vertical-align: middle`, which places the cell's
// content, not its text. A cell whose borders collapse is laid out in a
// style of its own, so the space was written in the cell's style as an
// inline box would be, and lowered by half the x-height (W3C spec tables:
// every row with a link 0.77px too tall, 77% of the page moved). The
// sizes are headless Chrome's: the cell is as tall as one of plain text.
void main() {
  const css =
      'body { margin: 0; font: 16px/24px sans-serif } '
      'table { border-collapse: collapse; border: hidden; width: 300px } '
      'td { padding: 8px 16px; border-top: 1px solid silver }';

  test('a collapsed cell with text and a box is as tall as plain text', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><table><tr><td id="a">Use <span>natural size</span>'
      '</td></tr></table><table><tr><td id="b">Use natural size</td></tr>'
      '</table>',
      css: css,
    );
    expect(doc.boxOf('a').height, doc.boxOf('b').height);
    expect(doc.boxOf('a').height, 40);
  });
}
