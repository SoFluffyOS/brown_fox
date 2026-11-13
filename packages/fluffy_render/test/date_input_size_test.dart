import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Date and time inputs are sized as Chrome sizes its editor: each field as
// wide as its placeholder or widest value with a pixel either side, the
// literal text between the fields, and the picker icon after them (a
// calendar 2.18em + 5px wide and 1em + 4px tall, a clock 1.034em + 15px
// wide and 1.05em + 6px tall); as tall as the line with a pixel above and
// below, or as the icon where that is taller. They were sized as text
// fields of 20 characters. Every Ahem glyph is an em wide; the inputs
// here have no padding or border.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const css =
      'body { margin: 0 } input { padding: 0; border: 0; '
      'font: 10px/normal Ahem }';

  ({double width, double height}) sizeOf(String input) {
    final doc = layoutHtml('<!DOCTYPE html><div>$input</div>', css: css);
    final box = doc.boxOf('t');
    return (width: box.width, height: box.height);
  }

  test('a date shows month, day and year and a calendar', () {
    // mm / dd / yyyy: 2 + 1 + 2 + 1 + 4 glyphs, 2px for each of 3 fields.
    final size = sizeOf('<input id="t" type="date">');
    expect(size.width, closeTo(100 + 6 + 26.8, 0.01));
    expect(size.height, closeTo(14, 0.01));
  });

  test('a time shows hours, minutes and AM or PM and a clock', () {
    // --:-- AM: 2 + 1 + 2 + 1 + 2 glyphs.
    final size = sizeOf('<input id="t" type="time">');
    expect(size.width, closeTo(80 + 6 + 25.34, 0.01));
    expect(size.height, closeTo(16.5, 0.01));
  });

  test('a step under a minute adds the seconds', () {
    final size = sizeOf('<input id="t" type="time" step="1">');
    expect(size.width, closeTo(110 + 8 + 25.34, 0.01));
  });

  test('a month is as wide as its longest name', () {
    // September yyyy: 9 + 1 + 4 glyphs.
    final size = sizeOf('<input id="t" type="month">');
    expect(size.width, closeTo(140 + 4 + 26.8, 0.01));
  });

  test('a taller line makes the input taller', () {
    final size = sizeOf(
      '<input id="t" type="date" style="line-height:30px">',
    );
    expect(size.height, closeTo(32, 0.01));
  });
}
