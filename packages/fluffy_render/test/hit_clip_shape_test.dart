import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

const int _red = 0xFFFF0000;
const int _white = 0xFFFFFFFF;

/// A pointer meets a box only inside what its clip-path, its `clip` and its
/// rounded corners leave of it, and meets what the box holds only there too,
/// as Chrome's elementFromPoint() does (probes t943, t945). Each page has a
/// grey `#o` under the box tested.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const outer = 'position:absolute;left:0;top:0;width:200px;height:200px';
  const box = 'width:100px;height:100px;background:red';

  String hit(String inner, double x, double y) {
    final doc = layoutHtml(
      '<div id="o" style="$outer">$inner</div>',
      css: 'body { margin: 0 }',
    );
    final node = HitTester(doc.layout).hitTest(x, y);
    return doc.layout.arena.attribute(node, Atoms.idAttr) ?? '';
  }

  test('clip-path shapes leave the pointer to what is under them', () {
    const inset = '<div id="b" style="$box;clip-path:inset(20px)"></div>';
    expect(hit(inset, 5, 5), 'o');
    expect(hit(inset, 50, 50), 'b');
    const circle = '<div id="b" style="$box;clip-path:circle(50%)"></div>';
    expect(hit(circle, 5, 5), 'o');
    expect(hit(circle, 50, 50), 'b');
    const polygon =
        '<div id="b" style="$box;clip-path:polygon(0 0,100% 0,0 100%)"></div>';
    expect(hit(polygon, 90, 90), 'o');
    expect(hit(polygon, 10, 10), 'b');
  });

  test('what a clipped box holds is clipped with it', () {
    const inner =
        '<div id="b" style="$box;clip-path:inset(30px)">'
        '<div id="c" style="position:absolute;left:0;top:0;width:40px;'
        'height:40px"></div><div id="d" style="width:150px;height:50px">'
        '</div></div>';
    expect(hit(inner, 10, 10), 'o');
    expect(hit(inner, 35, 35), 'c');
    expect(hit(inner, 120, 40), 'o');
  });

  test('the shape is cut before the box is transformed', () {
    const turned =
        '<div id="b" style="$box;clip-path:inset(0 0 50% 0);'
        'transform:rotate(180deg)"></div>';
    expect(hit(turned, 50, 20), 'o');
    expect(hit(turned, 50, 80), 'b');
  });

  test('a reference box places the shape', () {
    const content =
        '<div id="b" style="width:60px;height:60px;padding:20px;'
        'background:red;clip-path:inset(0) content-box"></div>';
    expect(hit(content, 10, 10), 'o');
    expect(hit(content, 50, 50), 'b');
  });

  test('clip cuts an absolutely positioned box', () {
    const cut =
        '<div id="b" style="$box;position:absolute;'
        'clip:rect(20px,80px,80px,20px)"></div>';
    expect(hit(cut, 10, 10), 'o');
    expect(hit(cut, 50, 50), 'b');
  });

  test('rounded corners are not there for the pointer', () {
    const round = '<div id="b" style="$box;border-radius:50px"></div>';
    expect(hit(round, 5, 5), 'o');
    expect(hit(round, 50, 50), 'b');
    const clipping =
        '<div id="b" style="$box;border-radius:50px;overflow:hidden">'
        '<div id="c" style="width:100px;height:100px"></div></div>';
    expect(hit(clipping, 5, 5), 'o');
    expect(hit(clipping, 50, 50), 'c');
  });

  test('a shape with a reference box is painted cut', () async {
    final doc = layoutHtml(
      '<div style="width:60px;height:60px;padding:20px;background:red;'
      'clip-path:circle(50%) content-box"></div>',
      css: 'body { margin: 0 }',
    );
    final px = await renderPixels(doc, width: 200, height: 100);
    expect(px.at(5, 50), _white);
    expect(px.at(50, 50), _red);
  });
}
