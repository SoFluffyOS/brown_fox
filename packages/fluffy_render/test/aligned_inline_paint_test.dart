import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inline box raised, lowered or aligned on its line is laid out as a box
// of its own as tall as its line height, but its background and border
// fill its text's content area and its padding, as for any inline box, as
// Chrome draws them: a `<sup>` with a background in 40px lines is not a
// 40px bar.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The rows of column 40, inside the span, that are drawn red.
  Future<int> redRows(String span) async {
    final pixels = await renderPixels(
      layoutHtml(
        '<!DOCTYPE html><div style="font:16px/40px Ahem;color:transparent">x'
        '<span style="$span;background:rgb(255,0,0)">abc</span>x</div>',
        css: 'body { margin: 0; background: white }',
        width: 120,
        height: 60,
      ),
      width: 120,
      height: 60,
    );
    var rows = 0;
    for (var y = 0; y < 60; y++) {
      if (pixels.at(40, y) == 0xFFFF0000) rows++;
    }
    return rows;
  }

  test('a raised box is drawn around its text, not its line', () async {
    // Ahem's content area is the 16px em.
    expect(await redRows('vertical-align:super'), 16);
    expect(await redRows('vertical-align:-5px'), 16);
  });

  test('its padding is drawn around that', () async {
    expect(await redRows('vertical-align:sub;padding:3px 0 5px'), 24);
  });

  test('as is a box aligned by middle', () async {
    expect(await redRows('vertical-align:middle'), 16);
  });
}
