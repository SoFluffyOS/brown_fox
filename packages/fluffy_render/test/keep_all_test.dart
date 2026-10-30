import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `word-break: keep-all` keeps Korean words whole: a line may end only at a
// space, as Chrome wraps the headlines of yna.co.kr, where the text engine
// breaks between any two Hangul syllables.
void main() {
  const css = 'div { width: 30px; line-height: 20px; font-size: 16px }';

  double heightOf(String wordBreak, String text) {
    final doc = layoutHtml(
      '<div id="d" style="word-break: $wordBreak">$text</div>',
      css: css,
    );
    return doc.boxOf('d').height;
  }

  test('a Korean word too wide for its line stays on one line', () {
    expect(heightOf('keep-all', '가나다라마바사아자차'), 20);
  });

  test('the words still wrap at spaces', () {
    expect(heightOf('keep-all', '가나다라 마바사아'), 40);
  });

  test('digits and letters next to Hangul hold to it', () {
    expect(heightOf('keep-all', '3곳에서12월'), 20);
  });

  test('Chinese characters hold together too', () {
    expect(heightOf('keep-all', '中文字符串很长'), 20);
  });
}
