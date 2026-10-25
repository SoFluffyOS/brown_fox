import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Pixels> _render(String type, {String css = ''}) => renderPixels(
  layoutHtml(
    '<ul style="margin:0;padding:0 0 0 60px;list-style-type:$type">'
    '<li>x</li></ul>',
    css: 'ul { color: black } $css',
  ),
  width: 100,
  height: 12,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a string list-style-type is drawn as its text before the item',
    () async {
      final none = await _render('none');
      expect(none.inkIn(0, 0, 60, 10), 0);
      final string = await _render("'ab'");
      expect(string.inkIn(40, 0, 60, 10), greaterThan(150));
      expect(string.inkIn(0, 0, 39, 10), 0);
    },
  );

  test('trailing spaces in the string keep their room', () async {
    final spaced = await _render("'ab  '");
    expect(spaced.inkIn(20, 0, 40, 10), greaterThan(150));
    expect(spaced.inkIn(41, 0, 60, 10), 0);
  });

  test('escapes in the string are read', () async {
    final escaped = await _render(r"'\61 b'");
    expect(escaped.inkIn(40, 0, 60, 10), greaterThan(150));
    expect(escaped.inkIn(0, 0, 39, 10), 0);
  });
}
