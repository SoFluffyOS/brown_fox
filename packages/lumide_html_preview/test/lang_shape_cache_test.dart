import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

// Paragraphs that say the same thing in the same font list are laid out
// once and share their lines; text in another language takes other
// generic fonts, so it is laid out on its own. "Copy text" in sans-serif
// is a 24px line in Japanese (Noto Sans CJK JP) and an 18px one in English
// (Liberation Sans) in Chrome, where the second of two such paragraphs on
// a page took the first's line, whichever language it was in.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the same text in two languages is laid out in each one\'s fonts', () {
    final recording = File('tool/fonts/fontconfig.txt.gz');
    if (!Platform.isLinux || !recording.existsSync()) {
      markTestSkipped('no recording of this machine\'s fontconfig');
      return;
    }
    final fonts = SystemFonts.recorded(
      utf8.decode(gzip.decode(recording.readAsBytesSync())),
    );
    final resolver = FontResolver()..usePlatformFonts(fonts);
    if (resolver.resolve('sans-serif', lang: 'ja').family ==
        resolver.resolve('sans-serif').family) {
      markTestSkipped('Japanese takes the same sans-serif here');
      return;
    }
    final document = FluffyDocument(fonts: resolver..documentLang = 'en')
      ..loadString(
        '<!DOCTYPE html><html lang="en"><body style="margin:0;'
        'font:16px sans-serif"><div id="ja" lang="ja">Copy text</div>'
        '<div id="en">Copy text</div><div id="ja2" lang="ja">Copy text'
        '</div>',
      )
      ..pump(400, 300);
    addTearDown(document.dispose);
    expect(document.boxOf('en').height, isNot(document.boxOf('ja').height));
    expect(document.boxOf('ja2').height, document.boxOf('ja').height);
  });
}
