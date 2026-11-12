import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A background layer with `background-attachment: local` belongs to a
// scroller's content: it is placed over the whole area the box scrolls and
// moves with it, and stays inside the padding box, as Chrome draws it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const red = 0xFFFF0000;
  const blue = 0xFF0000FF;
  const white = 0xFFFFFFFF;

  // A 100 by 50 view on 200px of content, a 10px see-through border round
  // it: red over the first half of what scrolls, blue over the second.
  Future<Pixels> render({double scrollTop = 0, String attach = 'local'}) {
    final doc = layoutHtml(
      '<!DOCTYPE html><div id=s style="width:100px;height:50px;'
      'overflow:auto;scrollbar-width:none;border:10px solid transparent;'
      'background:linear-gradient(red 50%,blue 50%) $attach">'
      '<div style="height:200px"></div></div>',
      css: 'body { margin: 0; background: white }',
      width: 130,
      height: 80,
    );
    doc.layout.setScroll(doc.byId('s'), 0, scrollTop);
    return renderPixels(doc, width: 130, height: 80, showScrollbars: false);
  }

  test('a local layer covers what the box scrolls', () async {
    final pixels = await render();
    // Red runs down to 100px of content, past the 50px view.
    expect(pixels.at(50, 55), red);
  });

  test('it moves with the content', () async {
    final pixels = await render(scrollTop: 120);
    expect(pixels.at(50, 15), blue);
    expect(pixels.at(50, 55), blue);
  });

  test('it stays inside the padding box', () async {
    final pixels = await render();
    expect(pixels.at(5, 30), white);
    expect(pixels.at(50, 5), white);
  });

  test('a scroll layer stays with the box', () async {
    final pixels = await render(attach: 'scroll');
    expect(pixels.at(50, 55), blue);
    expect(pixels.at(5, 30), red);
  });
}
