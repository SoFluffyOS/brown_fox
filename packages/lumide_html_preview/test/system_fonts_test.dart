import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

double _width(
  String text,
  ResolvedFont font, {
  double size = 16,
  ui.Locale? locale,
}) {
  final builder = ui.ParagraphBuilder(ui.ParagraphStyle(fontSize: size))
    ..pushStyle(
      ui.TextStyle(
        fontSize: size,
        fontFamily: font.family,
        fontFamilyFallback: font.fallbacks,
        locale: locale,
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

  test("a page's language is the locale its text is shaped in", () {
    final fonts = FontResolver()..documentLang = 'zh-hant-tw';
    expect(
      fonts.documentLocale,
      const ui.Locale.fromSubtags(
        languageCode: 'zh',
        scriptCode: 'Hant',
        countryCode: 'TW',
      ),
    );
    fonts.documentLang = null;
    expect(fonts.documentLocale, isNull);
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

    test('shapes a Korean page with the Korean space, as Chrome does', () {
      final platform = fonts;
      if (platform == null || !has('Noto Sans CJK KR')) {
        markTestSkipped('no fontconfig or no Noto Sans CJK here');
        return;
      }
      final resolver = FontResolver()
        ..usePlatformFonts(platform)
        ..documentLang = 'ko';
      final font = resolver.resolve('Noto Sans CJK KR');
      final locale = resolver.documentLocale;
      final apart = _width('한 국', font, size: 100, locale: locale);
      final together = _width('한국', font, size: 100, locale: locale);
      // Chrome: 0.28em, where the font's own space is 0.224em.
      expect(apart - together, closeTo(28, 0.02));
    });

    test('a run of spaces alone on a Korean page takes the Korean space', () {
      final platform = fonts;
      if (platform == null || !has('Noto Sans CJK KR')) {
        markTestSkipped('no fontconfig or no Noto Sans CJK here');
        return;
      }
      final document = FluffyDocument(
        fonts: FontResolver()
          ..usePlatformFonts(platform)
          ..documentLang = 'ko',
      );
      document.loadString(
        '<!DOCTYPE html><html lang="ko"><body style="margin:0">'
        '<p style="font:100px \'Noto Sans CJK KR\';white-space:pre">'
        '<span id="one" style="display:inline-block"><b> </b></span>'
        '<span id="two" style="display:inline-block"><span>  </span></span>'
        '</p>',
      );
      document.pump(800, 600);
      // Chrome shapes the spaces in the page's script: 0.28em each, where
      // the text engine shaped them in none, 0.224em.
      expect(document.boxOf('one').width, closeTo(28, 0.02));
      expect(document.boxOf('two').width, closeTo(56, 0.02));
    });

    test('stands lines with emoji as tall as Chrome does', () {
      final platform = fonts;
      if (platform == null ||
          !has('Noto Color Emoji') ||
          !has('Liberation Serif')) {
        markTestSkipped('no fontconfig or no Noto Color Emoji here');
        return;
      }
      final document = FluffyDocument(
        fonts: FontResolver()..usePlatformFonts(platform),
      );
      addTearDown(document.dispose);
      document.loadString(
        '<!DOCTYPE html><body style="margin:0">'
        '<div style="font:bold 24px \'Times New Roman\'">'
        '<div id="form">Fast Track \u23f1\ufe0f</div>'
        '<div id="text">Fast Track \u23f1</div>'
        '<div id="copy">Copy \u00a9\ufe0f</div></div>'
        '<div style="font:16px \'Times New Roman\'">'
        '<div>Text forms \u23f1 \u2702 \u269b \u26a1 \u2605</div>'
        '<div id="globe">\u{1f30d} Internationalization</div></div>',
      );
      document.pump(800, 600);
      // Chrome draws ⏱️ and ©️ in Noto Color Emoji and ⏱ in a text face
      // that reaches further; 🌍 is in the color emoji font whatever text
      // faces came before it.
      expect(document.boxOf('form').height, 28);
      expect(document.boxOf('text').height, 41);
      expect(document.boxOf('copy').height, 28);
      expect(document.boxOf('globe').height, 19);
    });

    test('lays out text trimmed otherwise on its own, as Chrome does', () {
      final platform = fonts;
      if (platform == null || !has('Noto Sans CJK JP')) {
        markTestSkipped('no fontconfig or no Noto Sans CJK here');
        return;
      }
      final document = FluffyDocument(
        fonts: FontResolver()..usePlatformFonts(platform),
      );
      addTearDown(document.dispose);
      const text = 'あいうえおかきくけこさしすせそ」';
      document.loadString(
        '<!DOCTYPE html><html lang="ja"><body style="margin:0">'
        '<div style="width:202px;font:13px/17px sans-serif">'
        '<p id="normal" style="margin:0">$text</p>'
        '<p id="spaced" style="margin:0;text-spacing-trim:space-all">$text'
        '</p></div>',
      );
      document.pump(800, 600);
      // Chrome sets the closing bracket half wide to fit the first line, but
      // not under space-all; paragraphs that say the same thing in the same
      // font shared the lines of the first.
      expect(document.boxOf('normal').height, 17);
      expect(document.boxOf('spaced').height, 34);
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
