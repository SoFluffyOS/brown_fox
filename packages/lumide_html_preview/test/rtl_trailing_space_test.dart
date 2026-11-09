import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

// A line of a paragraph that reads from the right, ending inside a run of
// Latin words with the space before an Arabic comma it wraps after: the
// space goes to the line's end on the left (rule L1 of the bidirectional
// algorithm), so the Latin words stand against the Arabic before them.
// The text engine kept the space, and the zero-width space the line wraps
// at, inside the Latin run, between it and the Arabic, which moved the
// Latin words a space's width to the left; on the Arabic Wikipedia's
// coffee article the line beside a figure ran a word over. Chrome's
// offsets were measured on this page with the fonts this recording names.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a space a right-to-left line ends with does not part its runs', () {
    final recording = File('tool/fonts/fontconfig.txt.gz');
    if (!Platform.isLinux || !recording.existsSync()) {
      markTestSkipped('no recording of this machine\'s fontconfig');
      return;
    }
    final fonts = SystemFonts.recorded(
      utf8.decode(gzip.decode(recording.readAsBytesSync())),
    );
    final resolver = FontResolver()..usePlatformFonts(fonts);
    final document = FluffyDocument(fonts: resolver..documentLang = 'ar')
      ..loadString(
        '<!doctype html><html lang="ar" dir="rtl"><body style="margin:0;'
        'font:16px/26px sans-serif"><p style="margin:0;width:469.6px">'
        '<i>وكافيا ارابيكا؛</i> أما أقل الأنواع شيوعاً فهي '
        '<i id="latin">liberica ،excelsa ،stenophylla ،mauritiana '
        '،racemosa.</i> حيث يتم زراعتهم غالباً في أمريكا اللاتينية</p>',
      )
      ..pump(1280, 800);
    addTearDown(document.dispose);
    final text = document.arena.firstChildIdx[document.byId('latin')];
    final rects = ClientRects(
      document.layout,
    ).textRects(text, 0, document.arena.textOf(text).length);
    // Chrome: "liberica ،excelsa" from 900.39, 114.55 wide, on the first
    // line; the rest from 1029.72 on the second.
    expect(rects.first.left, closeTo(900.39, 0.05));
    expect(rects.first.width, closeTo(114.55, 0.05));
    expect(rects.last.left, closeTo(1029.72, 0.05));
  });
}
