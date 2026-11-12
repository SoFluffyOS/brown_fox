import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// In a flex container that wraps in reverse, the cross start of every line
// is its far side: the bottom of a row's line, the right of a column's. An
// item aligned flex-start, or one that would stretch but has a size of its
// own, stands there; flex-end is the near side. `start` names the side of the
// writing mode and stays at the top. The numbers are headless Chrome's.
void main() {
  const css = 'body { margin: 0 } .f { display: flex; width: 300px }';

  test('rows: items stand at the bottom of their lines', () {
    final doc = layoutHtml(
      '<div class="f" style="flex-wrap:wrap-reverse;height:100px">'
      '<div id="d1" style="width:120px;height:30px"></div>'
      '<div id="d2" style="width:120px;height:30px;margin-top:5px"></div>'
      '<div id="d3" style="width:120px;height:20px"></div>'
      '<div id="d4" style="width:120px;height:30px;margin-bottom:8px"></div>'
      '</div>',
      css: css,
    );
    expect(doc.boxOf('d1').y, 70);
    expect(doc.boxOf('d2').y, 70);
    expect(doc.boxOf('d3').y, 31.5);
    expect(doc.boxOf('d4').y, 13.5);
  });

  test('flex-start is the far side, start the top', () {
    final doc = layoutHtml(
      '<div class="f" style="flex-wrap:wrap-reverse;align-items:flex-start">'
      '<div id="g1" style="width:200px;height:40px"></div>'
      '<div id="g2" style="width:200px;height:30px"></div>'
      '<div id="g3" style="width:50px;height:10px"></div>'
      '<div id="g4" style="width:50px;height:10px;align-self:start"></div>'
      '<div id="g5" style="width:50px;height:10px;align-self:flex-end"></div>'
      '</div>',
      css: css,
    );
    expect(doc.boxOf('g1').y, 40);
    expect(doc.boxOf('g3').y, 30);
    expect(doc.boxOf('g4').y, 10);
    expect(doc.boxOf('g5').y, 0);
  });

  test('columns: items stand at the right of their lines', () {
    final doc = layoutHtml(
      '<div class="f" style="flex-direction:column;flex-wrap:wrap-reverse;'
      'height:100px"><div id="h1" style="width:60px;height:30px"></div>'
      '<div style="width:60px;height:30px"></div>'
      '<div style="width:60px;height:30px"></div>'
      '<div id="h4" style="width:60px;height:30px"></div></div>',
      css: css,
    );
    expect(doc.boxOf('h1').x, 240);
    expect(doc.boxOf('h4').x, 90);
  });
}
