import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  double widthOf(String html, String css, {String id = 't'}) =>
      StyledDocument(html, extraCss: css).styleOfId(id).tabWidth(5);

  const page = '<pre id="t">a</pre>';

  test('is eight space widths until set', () {
    expect(widthOf(page, ''), 40);
  });

  test('a number is a count of space widths, not an integer only', () {
    expect(widthOf(page, '#t { tab-size: 4 }'), 20);
    expect(widthOf(page, '#t { tab-size: 8.5 }'), 42.5);
    expect(widthOf(page, '#t { tab-size: 0 }'), 0);
  });

  test('a length is the width itself', () {
    expect(widthOf(page, '#t { tab-size: 30px }'), 30);
    expect(widthOf(page, '#t { tab-size: 2em; font-size: 10px }'), 20);
  });

  test('a negative value or a word is dropped', () {
    expect(widthOf(page, '#t { tab-size: 3; tab-size: -1 }'), 15);
    expect(widthOf(page, '#t { tab-size: 3; tab-size: wide }'), 15);
    expect(widthOf(page, '#t { tab-size: 3; tab-size: -4px }'), 15);
  });

  test('it inherits, and inherit and initial work', () {
    const nested = '<pre id="p"><span id="t">a</span></pre>';
    expect(widthOf(nested, '#p { tab-size: 2 }'), 10);
    expect(widthOf(nested, '#p { tab-size: 2 } #t { tab-size: initial }'), 40);
    expect(widthOf(nested, '#p { tab-size: 2 } #t { tab-size: 6 }'), 30);
  });
}
