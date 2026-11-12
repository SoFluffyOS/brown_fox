import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A flex row sizes an item with a ratio through it: a box with
// `aspect-ratio` and no width takes the width its stretched height gives,
// and the least an item with a ratio shrinks to (its automatic minimum) is
// the width its height gives through the ratio, a stretched height too,
// not the picture's natural width. The numbers are headless Chrome's.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css = 'body { margin: 0 } .f { display: flex; width: 300px }';

  test('an aspect-ratio box takes its width from its stretched height', () {
    final doc = layoutHtml(
      '<div class="f" style="height:60px">'
      '<div id="n1" style="aspect-ratio:2;height:40px;flex:1 1 0"></div>'
      '<div id="n2" style="aspect-ratio:1/1;flex:0 0 auto"></div>'
      '<div id="n3" style="flex:1"></div></div>',
      css: css,
    );
    expect(doc.rect('n1'), [0, 0, 120, 40]);
    expect(doc.rect('n2'), [120, 0, 60, 60]);
    expect(doc.rect('n3'), [180, 0, 120, 60]);
  });

  test('an aspect-ratio box shrinks no narrower than its ratio asks', () {
    final doc = layoutHtml(
      '<div class="f" style="height:40px;width:100px">'
      '<div id="p1" style="aspect-ratio:3;flex:1 1 0"></div>'
      '<div id="p2" style="flex:1 1 0"></div></div>',
      css: css,
    );
    expect(doc.boxOf('p1').width, 120);
    expect(doc.boxOf('p2').width, 0);
  });

  test('a picture stretched in a row shrinks to the width of its height', () {
    final doc = layoutHtml(
      '<div class="f" style="height:50px"><canvas id="m1" style="flex:1 1 0" '
      'width="200" height="100"></canvas><div id="m3" style="flex:1 1 0">'
      '</div></div>'
      '<div class="f" style="height:50px;width:100px"><canvas id="r1" '
      'style="flex:1 1 0" width="200" height="100"></canvas>'
      '<div style="flex:1 1 0"></div></div>',
      css: css,
    );
    expect(doc.rect('m1'), [0, 0, 150, 50]);
    expect(doc.boxOf('m3').width, 150);
    expect(doc.boxOf('r1').width, 100);
  });
}
