import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Pixels> render(String html, {String css = ''}) async {
  final doc = layoutHtml(html, css: css, width: 200, height: 100);
  return renderPixels(doc, width: 200, height: 100);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const box = 'width:20px;height:20px;background:#ff0000';

  test('translate moves the painted box', () async {
    final px = await render(
      '<div style="$box;transform:translate(50px, 10px)"></div>',
    );
    expect(px.at(60, 20), 0xFFFF0000);
    expect(px.at(10, 10), 0xFFFFFFFF);
  });

  test('translate percentages are of the box itself', () async {
    final px = await render(
      '<div style="margin-left:60px;$box;transform:translateX(-100%)"></div>',
    );
    expect(px.at(50, 10), 0xFFFF0000);
    expect(px.at(70, 10), 0xFFFFFFFF);
  });

  test('translate takes calc() mixing a percentage and a length', () async {
    final px = await render(
      '<div style="margin:40px 0 0 40px;$box;'
      'transform:translateY(calc(-100% - 10px))"></div>',
    );
    expect(px.at(50, 12), 0xFFFF0000);
    expect(px.at(50, 35), 0xFFFFFFFF);
  });

  test('translate takes calc() through a custom property', () async {
    final px = await render(
      '<div style="--gap:1em;font-size:10px;margin:40px 0 0 40px;$box;'
      'transform:translate(calc(100% + var(--gap)), 0)"></div>',
    );
    expect(px.at(75, 45), 0xFFFF0000);
    expect(px.at(55, 45), 0xFFFFFFFF);
  });

  test('a box translated off the top by calc() is not hit', () {
    final doc = layoutHtml(
      '<a id="skip" style="position:fixed;top:30px;left:0;$box;'
      'transform:translateY(calc(-100% - 20px))">skip</a>',
      width: 200,
      height: 100,
    );
    final hits = InteractionController(doc);
    expect(hits.hitTest(10, 15, 0), isNot(doc.byId('skip')));
  });

  test('scale grows the box about its center', () async {
    final px = await render(
      '<div style="margin:40px 0 0 40px;$box;transform:scale(2)"></div>',
    );
    expect(px.at(35, 45), 0xFFFF0000);
    expect(px.at(65, 65), 0xFFFF0000);
    expect(px.at(25, 45), 0xFFFFFFFF);
    expect(px.at(75, 75), 0xFFFFFFFF);
  });

  test('rotate turns a bar about its center', () async {
    final px = await render(
      '<div style="margin:30px 0 0 60px;width:60px;height:10px;background:#0000ff;transform:rotate(90deg)"></div>',
    );
    expect(px.at(90, 35), 0xFF0000FF);
    expect(px.at(90, 55), 0xFF0000FF);
    expect(px.at(65, 35), 0xFFFFFFFF);
  });

  test('transform-origin changes the pivot', () async {
    final px = await render(
      '<div style="margin:40px 0 0 40px;$box;transform-origin:top left;transform:scale(2)"></div>',
    );
    expect(px.at(75, 75), 0xFFFF0000);
    expect(px.at(35, 35), 0xFFFFFFFF);
  });

  test('the translate property moves the painted box', () async {
    final px = await render('<div style="$box;translate:50px 10px"></div>');
    expect(px.at(60, 20), 0xFFFF0000);
    expect(px.at(10, 10), 0xFFFFFFFF);
  });

  test('the rotate property turns a bar about its center', () async {
    final px = await render(
      '<div style="margin:30px 0 0 60px;width:60px;height:10px;background:#0000ff;rotate:90deg"></div>',
    );
    expect(px.at(90, 55), 0xFF0000FF);
    expect(px.at(65, 35), 0xFFFFFFFF);
  });

  test('the scale property takes a number or a percentage', () async {
    final px = await render(
      '<div style="margin:40px 0 0 40px;$box;scale:200%"></div>',
    );
    expect(px.at(35, 45), 0xFFFF0000);
    expect(px.at(25, 45), 0xFFFFFFFF);
  });

  test('translate applies before transform, outside it', () async {
    // translate(50px) scale(2): the box doubles about its center to 30..70,
    // then moves 50px to 80..120; the other way round it would move 100px.
    final px = await render(
      '<div style="margin:40px 0 0 40px;$box;translate:50px;transform:scale(2)"></div>',
    );
    expect(px.at(85, 50), 0xFFFF0000);
    expect(px.at(115, 50), 0xFFFF0000);
    expect(px.at(140, 50), 0xFFFFFFFF);
  });

  test('a hit lands where the translate property put the box', () {
    final doc = layoutHtml(
      '<div id="a" style="$box;translate:100px"></div>',
      width: 200,
      height: 100,
    );
    final hits = InteractionController(doc);
    expect(hits.hitTest(110, 10, 0), doc.byId('a'));
    expect(hits.hitTest(10, 10, 0), isNot(doc.byId('a')));
  });

  test('hits land on the transformed position', () {
    final doc = layoutHtml(
      '<div id="a" style="$box;transform:translate(100px, 0)"></div>',
      width: 200,
      height: 100,
    );
    final hits = InteractionController(doc);
    expect(hits.hitTest(110, 10, 0), doc.byId('a'));
    expect(hits.hitTest(10, 10, 0), isNot(doc.byId('a')));
  });

  test('a transform is a containing block for positioned children', () async {
    final px = await render(
      '<div style="width:50px;height:50px;transform:translate(100px,0)">'
      '<div style="position:absolute;left:0;top:0;width:10px;height:10px;background:#00ff00"></div></div>',
    );
    expect(px.at(105, 5), 0xFF00FF00);
  });
}
