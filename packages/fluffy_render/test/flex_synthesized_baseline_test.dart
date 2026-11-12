import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An item aligned by its baseline that has none, an empty box or one with no
// text, takes the bottom of its border box as its baseline: it stands on the
// line's baseline instead of at the top of the line. Down a column, baseline
// alignment does not run along the line and falls back to flex-start. The
// numbers are headless Chrome's.
void main() {
  const css =
      'body { margin: 0; font: 16px/20px sans-serif } '
      '.b { display: flex; align-items: baseline; height: 100px }';

  test('boxes without a baseline stand on the line baseline', () {
    final doc = layoutHtml(
      '<div class="b"><div id="d1"></div>'
      '<div id="d2" style="height:30px;width:10px"></div>'
      '<div id="d3"><span style="display:inline-block;height:50px;width:10px">'
      '</span></div></div>',
      css: css,
    );
    expect(doc.rect('d1'), [0, 50, 0, 0]);
    expect(doc.rect('d2'), [0, 20, 10, 30]);
    expect(doc.rect('d3').sublist(0, 2), [10, 0]);
  });

  test('the border box bottom, not the margin box, is the baseline', () {
    final doc = layoutHtml(
      '<div class="b"><div><span style="display:inline-block;height:50px;'
      'width:10px"></span></div><div id="d4" style="margin-top:7px;'
      'padding-bottom:3px;height:20px;width:5px"></div></div>',
      css: css,
    );
    expect(doc.rect('d4'), [10, 27, 5, 23]);
  });

  test('a column aligned by baseline keeps its items at the start', () {
    final doc = layoutHtml(
      '<div style="display:flex;flex-direction:column;align-items:baseline;'
      'width:200px"><div id="e1">col</div>'
      '<div id="e2" style="font-size:30px;line-height:40px">col</div></div>',
      css: css,
    );
    expect(doc.rect('e1').first, 0);
    expect(doc.rect('e2').first, 0);
  });
}
