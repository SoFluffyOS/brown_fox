import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A number line height is the font size rounded to the nearest sixty-fourth
// of a pixel times the number, cut down to a sixty-fourth, as Chrome works
// it out: 1.625 of 14.4px is 1498/64px, not 1496/64 from the font size cut
// down first. The heights are headless Chrome's for a line of text.
void main() {
  double lineOf(double fontSize, String number) {
    final doc = layoutHtml(
      '<div id="d" style="font-size:${fontSize}px;line-height:$number">x</div>',
    );
    return doc.boxOf('d').height * 64;
  }

  test('1.625 of 14.4px', () => expect(lineOf(14.4, '1.625'), 1498));
  test('1.5 of 14.4px', () => expect(lineOf(14.4, '1.5'), 1383));
  test('1.3 of 14.4px', () => expect(lineOf(14.4, '1.3'), 1198));
  test('1.625 of 13.3333px', () => expect(lineOf(13.3333, '1.625'), 1386));
  test('1.42857 of 21.12px', () => expect(lineOf(21.12, '1.42857'), 1931));
}
