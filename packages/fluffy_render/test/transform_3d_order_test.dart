import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

const red = 0xFFFF0000;
const blue = 0xFF0000FF;

/// A 100 by 60 box with its left edge at 50 and its top at 20.
const place = 'margin:20px 0 0 50px;width:100px;height:60px';
const fill = 'width:100px;height:60px';
const cell = 'position:absolute;inset:0';

/// A ring of four cells about a turning carousel, the nearest written
/// first, so tree order alone would draw the farthest over it.
String ring(String turn) =>
    '<div style="$place;perspective:500px">'
    '<div style="$fill;position:relative;transform-style:preserve-3d;'
    'transform:translateZ(-100px) rotateY($turn)">'
    '<div id="n" style="$cell;background:#ff0000;'
    'transform:rotateY(0deg) translateZ(100px)"></div>'
    '<div id="e" style="$cell;background:#00ff00;'
    'transform:rotateY(90deg) translateZ(100px)"></div>'
    '<div id="s" style="$cell;background:#0000ff;'
    'transform:rotateY(180deg) translateZ(100px)"></div>'
    '<div id="w" style="$cell;background:#ffff00;'
    'transform:rotateY(270deg) translateZ(100px)"></div>'
    '</div></div>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a shared 3D space is drawn far to near', () async {
    final doc = layoutHtml(ring('10deg'), width: 200, height: 100);
    final front = await renderPixels(doc, width: 200, height: 100);
    expect(front.at(100, 50), red);
    final turned = layoutHtml(ring('190deg'), width: 200, height: 100);
    final back = await renderPixels(turned, width: 200, height: 100);
    expect(back.at(100, 50), blue);
  });

  test('a hit in a shared 3D space lands on the nearest box', () {
    final doc = layoutHtml(ring('10deg'), width: 200, height: 100);
    expect(InteractionController(doc).hitTest(100, 50, 0), doc.byId('n'));
    final turned = layoutHtml(ring('190deg'), width: 200, height: 100);
    expect(
      InteractionController(turned).hitTest(100, 50, 0),
      turned.byId('s'),
    );
  });

  test('a hit meets a box through the turns of the space it shares', () {
    // The two turns cancel: the child stands flat at full width, where a
    // pointer met on the turned parent's plane first would miss it.
    final doc = layoutHtml(
      '<div style="$place;transform:rotateY(60deg);'
      'transform-style:preserve-3d">'
      '<div id="a" style="$fill;transform:rotateY(-60deg)"></div></div>',
      width: 200,
      height: 100,
    );
    final hits = InteractionController(doc);
    expect(hits.hitTest(55, 50, 0), doc.byId('a'));
    expect(hits.hitTest(145, 50, 0), doc.byId('a'));
  });

  test('a hidden back face is not hit, the face turned to the viewer is', () {
    String card(String turn) =>
        '<div style="$place;perspective:400px">'
        '<div id="c" style="$fill;position:relative;'
        'transform-style:preserve-3d;transform:$turn">'
        '<div id="f" style="$cell;backface-visibility:hidden"></div>'
        '<div id="b" style="$cell;backface-visibility:hidden;'
        'transform:rotateY(180deg)"></div>'
        '</div></div>';
    final front = layoutHtml(card('none'), width: 200, height: 100);
    expect(InteractionController(front).hitTest(100, 50, 0), front.byId('f'));
    final flipped = layoutHtml(
      card('rotateY(180deg)'),
      width: 200,
      height: 100,
    );
    expect(
      InteractionController(flipped).hitTest(100, 50, 0),
      flipped.byId('b'),
    );
  });
}
