import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Form controls sized as Chrome sizes them with their native look. Ahem
/// reaches 0.8em above the baseline and 0.2em below, with no line gap, and
/// draws every glyph a font size wide.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const font = 'select, input, button { font-size: 20px }';

  test('a select drawn with appearance none is its line height tall', () {
    final document = layoutHtml(
      '<select id="a" style="appearance:none;line-height:30px">'
      '<option>a</option></select>',
      css: font,
    );
    // 30 for the line and its 1px border.
    expect(document.boxOf('a').height, closeTo(32, 0.01));
  });

  test('a select drawn with appearance none is its widest option wide, '
      'with no room for an arrow', () {
    final document = layoutHtml(
      '<select id="a" style="appearance:none"><option>ab</option>'
      '<option>abcd</option></select>',
      css: font,
    );
    // 80 for the option and its 1px border.
    expect(document.boxOf('a').width, closeTo(82, 0.01));
  });

  test('a drop-down select is its font tall, a pixel above and below, and '
      'its widest option wide with room for the arrow', () {
    final document = layoutHtml(
      '<select id="a"><option>ab</option><option>abcd</option></select>'
      '<br><select id="b" style="line-height:60px"><option>a</option>'
      '</select><br><select id="c" style="height:30px;padding:0 5px">'
      '<option>a</option></select>',
      css: font,
    );
    // 16 + 4 for the font, 2 more, and its 1px border.
    expect(document.boxOf('a').height, closeTo(24, 0.01));
    expect(document.boxOf('a').width, closeTo(80 + 20 + 2, 0.01));
    expect(document.boxOf('b').height, closeTo(24, 0.01));
    // Its height includes its border and padding.
    expect(document.boxOf('c').height, closeTo(30, 0.01));
    expect(document.boxOf('c').width, closeTo(20 + 20 + 10 + 2, 0.01));
  });

  test('a select shown as a list box has rows of its font', () {
    final document = layoutHtml(
      '<select id="a" multiple><option>ab</option></select>'
      '<select id="b" size="3"><option>ab</option></select>',
      css: font,
    );
    // A row is 1.2em (Ahem's 20px line is less) and a pixel of padding.
    expect(document.boxOf('a').height, closeTo(4 * 25 + 2, 0.01));
    expect(document.boxOf('b').height, closeTo(3 * 25 + 2, 0.01));
    expect(document.boxOf('b').width, closeTo(40 + 4 + 2, 0.01));
  });

  test('a text field takes its line height only above its font size, as '
      'Chrome does', () async {
    const liberation =
        '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf';
    if (!File(liberation).existsSync()) {
      markTestSkipped('Liberation Sans is not installed');
      return;
    }
    final loader = FontLoader('LiberationSans')
      ..addFont(
        Future.value(ByteData.sublistView(File(liberation).readAsBytesSync())),
      );
    await loader.load();
    final document = FluffyDocument(
      fonts: FontResolver(
        sansSerif: 'LiberationSans',
        serif: 'LiberationSans',
        monospace: 'LiberationSans',
      ),
    );
    const field = 'padding:0;border:0;font:14px sans-serif';
    document.loadString(
      '<input id="a" style="$field;line-height:15px">'
      '<input id="b" style="$field;line-height:14px">'
      '<input id="c" style="$field;line-height:20px">',
    );
    document.pump(800, 600);
    // Chrome 155: 15, and the font's own 16 for a line no taller than
    // the text.
    expect(document.boxOf('a').height, 15);
    expect(document.boxOf('b').height, 16);
    expect(document.boxOf('c').height, 20);
  });

  test('a select drawn with appearance none and a normal line height is '
      'its font\'s ascent and descent tall, without the line gap, as Chrome '
      'draws it', () async {
    const liberation =
        '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf';
    if (!File(liberation).existsSync()) {
      markTestSkipped('Liberation Sans is not installed');
      return;
    }
    final loader = FontLoader('LiberationSans')
      ..addFont(
        Future.value(ByteData.sublistView(File(liberation).readAsBytesSync())),
      );
    await loader.load();
    final document = FluffyDocument(
      fonts: FontResolver(
        sansSerif: 'LiberationSans',
        serif: 'LiberationSans',
        monospace: 'LiberationSans',
      ),
    );
    const select = 'appearance:none;padding:0;border:0;font:sans-serif';
    document.loadString(
      '<select id="a" style="$select;font-size:16px"><option>x</option>'
      '</select><select id="b" style="$select;font-size:24px"><option>x'
      '</option></select>',
    );
    document.pump(800, 600);
    // Chrome 155: 14 and 3, 22 and 5, where the normal line is 18 and 28.
    expect(document.boxOf('a').height, 17);
    expect(document.boxOf('b').height, 27);
  });

  test('an input button with its native look ignores line-height', () {
    final document = layoutHtml(
      '<input id="a" type="submit" value="x" style="line-height:60px">'
      '<input id="b" type="submit" value="x" '
      'style="line-height:60px;border:1px solid">',
      css: font,
    );
    // 20 for the font, 1px padding and a 2px border each side.
    expect(document.boxOf('a').height, closeTo(26, 0.01));
    expect(document.boxOf('b').height, closeTo(64, 0.01));
  });

  test('a select stands on the baseline of its text', () {
    final document = layoutHtml(
      '<div id="d" style="font-size:20px">x<select id="s"><option>a'
      '</option></select></div>',
      css: font,
    );
    // Its text stands 1 + 1 + 16 below its top, on the line's baseline,
    // which it lowers from 16 to 18; it reaches 6 below it.
    expect(document.boxOf('s').y, closeTo(0, 0.01));
    expect(document.boxOf('d').height, closeTo(24, 0.01));
  });

  test('checkboxes and radios have their margins and stand on the bottom '
      'of their border box', () {
    final document = layoutHtml(
      '<div id="d" style="font-size:20px">x<input id="c" type="checkbox">'
      '<input id="r" type="radio"></div>',
    );
    expect(document.boxOf('c').x, closeTo(20 + 4, 0.01));
    expect(document.boxOf('r').x, closeTo(20 + 4 + 13 + 3 + 5, 0.01));
    // Both end on the baseline, 16 down.
    expect(document.boxOf('c').y, closeTo(16 - 13, 0.01));
    expect(document.boxOf('r').y, closeTo(16 - 13, 0.01));
    // The checkbox's bottom margin hangs 3 below it, less than the text.
    expect(document.boxOf('d').height, closeTo(20, 0.01));
  });
}
