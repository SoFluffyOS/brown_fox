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

  String scroller(String sticky, {String padding = '0'}) =>
      '<div id="s" style="overflow-x:auto;width:300px;border:2px solid;'
      'padding:0 $padding"><div style="display:flex;width:1000px">'
      '<div id="k" style="position:sticky;$sticky;flex:none;width:120px;'
      'height:30px;background:#ff0000"></div><div style="flex:none;'
      'width:120px;height:30px"></div></div></div>';

  test('in a box that scrolls across it stands its inset from the left of '
      'that box\'s view', () async {
    final doc = layoutHtml(scroller('left:20px'), width: 400, height: 100);
    final box = doc.byId('s');
    doc.layout.setScroll(box, 150, 0);
    final rects = ClientRects(doc.layout);
    final view = rects.of(box).first;
    final sticky = rects.of(doc.byId('k')).first;
    expect(sticky.left, view.left + 2 + 20);
    final px = await renderPixels(doc, width: 400, height: 100);
    final y = (sticky.top + 10).round();
    expect(px.at((sticky.left + 5).round(), y), 0xFFFF0000);
    expect(px.at((sticky.left - 5).round(), y), isNot(0xFFFF0000));
    final controller = InteractionController(doc);
    expect(
      controller.hitTest(sticky.left + 60, sticky.top + 10, 0),
      doc.byId('k'),
    );
  });

  test('the view of a box that scrolls is its scrollport less its padding, '
      'across and down', () {
    final across = layoutHtml(
      scroller('left:0', padding: '15px'),
      width: 400,
      height: 100,
    );
    final box = across.byId('s');
    across.layout.setScroll(box, 300, 0);
    final rects = ClientRects(across.layout);
    expect(
      rects.of(across.byId('k')).first.left,
      rects.of(box).first.left + 2 + 15,
    );
    final down = layoutHtml(
      '<div id="s" style="overflow-y:auto;height:100px;width:200px;'
      'padding:15px 0;border:2px solid"><div id="k" style="position:sticky;'
      'top:0;height:20px"></div><div style="height:400px"></div></div>',
      width: 400,
      height: 300,
    );
    final downBox = down.byId('s');
    down.layout.setScroll(downBox, 0, 100);
    final downRects = ClientRects(down.layout);
    expect(
      downRects.of(down.byId('k')).first.top,
      downRects.of(downBox).first.top + 2 + 15,
    );
  });
}
