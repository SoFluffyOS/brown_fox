import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The layers of a CSS mask are clipped and placed by `mask-clip` and
// `mask-origin` and combined by `mask-composite`, the `mask` shorthand's
// box and compositing keywords setting them, as Chrome draws them: the
// gradient border of `mask: linear-gradient(#000 0 0) content-box exclude,
// linear-gradient(#000 0 0)` shows the padding ring alone. They were
// dropped, and the layers added up into a solid box.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Pixels> render(String style) {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;background:#fff">'
      '<div style="width:40px;height:40px;padding:10px;background:#00f;'
      '$style"></div></body>',
      width: 100,
      height: 100,
    );
    return renderPixels(doc, width: 100, height: 100);
  }

  test('exclude leaves the ring between the content and the border', () async {
    final px = await render(
      'mask:linear-gradient(#000 0 0) content-box exclude,'
      'linear-gradient(#000 0 0)',
    );
    expect(px.at(5, 5), 0xFF0000FF);
    expect(px.at(30, 30), 0xFFFFFFFF);
  });

  test('the webkit spelling of exclude is xor', () async {
    final px = await render(
      '-webkit-mask:linear-gradient(#000 0 0) content-box,'
      'linear-gradient(#000 0 0);-webkit-mask-composite:xor',
    );
    expect(px.at(5, 5), 0xFF0000FF);
    expect(px.at(30, 30), 0xFFFFFFFF);
  });

  test('intersect keeps what both layers cover', () async {
    final px = await render(
      'mask:linear-gradient(90deg,#000 50%,#0000 50%),'
      'linear-gradient(#000 50%,#0000 50%);mask-composite:intersect',
    );
    expect(px.at(10, 10), 0xFF0000FF);
    expect(px.at(50, 10), 0xFFFFFFFF);
    expect(px.at(10, 50), 0xFFFFFFFF);
  });
}
