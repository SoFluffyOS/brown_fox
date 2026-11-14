import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Synthesized small capitals are drawn at 0.7 of the size rounded to a whole
// pixel, halves up, as Chrome draws them. Ahem: a letter is as wide as the
// font is tall.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0 } '
      'span { display: inline-block; font-variant: small-caps }';

  double widthOf(String html, String id) {
    final doc = layoutHtml(html, css: css);
    return doc.boxOf(id).width;
  }

  test('at 16px they are 11px letters', () {
    expect(widthOf('<span id="s" style="font-size: 16px">abc</span>', 's'), 33);
  });

  test('at 15px they round up to 11px letters', () {
    expect(widthOf('<span id="s" style="font-size: 15px">abc</span>', 's'), 33);
  });

  test('capitals keep the size beside them', () {
    expect(widthOf('<span id="s" style="font-size: 16px">Abc</span>', 's'), 38);
  });

  test('a size that gives whole pixels is kept', () {
    expect(
      widthOf(
        '<span id="s" style="font-size: 20px; '
            'font-variant: all-small-caps">ABC</span>',
        's',
      ),
      42,
    );
  });
}
