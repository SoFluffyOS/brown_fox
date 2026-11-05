import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A sticky box with a left or right inset keeps that far from the edge of
// the view, inside the box it may not leave less its margins (numbers from
// headless Chrome).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const html =
      '<div style="width:400px"><div id="a" style="position:sticky;'
      'left:30px;width:100px;height:20px;background:#ff0000"></div></div>'
      '<div style="width:120px"><div id="b" style="position:sticky;'
      'left:50px;width:100px;height:20px"></div></div>'
      '<div style="width:300px"><div id="c" style="position:sticky;'
      'right:10px;margin-left:250px;width:100px;height:20px"></div></div>';

  test('it stands its inset from the left of the view', () async {
    final doc = layoutHtml(html, width: 300, height: 100);
    final rects = ClientRects(doc.layout);
    expect(rects.of(doc.byId('a')).first.left, 30);
    final px = await renderPixels(doc, width: 300, height: 100);
    expect(px.at(35, 10), 0xFFFF0000);
    expect(px.at(25, 10), 0xFFFFFFFF);
    final controller = InteractionController(doc);
    expect(controller.hitTest(125, 10, 0), doc.byId('a'));
  });

  test('it stays inside its parent', () {
    final doc = layoutHtml(html, width: 300, height: 100);
    expect(ClientRects(doc.layout).of(doc.byId('b')).first.left, 20);
  });

  test('its margin stays inside its parent too', () {
    final doc = layoutHtml(html, width: 300, height: 100);
    expect(ClientRects(doc.layout).of(doc.byId('c')).first.left, 250);
  });
}
