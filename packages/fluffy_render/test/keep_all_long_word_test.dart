import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Under `word-break: keep-all` a Korean, Japanese or Chinese word wider than
// its line overflows on a line of its own, and the words after it wrap at
// the line's width, as Chrome lays them out (round 100, t1038 a / b / e): the
// paragraph laid out as wide as that word must not let them share lines.
void main() {
  const css = 'div { width: 40px; line-height: 20px; font-size: 16px }';

  double heightOf(String text) {
    final doc = layoutHtml(
      '<div id="d" style="word-break: keep-all">$text</div>',
      css: css,
    );
    return doc.boxOf('d').height;
  }

  test('the words after a Korean word too wide wrap at the line', () {
    final after = heightOf('가 나 다 라 마 바');
    expect(after, greaterThan(20));
    expect(heightOf('가나다라마바사아자차 가 나 다 라 마 바'), 20 + after);
  });

  test('so do they after a Japanese one', () {
    final after = heightOf('한국 어문 장입 니다');
    expect(after, greaterThan(20));
    expect(heightOf('日本語の文章です 한국 어문 장입 니다'), 20 + after);
  });

  test('and the words before it keep their lines', () {
    final before = heightOf('가 나 다 라');
    expect(heightOf('가 나 다 라 가나다라마바사아자차'), before + 20);
  });
}
