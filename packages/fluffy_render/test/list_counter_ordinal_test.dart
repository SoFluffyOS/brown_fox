import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A list item's counter-increment and counter-set of `list-item` move its
// marker number as in Chrome: the increment replaces the step of one, the
// set gives the number, the items after count on; a counter-reset on an
// item is not seen. They were not read, so every item counted by one.
// Every Ahem glyph is an em wide, so an inside marker's text shows in how
// far its line's text starts after the 40px padding.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0 } ol { margin: 0; padding-left: 40px; '
      'font: 16px/20px Ahem; list-style-position: inside } '
      'span { display: inline-block }';

  /// How many glyphs the marker of the item holding `#t` sets before it:
  /// its digits or numerals, the full stop and a space.
  int markerGlyphs(String list) {
    final doc = layoutHtml('<!DOCTYPE html>$list', css: css);
    return ((doc.boxOf('t').x - 40) / 16).round();
  }

  test('counter-increment of list-item replaces the step', () {
    expect(
      markerGlyphs(
        '<ol><li style="counter-increment: list-item 50">'
        '<span id="t">x</span></li></ol>',
      ),
      4,
    );
    expect(
      markerGlyphs(
        '<ol><li style="counter-increment: list-item 50">x</li>'
        '<li><span id="t">x</span></li></ol>',
      ),
      4,
    );
    // 1 then 1 again: `i.` not `ii.`; `none` keeps the step of one.
    expect(
      markerGlyphs(
        '<ol style="list-style-type: lower-roman"><li>x</li>'
        '<li style="counter-increment: list-item 0"><span id="t">x</span>'
        '</li></ol>',
      ),
      3,
    );
    expect(
      markerGlyphs(
        '<ol style="list-style-type: lower-roman"><li>x</li>'
        '<li style="counter-increment: none"><span id="t">x</span>'
        '</li></ol>',
      ),
      4,
    );
  });

  test('counter-set of list-item gives the number, the next count on', () {
    expect(
      markerGlyphs(
        '<ol><li>x</li><li style="counter-set: list-item 40">'
        '<span id="t">x</span></li></ol>',
      ),
      4,
    );
    expect(
      markerGlyphs(
        '<ol><li style="counter-set: list-item 40">x</li>'
        '<li style="counter-reset: list-item 3">x</li>'
        '<li><span id="t">x</span></li></ol>',
      ),
      4,
    );
  });
}
