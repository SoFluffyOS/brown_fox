import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `background-origin` places a background image against the border, the
// padding or the content box, as Chrome draws it; the `background`
// shorthand's box keywords set it, one keyword the origin and the clip,
// two the origin then the clip. It was dropped as unknown and the
// shorthand let its keywords go.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> render(String style) {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;background:#fff">'
      '<div style="width:40px;height:40px;padding:10px;'
      'border:10px solid transparent;$style"></div></body>',
      width: 100,
      height: 100,
    );
    return renderPixels(doc, width: 100, height: 100);
  }

  const square =
      'background-image:linear-gradient(#f00,#f00);'
      'background-repeat:no-repeat;background-size:10px 10px;';

  test('the origin places the image', () async {
    final border = await render('${square}background-origin:border-box');
    expect(border.at(5, 5), 0xFFFF0000);
    expect(border.at(15, 15), 0xFFFFFFFF);
    final padding = await render(square);
    expect(padding.at(15, 15), 0xFFFF0000);
    final content = await render('${square}background-origin:content-box');
    expect(content.at(15, 15), 0xFFFFFFFF);
    expect(content.at(25, 25), 0xFFFF0000);
  });

  test('the shorthand sets the origin and the clip', () async {
    final one = await render(
      'background:linear-gradient(#f00,#f00) 0 0/10px 10px no-repeat '
      'content-box,#00f',
    );
    expect(one.at(25, 25), 0xFFFF0000);
    expect(one.at(15, 15), 0xFF0000FF);
    final two = await render(
      'background:linear-gradient(#f00,#f00) 0 0/20px 20px no-repeat '
      'padding-box content-box',
    );
    expect(two.at(15, 15), 0xFFFFFFFF);
    expect(two.at(25, 25), 0xFFFF0000);
    expect(two.at(35, 35), 0xFFFFFFFF);
  });
}
