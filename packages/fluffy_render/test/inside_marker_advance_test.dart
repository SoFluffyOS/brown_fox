import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An inside bullet takes room at the start of the first line in its own
// font, as Chrome measures it: an em, plus a symbol that is a third of
// the font's whole-pixel ascent, plus a pixel. A disclosure triangle takes
// 1.06em. It used to take 1.375 of the item's font size, whatever the
// marker's font. In Ahem the ascent is 0.8em.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  double textX(String css, String type) {
    final document = layoutHtml(
      '<!DOCTYPE html><ul style="list-style:$type inside"><li>'
      '<span id="t" style="display:inline-block">x</span></li></ul>',
      css:
          'body { margin: 0 } ul { margin: 0; padding-left: 40px; '
          'font: 16px/20px Ahem } $css',
    );
    return document.boxOf('t').x;
  }

  test('a bullet takes room by its font size and ascent', () {
    // 16 + (13 * 2 ~/ 3 + 1) ~/ 2 + 1 = 21.
    expect(textX('', 'disc'), 61);
    // 40 + (32 * 2 ~/ 3 + 1) ~/ 2 + 1 = 52.
    expect(textX('li::marker { font-size: 40px }', 'square'), 92);
    expect(textX('ul { font-size: 40px }', 'circle'), 92);
  });

  test('a triangle takes room by the marker font size', () {
    expect(
      textX('li::marker { font-size: 40px }', 'disclosure-closed'),
      closeTo(82.4, 0.01),
    );
  });
}
