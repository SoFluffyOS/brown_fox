import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A box that clips its overflow without rounded corners cuts on whole
// pixels, each edge on the nearest, as Chrome snaps the clip: a pixel row
// the edge crosses is in or out, never half covered. The colours are
// headless Chrome's.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> render(String box) {
    final doc = layoutHtml(
      '<div style="position:absolute;left:0;$box;overflow:hidden">'
      '<div style="width:50px;height:50px;background:#f00"></div></div>',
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
