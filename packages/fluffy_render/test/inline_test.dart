import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const spacer = '<div id="a"><img width="1" height="5"></div>';

  test('quirks mode: a line of only images ignores the text strut', () {
    final doc = layoutHtml(spacer);
    expect(doc.rect('a')[3], 5);
  });

  test('standards mode: the strut keeps the line at least one text line', () {
    final doc = layoutHtml('<!DOCTYPE html>$spacer');
    expect(doc.rect('a')[3], greaterThan(5));
  });

  test('an image inside a link does not take the link underline', () async {
    final px = await renderPixels(
      layoutHtml(
        '<a href="#" style="color:#00f"><img width="40" height="30"></a>',
        css: 'a { text-decoration: underline } img { display: inline-block }',
        width: 100,
        height: 60,
      ),
      width: 100,
      height: 60,
    );
    expect(px.at(20, 31), 0xFFFFFFFF);
  });

  test('a slash followed by a letter is not a line break opportunity', () {
    // Ahem glyphs are one em wide, so the 130px line holds 13 of them.
    final joined = layoutHtml(
      '<p id="a" style="margin:0;font:10px Ahem">aaaa @bbbb/cccc dddd</p>',
      width: 130,
    );
    expect(joined.rect('a')[3], 30);
    final spaced = layoutHtml(
      '<p id="a" style="margin:0;font:10px Ahem">aaaa @bbbb/ cccc dddd</p>',
      width: 130,
    );
    expect(spaced.rect('a')[3], 20);
  });
}
