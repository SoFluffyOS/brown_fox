import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

double _width(String text, ResolvedFont font) {
  final builder = ui.ParagraphBuilder(ui.ParagraphStyle(fontSize: 16))
    ..pushStyle(
      ui.TextStyle(
        fontSize: 16,
        fontFamily: font.family,
        fontFamilyFallback: font.fallbacks,
      ),
    )
    ..addText(text);
  final paragraph = builder.build()
    ..layout(const ui.ParagraphConstraints(width: 10000));
  final width = paragraph.maxIntrinsicWidth;
  paragraph.dispose();
  return width;
}

void main() {
  test('the system locale gives the language fontconfig is asked in', () {
    expect(SystemFonts.localeLang('en_US.UTF-8'), 'en-us');
    expect(SystemFonts.localeLang('ar_EG.utf8@latin'), 'ar-eg');
    expect(SystemFonts.localeLang('C'), 'en-us');
    expect(SystemFonts.localeLang(''), 'en-us');
  });

  test("a page's root language picks the fonts it falls back to", () {
    final fonts = FontResolver();
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: '/page.html',
      fonts: fonts,
    );
    addTearDown(session.dispose);
    session.reload("<!DOCTYPE html><HTML dir=rtl LANG='ar'><p>x</p>");
    expect(fonts.documentLang, 'ar');
    session.reload('<html><p>x</p>');
    expect(fonts.documentLang, isNull);
  });

  group('the app on this machine', () {
    PlatformFonts? fonts;
    setUpAll(() async {
      if (!Platform.isLinux) return;
      fonts = await SystemFonts.load(
        run: SystemFonts.runCommand,
        lang: 'en-us',
      );
    });

    bool has(String family) =>
        fonts?.catalog.facesOf(family).isNotEmpty ?? false;

    test('finds a family a page names through fontconfig', () {
      final platform = fonts;
      if (platform == null || !has('Ubuntu')) {
        markTestSkipped('no fontconfig or no Ubuntu font here');
        return;
      }
      final resolver = FontResolver()..usePlatformFonts(platform);
      expect(resolver.resolve('Ubuntu, sans-serif').family, 'Ubuntu');
      expect(platform.loader.loadedFaces, greaterThan(0));
    });

    test('draws Arabic in Noto Sans Arabic, as Chrome does', () {
      final platform = fonts;
      if (platform == null ||
          !has('Noto Sans Arabic') ||
          !has('Liberation Sans')) {
        markTestSkipped('no fontconfig or no Noto Sans Arabic here');
        return;
      }
      final resolver = FontResolver()..usePlatformFonts(platform);
      resolver.prepareText('قهوة جميلة', 'Liberation Sans');
      expect(
        resolver.resolve('Liberation Sans').fallbacks,
        contains('NotoSansArabic'),
      );
    });

    test('sets symbols as wide as Chrome does', () {
      final platform = fonts;
      if (platform == null || !has('DejaVu Sans') || !has('Liberation Sans')) {
        markTestSkipped('no fontconfig or no DejaVu Sans here');
        return;
      }
      final resolver = FontResolver()..usePlatformFonts(platform);
      resolver.prepareText('✓✗☀♠', 'Liberation Sans');
      // Chrome: three in DejaVu Sans, the spade in Liberation Sans.
      expect(
        _width('✓✗☀♠', resolver.resolve('Liberation Sans')),
        closeTo(49.656, 0.02),
      );
    });
  });
}
