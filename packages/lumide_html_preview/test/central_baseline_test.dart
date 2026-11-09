import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

// On a vertical line Chrome centres every font on the central baseline as
// whole pixels: a font's rounded height split in two, the odd pixel over
// the baseline. Arial at 13.33px (12 up, 3 down) is centred 8 and 7 there,
// not 7.5 and 7.5, and a fallback font in the text centres its own height
// the same way. Chrome's offsets below were measured on the page with the
// fonts this recording names; the spans and the box stood half a pixel
// off them, and a paragraph with a box of Japanese text in Arial was a
// pixel too wide.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('vertical lines centre fonts on whole pixels', () {
    final recording = File('tool/fonts/fontconfig.txt.gz');
    if (!Platform.isLinux || !recording.existsSync()) {
      markTestSkipped('no recording of this machine\'s fontconfig');
      return;
    }
    final fonts = SystemFonts.recorded(
      utf8.decode(gzip.decode(recording.readAsBytesSync())),
    );
    final resolver = FontResolver()..usePlatformFonts(fonts);
    final japanese = resolver.resolve('sans-serif', lang: 'ja').family ?? '';
    if (!japanese.contains('CJK')) {
      markTestSkipped('Japanese takes no CJK sans-serif here');
      return;
    }
    const arial = 'font:13.3333px Arial';
    final document = FluffyDocument(fonts: resolver..documentLang = 'ja')
      ..loadString(
        '<!DOCTYPE html><html lang="ja"><body style="margin:0">'
        '<style>p{writing-mode:vertical-rl;height:300px;margin:0;'
        'font:16px sans-serif}</style>'
        '<p><span id="latin" style="$arial">Copy</span></p>'
        '<p><span id="kana" style="display:inline-block;$arial">'
        'コピー</span></p>'
        '<p id="line" style="font:16px Arial"><span id="own" '
        'style="display:inline-block;$arial">コピー</span></p>',
      )
      ..pump(1280, 800);
    addTearDown(document.dispose);
    final rects = ClientRects(document.layout);
    double left(String id) => rects.offsetBox(document.byId(id))?.left ?? -1;
    double width(String id) => rects.offsetBox(document.byId(id))?.width ?? -1;
    expect(left('latin'), 5);
    expect(left('kana'), 3);
    expect(left('own'), 0);
    expect(width('line'), 19);
  });
}
