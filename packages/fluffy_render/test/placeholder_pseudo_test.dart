import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Pixels> _render(String css) => renderPixels(
  layoutHtml(
    '<input placeholder="HHHH" style="margin:0;border:0;padding:0;'
    'width:80px;height:20px;font-size:16px;color:black;background:white">',
    css: css,
  ),
  width: 100,
  height: 24,
);

int _count(Pixels pixels, bool Function(int color) test) {
  var count = 0;
  for (var y = 0; y < 22; y++) {
    for (var x = 0; x < 80; x++) {
      if (test(pixels.at(x, y))) count++;
    }
  }
  return count;
}

bool _red(int color) =>
    (color >> 16) & 0xFF > 200 && (color >> 8) & 0xFF < 60 && color & 0xFF < 60;

bool _grey(int color) {
  final red = (color >> 16) & 0xFF;
  final green = (color >> 8) & 0xFF;
  return red == green && red > 100 && red < 130;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the placeholder is the user-agent grey without a rule', () async {
    final plain = await _render('');
    expect(_count(plain, _grey), greaterThan(5));
    expect(_count(plain, _red), 0);
  });

  test('::placeholder colours the placeholder', () async {
    final red = await _render('input::placeholder { color: red }');
    expect(_count(red, _red), greaterThan(5));
    expect(_count(red, _grey), 0);
  });

  test('::placeholder opacity fades it', () async {
    final faded = await _render(
      'input::placeholder { color: red; opacity: 0 }',
    );
    expect(_count(faded, _red), 0);
  });
}
