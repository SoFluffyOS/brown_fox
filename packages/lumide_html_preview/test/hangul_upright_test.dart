import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

// Hangul syllables stand upright in vertical lines and advance an em down
// the line in Chrome, in Noto Sans CJK as in any font: its vertical
// metrics give every glyph a square em. Across the line the same font
// advances them 0.92em, and the room they took down the line here was that
// advance: two syllables at 16px were 29.45px long where Chrome's are 32,
// and a cell of a vertical table of Korean names 2.55px short.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('upright Hangul advances an em down a vertical line', () {
    final recording = File('tool/fonts/fontconfig.txt.gz');
    if (!Platform.isLinux || !recording.existsSync()) {
      markTestSkipped('no recording of this machine\'s fontconfig');
      return;
    }
    final fonts = SystemFonts.recorded(
      utf8.decode(gzip.decode(recording.readAsBytesSync())),
    );
    final resolver = FontResolver()..usePlatformFonts(fonts);
    final document = FluffyDocument(fonts: resolver..documentLang = 'en')
      ..loadString(
        '<!DOCTYPE html><html lang="en"><body style="margin:0;'
        'font:16px sans-serif"><style>div{writing-mode:vertical-rl;'
        'display:inline-block}</style>'
        '<div id="en">기린</div>'
        '<div id="ko" lang="ko">기린</div>'
        '<div id="words">기린 기린</div>'
        '<div id="kana">あい</div>',
      )
      ..pump(800, 600);
    addTearDown(document.dispose);
    final rects = ClientRects(document.layout);
    double height(String id) =>
        rects.offsetBox(document.byId(id))?.height ?? -1;
    expect(height('en'), 32);
    expect(height('ko'), 32);
    // Chrome: four syllables and a space of Liberation Sans.
    expect(height('words'), closeTo(68.45, 0.01));
    expect(height('kana'), closeTo(32, 0.03));
  });
}
