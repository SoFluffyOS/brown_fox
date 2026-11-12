import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `align-items: last baseline` lines items up by the baseline of their last
// line, as a group pushed to the end of the flex line, beside any items
// aligned by their first baseline. An item with no baseline gives the bottom
// of its border box. Down a column it falls back to flex-end. The numbers
// are headless Chrome's.
void main() {
  const css =
      'body { margin: 0; font: 16px/20px sans-serif } '
      '.f { display: flex; width: 300px } .l { line-height: 0 } '
      'i { display: inline-block; width: 10px }';

  test('items meet at their last baselines at the end of the line', () {
    final doc = layoutHtml(
      '<div class="f" id="c" style="align-items:last baseline">'
      '<div id="c1"><div class="l"><i style="height:20px"></i></div>'
      '<div class="l"><i style="height:10px"></i></div></div>'
      '<div id="c2" style="padding-bottom:7px"><div class="l">'
      '<i style="height:15px"></i></div></div>'
      '<div id="c3" style="height:25px;width:10px"></div>'
      '<div id="c4" class="l" style="align-self:baseline">'
      '<i style="height:12px"></i></div></div>',
      css: css,
    );
    // Last baselines 30, 15 and 25 down meet 30 down; c2's 7px of padding
    // below its own makes the line 37 tall.
    expect(doc.boxOf('c').height, 37);
    expect(doc.boxOf('c1').y, 0);
    expect(doc.boxOf('c2').y, 15);
    expect(doc.boxOf('c3').y, 5);
    expect(doc.boxOf('c4').y, 0);
  });

  test('align-self takes last baseline too', () {
    final doc = layoutHtml(
      '<div class="f"><div id="a" style="align-self:last baseline">'
      '<div class="l"><i style="height:20px"></i></div>'
      '<div class="l"><i style="height:10px"></i></div></div>'
      '<div id="b" style="align-self:last baseline;height:60px;width:10px">'
      '</div></div>',
      css: css,
    );
    // a's last baseline is 30 down, b's its bottom, 60: a moves 30 down.
    expect(doc.boxOf('a').y, 30);
    expect(doc.boxOf('b').y, 0);
  });

  test('a column falls back to flex-end', () {
    final doc = layoutHtml(
      '<div class="f" style="flex-direction:column;align-items:last baseline;'
      'width:200px"><div id="e1" style="width:50px;height:10px"></div></div>',
      css: css,
    );
    expect(doc.boxOf('e1').x, 150);
  });
}
