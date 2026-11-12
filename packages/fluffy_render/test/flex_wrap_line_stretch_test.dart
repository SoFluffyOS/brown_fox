import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A flex container that wraps stretches each item to the line it stands in,
// not to the container: its lines are sized from their items, then grown by
// `align-content`, and only then are the items stretched. Laying a stretching
// item out at the container's height first made the first line as tall as
// the container and pushed the next line below it. The numbers are headless
// Chrome's.
void main() {
  const css =
      'body { margin: 0; font: 16px/20px sans-serif } '
      '.w { display: flex; flex-wrap: wrap; width: 300px; height: 200px } '
      '.w > div { width: 90px }';

  test('align-content stretch grows each line by its share', () {
    final doc = layoutHtml(
      '<div class="w" style="column-gap:20px"><div id="a1">x</div>'
      '<div id="a2" style="height:30px"></div><div id="a3">y</div>'
      '<div id="a4" style="height:50px"></div></div>',
      css: css,
    );
    expect(doc.rect('a1'), [0, 0, 90, 90]);
    expect(doc.rect('a3'), [0, 90, 90, 110]);
    expect(doc.rect('a4'), [110, 90, 90, 50]);
  });

  test('align-content normal stretches the lines too', () {
    final doc = layoutHtml(
      '<div class="w"><div id="b1">x</div><div style="height:30px"></div>'
      '<div style="height:30px"></div><div id="b4" style="align-self:end">z'
      '</div></div>',
      css: css,
    );
    expect(doc.rect('b1'), [0, 0, 90, 105]);
    expect(doc.rect('b4'), [0, 180, 90, 20]);
  });

  test('growing items stretch to their own line', () {
    final doc = layoutHtml(
      '<div class="w" style="height:120px"><div id="c1" style="flex:1 0 120px">'
      'x</div><div id="c2" style="flex:1 0 120px;align-self:center">y</div>'
      '<div id="c3" style="flex:1 0 120px">z</div></div>',
      css: css,
    );
    expect(doc.rect('c1'), [0, 0, 150, 60]);
    expect(doc.rect('c2'), [150, 20, 150, 20]);
    expect(doc.rect('c3'), [0, 60, 300, 60]);
  });
}
