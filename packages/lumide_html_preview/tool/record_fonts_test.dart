// Records what fontconfig answers on this machine into tool/fonts, the
// fonts the compare tools draw pages with, so a comparison with Chrome's
// screenshots taken here gives the same answer every run:
//   ../../tool/mem_cap.sh flutter test tool/record_fonts_test.dart
// Run it again after installing or removing fonts, then re-run parity.
import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

import 'shot_fonts.dart';

/// The languages of the compared pages and the probe pages, and those
/// whose fonts differ most, each with its fallback order.
const _langs = [
  'en-us',
  'en',
  'en-gb',
  FontconfigCatalog.emojiLang,
  'ar',
  'fa',
  'ur',
  'he',
  'ja',
  'zh-cn',
  'zh-tw',
  'ko',
  'th',
  'hi',
  'ru',
  'el',
  'vi',
  'ka',
];

void main() {
  test('record fontconfig', () async {
    if (!Platform.isLinux) {
      markTestSkipped('fontconfig is read on Linux');
      return;
    }
    final snapshot = await SystemFonts.readFontconfig(
      SystemFonts.runCommand,
      langs: _langs,
      patterns: [
        ...FontconfigCatalog.commonPatterns,
        for (final lang in _langs) ...FontconfigCatalog.patternsFor(lang),
      ],
    );
    expect(snapshot, isNotNull, reason: 'fc-list did not run');
    if (snapshot == null) return;
    final file = File(shotFontsPath)..parent.createSync(recursive: true);
    file.writeAsBytesSync(gzip.encode(utf8.encode(snapshot.toText())));
    stdout.writeln('recorded ${snapshot.sorts.length} languages in $file');
  });
}
