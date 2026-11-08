import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A background image fills the box's rect snapped to whole pixels, each edge
// on the nearest, as its color does and as Chrome draws both: no row half
// covered at a fractional edge. The colours are headless Chrome's. A heading
// that clips its gradient to its text left a faint line at its bottom edge
// (Open Props' hero).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> render(String box) {
    final doc = layoutHtml(
      '<div style="position:absolute;left:0;$box;'
      'background:linear-gradient(#ff0000,#ff0000)"></div>',
      css: 'body { margin: 0 }',
      width: 60,
      height: 30,
    );
    return renderPixels(doc, width: 60, height: 30);
  }

  test('an edge past the middle of a pixel takes all of it', () async {
    final px = await render('top:0;width:20.5px;height:10.5px');
    expect(px.at(5, 10), 0xFFFF0000);
    expect(px.at(20, 5), 0xFFFF0000);
    expect(px.at(5, 11), 0xFFFFFFFF);
  });

  test('an edge short of the middle of a pixel leaves it', () async {
    final px = await render('top:0.6px;width:20px;height:10.6px');
    expect(px.at(5, 0), 0xFFFFFFFF);
    expect(px.at(5, 1), 0xFFFF0000);
    expect(px.at(5, 10), 0xFFFF0000);
    expect(px.at(5, 11), 0xFFFFFFFF);
  });
}
