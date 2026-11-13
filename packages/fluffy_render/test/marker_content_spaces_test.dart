import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// `::marker { content: "\2A  " }` sets the mark and one space in Chrome: the
// escape ends at the first space and the second is kept. The value's spaces
// were squashed inside its string too, so the marker lost its space. Runs
// of spaces in an inside marker set as one, as Chrome sets them.
// Every Ahem glyph is an em wide, so an inside marker's text shows in how
// far its line's text starts after the 40px padding.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0 } ol { margin: 0; padding-left: 40px; '
      'font: 16px/20px Ahem; list-style-position: inside } '
      'span { display: inline-block }';

  int markerGlyphs(String content) {
    final doc = layoutHtml(
      '<!DOCTYPE html><ol><li><span id="t">x</span></li></ol>',
      css: '$css li::marker { content: $content }',
    );
    return ((doc.boxOf('t').x - 40) / 16).round();
  }

  test('the space after an escape stays', () {
    expect(markerGlyphs(r'"\2A  "'), 2);
    expect(markerGlyphs(r'"\2A  x"'), 3);
  });

  test('a run of spaces sets as one', () {
    expect(markerGlyphs('"*   "'), 2);
    expect(markerGlyphs('"*   x"'), 3);
  });
}
