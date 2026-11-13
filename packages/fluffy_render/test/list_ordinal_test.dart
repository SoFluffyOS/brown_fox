import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// List items are numbered as Chrome numbers them: an item's `value` sets
// its number and the items after it count on from there; a `reversed` list
// counts down from its `start`, or from how many items it holds. Letters
// start at 1 and Roman numerals stop at 3999, past which the number is
// written in digits. Every item counted up from the list's start, and a
// number letters or numerals could not write was written in them anyway.
// Every Ahem glyph is an em wide, so an inside marker's text shows in how
// far its line's text starts after the 40px padding.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0 } ol { margin: 0; padding-left: 40px; '
      'font: 16px/20px Ahem; list-style-position: inside } '
      'span { display: inline-block }';

  /// How many glyphs the marker of the item holding `#t` sets before it:
  /// its digits, the full stop and a space.
  int markerGlyphs(String list) {
    final doc = layoutHtml('<!DOCTYPE html>$list', css: css);
    return ((doc.boxOf('t').x - 40) / 16).round();
  }

  String items(int count, {int target = 1, String attributes = ''}) => [
    for (var item = 1; item <= count; item++)
      switch (item == target) {
        true => '<li $attributes><span id="t">x</span></li>',
        false => '<li>x</li>',
      },
  ].join();

  test('a reversed list counts down from how many items it holds', () {
    expect(markerGlyphs('<ol reversed>${items(10)}</ol>'), 4);
    expect(markerGlyphs('<ol reversed>${items(10, target: 2)}</ol>'), 3);
  });

  test('a reversed list counts down from its start', () {
    expect(
      markerGlyphs('<ol reversed start="2">${items(4, target: 4)}</ol>'),
      4,
    );
  });

  test('a value sets the number and the items after it count on', () {
    expect(
      markerGlyphs('<ol>${items(3, target: 2, attributes: 'value="20"')}</ol>'),
      4,
    );
    expect(
      markerGlyphs(
        '<ol><li>x</li><li value="20">x</li><li><span id="t">x</span></li>'
        '</ol>',
      ),
      4,
    );
    expect(
      markerGlyphs(
        '<ol reversed><li>x</li><li value="7">x</li>'
        '<li><span id="t">x</span></li><li>x</li></ol>',
      ),
      3,
    );
  });

  test('letters and numerals out of range fall back to digits', () {
    expect(
      markerGlyphs(
        '<ol start="0" style="list-style-type:lower-alpha">${items(1)}</ol>',
      ),
      3,
    );
    expect(
      markerGlyphs(
        '<ol start="5000" style="list-style-type:upper-roman">'
        '${items(1)}</ol>',
      ),
      6,
    );
  });
}
