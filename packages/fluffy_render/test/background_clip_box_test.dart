import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `background-clip: padding-box` and `content-box` keep a background off
// the border, or off the border and the padding, as Chrome draws it, for
// each layer and for the color, which the last layer's clip clips. They
// were read but drawn as `border-box`.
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

  test('the color stays inside the box its clip names', () async {
    final padding = await render(
      'background:#00f;background-clip:padding-box',
    );
    expect(padding.at(5, 5), 0xFFFFFFFF);
    expect(padding.at(15, 15), 0xFF0000FF);
    final content = await render(
      'background:#00f;background-clip:content-box',
    );
    expect(content.at(15, 15), 0xFFFFFFFF);
    expect(content.at(25, 25), 0xFF0000FF);
  });

  test('each layer is clipped by its own box', () async {
    final px = await render(
      'background-color:#00f;background-image:'
      'linear-gradient(#f00,#f00),linear-gradient(#0000,#0000);'
      'background-clip:content-box,border-box',
    );
    expect(px.at(5, 5), 0xFF0000FF);
    expect(px.at(15, 15), 0xFF0000FF);
    expect(px.at(25, 25), 0xFFFF0000);
  });
}
