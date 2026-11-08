import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// -webkit-text-fill-color fills the glyphs whatever `color` says, before or
// after it, and inherits apart from it, as Chrome keeps the two: a heading
// that sets its fill transparent and its color after it is not drawn in
// that color.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<int> centreOf(String html) async {
    final doc = layoutHtml(
      html,
      css: 'body { margin: 0; font-size: 40px; line-height: 40px }',
      width: 100,
      height: 60,
    );
    final box = doc.boxOf('s');
    final px = await renderPixels(doc, width: 100, height: 60);
    return px.at(
      (box.x + box.width / 2).round(),
      (box.y + box.height / 2).round(),
    );
  }

  test('the fill wins over a color set after it', () async {
    expect(
      await centreOf(
        '<span id="s" style="-webkit-text-fill-color:#ff0000;'
        'color:#0000ff">X</span>',
      ),
      0xFFFF0000,
    );
  });

  test('a fill inherits past a color of the child', () async {
    expect(
      await centreOf(
        '<div style="-webkit-text-fill-color:#ff0000">'
        '<span id="s" style="color:#0000ff">X</span></div>',
      ),
      0xFFFF0000,
    );
  });

  test('without a fill the glyphs take the color', () async {
    expect(
      await centreOf('<span id="s" style="color:#0000ff">X</span>'),
      0xFF0000FF,
    );
  });
}
