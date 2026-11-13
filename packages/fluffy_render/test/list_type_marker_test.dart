import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A list's `type` attribute and the counter styles `decimal-leading-zero`
// and `lower-greek` write its markers as Chrome does: they were drawn as
// decimal numbers. Every Ahem glyph is an em wide, so an inside marker's
// text shows in how far its line's text starts after the 40px padding.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0 } ol { margin: 0; padding-left: 40px; '
      'font: 16px/20px Ahem; list-style-position: inside } '
      'span { display: inline-block }';

  int markerGlyphs(String list) {
    final doc = layoutHtml('<!DOCTYPE html>$list', css: css);
    return ((doc.boxOf('t').x - 40) / 16).round();
  }

  test('type="i" numbers in Roman numerals', () {
    expect(
      markerGlyphs(
        '<ol type="i"><li>x</li><li>x</li><li>x</li>'
        '<li><span id="t">x</span></li></ol>',
      ),
      4,
    );
  });

  test('decimal-leading-zero pads one digit with a zero', () {
    expect(
      markerGlyphs(
        '<ol style="list-style-type:decimal-leading-zero">'
        '<li><span id="t">x</span></li></ol>',
      ),
      4,
    );
  });

  test('lower-greek writes 100 in two letters', () {
    expect(
      markerGlyphs(
        '<ol start="100" style="list-style-type:lower-greek">'
        '<li><span id="t">x</span></li></ol>',
      ),
      4,
    );
  });
}
