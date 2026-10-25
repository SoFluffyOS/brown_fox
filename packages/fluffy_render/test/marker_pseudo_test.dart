import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Pixels> _render(String css) => renderPixels(
  layoutHtml(
    '<ul style="margin:0;padding:0 0 0 60px"><li>x</li></ul>',
    css: 'ul { color: black } $css',
  ),
  width: 100,
  height: 12,
);

bool _hasColor(Pixels pixels, int color, int left, int right) {
  for (var y = 0; y < 10; y++) {
    for (var x = left; x < right; x++) {
      if (pixels.at(x, y) == color) return true;
    }
  }
  return false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('::marker colours the bullet', () async {
    final plain = await _render('');
    expect(_hasColor(plain, 0xFFFF0000, 0, 60), isFalse);
    expect(plain.inkIn(0, 0, 60, 10), greaterThan(0));
    final red = await _render('li::marker { color: rgb(255, 0, 0) }');
    expect(_hasColor(red, 0xFFFF0000, 40, 60), isTrue);
  });

  test('::marker content replaces the bullet, none hides it', () async {
    final text = await _render("li::marker { content: 'ab'; color: red }");
    expect(text.inkIn(40, 0, 60, 10), greaterThan(150));
    expect(text.inkIn(0, 0, 39, 10), 0);
    expect(_hasColor(text, 0xFFFF0000, 40, 60), isTrue);
    final hidden = await _render('li::marker { content: none }');
    expect(hidden.inkIn(0, 0, 60, 10), 0);
  });
}
