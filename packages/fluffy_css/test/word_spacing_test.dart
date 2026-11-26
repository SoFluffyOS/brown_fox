import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:test/test.dart';

void main() {
  double spacingOf(String html, String css, [String id = 't']) =>
      StyledDocument(html, extraCss: css).styleOfId(id).wordSpacing;

  test('normal is no room, and a length is the room', () {
    const page = '<p id="t">a b</p>';
    expect(spacingOf(page, ''), 0);
    expect(spacingOf(page, '#t { word-spacing: normal }'), 0);
    expect(spacingOf(page, '#t { word-spacing: 10px }'), 10);
    expect(spacingOf(page, '#t { word-spacing: -3px }'), -3);
  });

  test('em units follow the font of the element that sets them', () {
    expect(
      spacingOf(
        '<p id="p"><span id="t">a b</span></p>',
        '#p { word-spacing: 2em; font-size: 20px } #t { font-size: 40px }',
      ),
      40,
    );
  });

  test('a percentage follows the font of the element that uses it', () {
    expect(
      spacingOf(
        '<p id="p"><span id="t">a b</span></p>',
        '#p { word-spacing: 50%; font-size: 20px } #t { font-size: 40px }',
      ),
      20,
    );
  });

  test('it inherits, and inherit, initial and unset work', () {
    const page = '<p id="p"><span id="t">a b</span></p>';
    expect(spacingOf(page, '#p { word-spacing: 7px }'), 7);
    expect(
      spacingOf(page, '#p { word-spacing: 7px } #t { word-spacing: initial }'),
      0,
    );
    expect(
      spacingOf(page, '#p { word-spacing: 7px } #t { word-spacing: 3px }'),
      3,
    );
    expect(
      spacingOf(page, '#p { word-spacing: 7px } #t { all: initial }'),
      0,
    );
  });

  test('a value that is not a length is dropped', () {
    expect(
      spacingOf(
        '<p id="t">a b</p>',
        '#t { word-spacing: 5px; word-spacing: wide }',
      ),
      5,
    );
  });
}
