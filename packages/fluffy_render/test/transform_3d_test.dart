import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

Future<Pixels> render(String html) async {
  final doc = layoutHtml(html, width: 200, height: 100);
  return renderPixels(doc, width: 200, height: 100);
}

const red = 0xFFFF0000;
const white = 0xFFFFFFFF;

/// A 100 by 60 red box with its left edge at 50 and its top at 20.
const box = 'margin:20px 0 0 50px;width:100px;height:60px;background:#ff0000';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('rotateY narrows the box about its center', () async {
    // cos 60deg is a half: 100px wide shows as 50, from 75 to 125.
    final px = await render(
      '<div style="$box;transform:rotateY(60deg)"></div>',
    );
    expect(px.at(80, 50), red);
    expect(px.at(120, 50), red);
    expect(px.at(70, 50), white);
    expect(px.at(130, 50), white);
  });

  test('rotateX shortens the box about its center', () async {
    final px = await render(
      '<div style="$box;transform:rotateX(60deg)"></div>',
    );
    expect(px.at(100, 40), red);
    expect(px.at(100, 30), white);
  });

  test('the rotate property turns about the y axis', () async {
    final px = await render('<div style="$box;rotate:y 60deg"></div>');
    expect(px.at(80, 50), red);
    expect(px.at(70, 50), white);
  });

  test('perspective() makes the near edge taller than the far one', () async {
    // rotateY(45deg) brings the left edge 35px nearer under a 200px
    // perspective: it shows 73px tall at x 57, the right edge 51px at 130.
    final px = await render(
      '<div style="$box;transform:perspective(200px) rotateY(45deg)"></div>',
    );
    expect(px.at(62, 17), red);
    expect(px.at(62, 83), red);
    expect(px.at(126, 22), white);
    expect(px.at(126, 78), white);
    expect(px.at(126, 50), red);
    expect(px.at(140, 50), white);
  });

  test('matrix3d() with a perspective term draws in perspective', () async {
    final px = await render(
      '<div style="$box;transform:matrix3d(0.7071,0,-0.7071,0.003536,'
      '0,1,0,0,0.7071,0,0.7071,-0.003536,0,0,0,1)"></div>',
    );
    expect(px.at(62, 17), red);
    expect(px.at(126, 22), white);
  });

  test('a flat parent draws its turned child into its own plane', () async {
    // Each eighth turn narrows by cos 45deg: half the width is left.
    final px = await render(
      '<div style="margin:20px 0 0 50px;width:100px;height:60px;transform:rotateY(45deg)">'
      '<div style="width:100px;height:60px;background:#ff0000;transform:rotateY(45deg)"></div>'
      '</div>',
    );
    expect(px.at(100, 50), red);
    expect(px.at(80, 50), red);
    expect(px.at(70, 50), white);
  });

  test('a hit lands on the box where rotateY drew it', () {
    final doc = layoutHtml(
      '<div id="a" style="$box;transform:rotateY(60deg)"></div>',
      width: 200,
      height: 100,
    );
    final hits = InteractionController(doc);
    expect(hits.hitTest(80, 50, 0), doc.byId('a'));
    expect(hits.hitTest(70, 50, 0), isNot(doc.byId('a')));
  });

  test('a hit lands through a perspective transform', () {
    final doc = layoutHtml(
      '<div id="a" style="$box;transform:perspective(200px) rotateY(45deg)">'
      '</div>',
      width: 200,
      height: 100,
    );
    final hits = InteractionController(doc);
    expect(hits.hitTest(62, 17, 0), doc.byId('a'));
    expect(hits.hitTest(126, 22, 0), isNot(doc.byId('a')));
  });

  test('a box turned edge on is not hit', () {
    final doc = layoutHtml(
      '<div id="a" style="$box;transform:rotateY(90deg)"></div>',
      width: 200,
      height: 100,
    );
    final hits = InteractionController(doc);
    expect(hits.hitTest(100, 50, 0), isNot(doc.byId('a')));
  });
}
