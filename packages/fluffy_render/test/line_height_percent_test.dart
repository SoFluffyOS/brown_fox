import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A percentage line height counts whole percents, as Chrome keeps it: 162.5%
// of 16px is 162% of it, a 1659/64px line, not 26px. The heights are
// headless Chrome's for a line of text.
void main() {
  double lineOf(double fontSize, String percent) {
    final doc = layoutHtml(
      '<div id="d" style="font-size:${fontSize}px;line-height:$percent">x</div>',
    );
    return doc.boxOf('d').height * 64;
  }

  test('162.5% of 16px', () => expect(lineOf(16, '162.5%'), 1659));
  test('150.7% of 16px', () => expect(lineOf(16, '150.7%'), 1536));
  test('137.5% of 14.4px', () => expect(lineOf(14.4, '137.5%'), 1263));
  test('100.9% of 20px', () => expect(lineOf(20, '100.9%'), 1280));
  test('150% of 14.4px', () => expect(lineOf(14.4, '150%'), 1382));
}
