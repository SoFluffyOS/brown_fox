import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A percentage row-gap is of the flex container's height, not its width,
// and comes to nothing while that height is not known. The numbers are
// headless Chrome's.
void main() {
  const css =
      'body { margin: 0 } .f { display: flex; width: 300px } '
      '.f > div { height: 20px }';

  test('between wrapped rows, of the set height', () {
    final doc = layoutHtml(
      '<div class="f" style="flex-wrap:wrap;height:200px;row-gap:5%;'
      'align-content:flex-start"><div style="width:200px"></div>'
      '<div id="b2" style="width:200px"></div></div>',
      css: css,
    );
    expect(doc.boxOf('b2').y, 30);
  });

  test('between wrapped rows of an unset height, nothing', () {
    final doc = layoutHtml(
      '<div class="f" id="k" style="flex-wrap:wrap;row-gap:5%">'
      '<div style="width:200px"></div><div id="k2" style="width:200px"></div>'
      '</div>',
      css: css,
    );
    expect(doc.boxOf('k2').y, 20);
    expect(doc.boxOf('k').height, 40);
  });

  test('down a column, of its height', () {
    final doc = layoutHtml(
      '<div class="f" style="flex-direction:column;height:200px;row-gap:10%">'
      '<div></div><div id="o2"></div></div>',
      css: css,
    );
    expect(doc.boxOf('o2').y, 40);
  });
}
