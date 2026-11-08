import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inline box that clips a background of its own to its text, inside a
// box that does the same, shows its own background through its letters, as
// Chrome draws the content over the outer background: the outer one showed
// through them instead. A block child already did.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<int> centreOf(String display) async {
    final doc = layoutHtml(
      '<div style="background:linear-gradient(#0000ff,#0000ff);'
      '-webkit-background-clip:text;color:transparent;font-size:40px;'
      'line-height:40px"><span id="s" style="display:$display;'
      'background:linear-gradient(#ff0000,#ff0000);'
      '-webkit-background-clip:text">X</span></div>',
      css: 'body { margin: 0 }',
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

  test('an inline child shows its own background', () async {
    expect(await centreOf('inline'), 0xFFFF0000);
  });

  test('an inline-block child shows its own background', () async {
    expect(await centreOf('inline-block'), 0xFFFF0000);
  });
}
