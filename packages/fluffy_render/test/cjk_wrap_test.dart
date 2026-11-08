import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Chinese, Japanese and Korean text breaks between its letters. Text of
// them without a space was laid out on one line, as wide as it is: the text
// engine, laying it out unbounded, reports the whole line as its narrowest,
// so the paragraph was laid out that wide to let it overflow. The headlines
// of news.yahoo.co.jp in 202px ran past their column.
void main() {
  double heightOf(String text, {String style = ''}) {
    final doc = layoutHtml(
      '<!DOCTYPE html><div id="d" style="width:100px;line-height:20px;'
      'font-size:16px;$style">$text</div>',
    );
    return doc.boxOf('d').height;
  }

  test('Chinese text without a space wraps between its letters', () {
    expect(heightOf('中文字符串很长中文字符串很长'), 60);
  });

  test('Japanese kana without a space wraps between its letters', () {
    expect(heightOf('あいうえおかきくけこさしすせそた'), 60);
  });

  test('Korean without a space wraps between its syllables', () {
    expect(heightOf('가나다라마바사아자차'), 40);
  });

  test('keep-all still keeps such text on one line', () {
    expect(heightOf('가나다라마바사아자차', style: 'word-break:keep-all'), 20);
  });

  test('a float of such text shrinks to its line, not to the text', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><div style="width:100px;font-size:16px">'
      '<span id="f" style="float:left">中文字符串很长中文字符串很长</span></div>',
    );
    expect(doc.boxOf('f').width, 100);
  });
}
