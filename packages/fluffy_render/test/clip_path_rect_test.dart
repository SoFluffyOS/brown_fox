import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

const int _red = 0xFFFF0000;
const int _white = 0xFFFFFFFF;

/// The `xywh()` and `rect()` shapes of `clip-path` cut a box as Chrome cuts
/// it, for the pointer and when painted (probes t945, t964): `xywh()` by a
/// position and a size, `rect()` by edges from the top left corner with
/// `auto` at the box's own edge, either with rounded corners.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const outer = 'position:absolute;left:0;top:0;width:200px;height:200px';
  const box = 'width:100px;height:100px;background:red';

  String hit(String clip, double x, double y) {
    final doc = layoutHtml(
      '<div id="o" style="$outer"><div id="b" style="$box;clip-path:$clip">'
      '</div></div>',
      css: 'body { margin: 0 }',
    );
    final node = HitTester(doc.layout).hitTest(x, y);
    return doc.layout.arena.attribute(node, Atoms.idAttr) ?? '';
  }

  test('xywh() places a rectangle by its corner and size', () {
    const clip = 'xywh(10px 10px 30px 30px)';
    expect(hit(clip, 5, 5), 'o');
    expect(hit(clip, 20, 20), 'b');
    expect(hit(clip, 45, 30), 'o');
    const percent = 'xywh(20% 30% 50% 40%)';
    expect(hit(percent, 25, 35), 'b');
    expect(hit(percent, 15, 35), 'o');
    expect(hit(percent, 75, 50), 'o');
  });

  test('rect() places one by its edges, auto at the box edge', () {
    const clip = 'rect(10px 50px 50px 10px)';
    expect(hit(clip, 5, 5), 'o');
    expect(hit(clip, 20, 20), 'b');
    expect(hit(clip, 55, 30), 'o');
    const auto = 'rect(10px auto 50% auto)';
    expect(hit(auto, 5, 20), 'b');
    expect(hit(auto, 95, 20), 'b');
    expect(hit(auto, 50, 5), 'o');
    expect(hit(auto, 50, 60), 'o');
    expect(hit('rect(60px 20px 20px 60px)', 30, 30), 'o');
  });

  test('both round their corners', () {
    expect(hit('xywh(0 0 100% 100% round 40px)', 5, 5), 'o');
    expect(hit('xywh(0 0 100% 100% round 40px)', 50, 3), 'b');
    expect(hit('rect(0 100% 100% 0 round 40px)', 5, 5), 'o');
    expect(hit('rect(0 100% 100% 0 round 40px)', 50, 50), 'b');
  });

  test('and are painted cut', () async {
    final doc = layoutHtml(
      '<div style="$box;clip-path:xywh(10px 10px 30px 30px)"></div>',
      css: 'body { margin: 0 }',
    );
    final px = await renderPixels(doc, width: 200, height: 100);
    expect(px.at(5, 5), _white);
    expect(px.at(20, 20), _red);
    expect(px.at(60, 60), _white);
  });
}
