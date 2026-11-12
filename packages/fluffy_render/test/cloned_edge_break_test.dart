import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A box under `box-decoration-break: clone` is drawn whole on each line it
// is broken over, but the end edge of a piece a line break ends does not
// count when its line is fitted: Chrome keeps the words that fit with the
// start edge alone and lets that end stand past the line.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Three 40px words of 10px Ahem in 100px, in a box with 10px edges.
  const html =
      '<!DOCTYPE html><div id=d style="width:100px;font:10px/10px Ahem;'
      'color:transparent"><span id=s style="box-decoration-break:clone;'
      'padding:0 10px;background:rgb(255,0,0)">aaaa aaaa aaaa</span></div>';

  test('two words fit on the first line with the start edge', () {
    final page = layoutHtml(html);
    expect(page.boxOf('d').height, 20);
  });

  test('the end edge of the first piece stands past the line', () async {
    final pixels = await renderPixels(
      layoutHtml(
        html,
        css: 'body { margin: 0; background: white }',
        width: 120,
        height: 30,
      ),
      width: 120,
      height: 30,
    );
    // The first piece: 10px start, two words and a space, 10px end.
    expect(pixels.at(2, 5), 0xFFFF0000);
    expect(pixels.at(105, 5), 0xFFFF0000);
    expect(pixels.at(115, 5), 0xFFFFFFFF);
    // The second: 10px start, a word, 10px end.
    expect(pixels.at(55, 15), 0xFFFF0000);
    expect(pixels.at(65, 15), 0xFFFFFFFF);
  });

  test('its client rects reach past the line too', () {
    final page = layoutHtml(html);
    final rects = ClientRects(page.layout).of(page.byId('s'));
    expect(rects.length, 2);
    expect(rects.first.width, closeTo(110, 0.01));
    expect(rects.last.width, closeTo(60, 0.01));
  });
}
