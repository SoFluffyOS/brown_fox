import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

// Chrome's user-agent sheet gives form controls the control system font,
// which it names Arial wherever there is no desktop to ask, so a button's
// first font is the same in every language. A "Copy" button on a Japanese
// page is 21px tall in Chrome, as on an English one; it took the Japanese
// sans-serif (Noto Sans CJK JP) here and was 25px. Japanese text in the
// button still takes the Japanese font for its glyphs and its line.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a control takes the same first font in every language', () {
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
    final document = FluffyDocument(fonts: resolver..documentLang = 'ja')
      ..loadString(
        '<!DOCTYPE html><html lang="ja"><body style="margin:0">'
        '<div><button id="ja">Copy</button></div>'
        '<div lang="en"><button id="en">Copy</button></div>'
        '<div><button id="kana">コピー</button></div>',
      )
      ..pump(400, 300);
    addTearDown(document.dispose);
    expect(document.boxOf('ja').height, document.boxOf('en').height);
    expect(
      document.boxOf('kana').height,
      greaterThan(document.boxOf('ja').height),
    );
  });
}
