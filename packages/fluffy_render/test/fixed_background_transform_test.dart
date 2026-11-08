import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A background-attachment: fixed layer is placed against the viewport, but
// against the box when the box or one around it is transformed or will be,
// as Chrome places it: a gradient from red to blue across a box 300px into
// the page starts red at the box's left edge then, purple without. The
// colours are near headless Chrome's. Open Props' hero words slide in with a
// transform and start their gradient at their own left edges.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<int> leftOf(String box, {String around = ''}) async {
    final doc = layoutHtml(
      '<div style="position:absolute;left:300px;top:0;$around">'
      '<div style="width:200px;height:20px;$box;'
      'background:linear-gradient(to right,#ff0000,#0000ff) fixed"></div>'
      '</div>',
      css: 'body { margin: 0 }',
      width: 640,
      height: 40,
    );
    final px = await renderPixels(doc, width: 640, height: 40);
    return px.at(301, 10);
  }

  int red(int color) => (color >> 16) & 0xFF;

  test('against the viewport it is purple at the box edge', () async {
    expect(red(await leftOf('')), inInclusiveRange(120, 150));
  });

  test('a transformed box places it against itself', () async {
    expect(red(await leftOf('transform:translateY(0)')), greaterThan(240));
  });

  test('a box that will be transformed places it against itself', () async {
    expect(red(await leftOf('will-change:transform')), greaterThan(240));
  });

  test('a transformed box around places it against its box', () async {
    expect(
      red(await leftOf('', around: 'transform:translateX(0)')),
      greaterThan(240),
    );
  });
}
