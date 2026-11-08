import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fontconfig_fixture.dart';

/// A resolver over the fixture whose faces load without touching the text
/// engine, with what was loaded in [loaded].
(FontResolver, List<String>) _resolver({String? lang}) {
  final loaded = <String>[];
  final fonts = PlatformFonts(
    FontconfigCatalog(fixtureSnapshot()),
    SystemFontLoader(
      read: (path) => Uint8List(16),
      register: (bytes, family) => loaded.add(family),
    ),
  );
  final resolver = FontResolver()..usePlatformFonts(fonts);
  if (lang != null) resolver.documentLang = lang;
  return (resolver, loaded);
}

void main() {
  group('names', () {
    test('an installed family is loaded and used by its own name', () {
      final (resolver, loaded) = _resolver();
      final font = resolver.resolve('Ubuntu, sans-serif');
      expect(font.family, 'Ubuntu');
      expect(font.fallbacks, ['LiberationSans']);
      // The family after it loads when a character needs it.
      expect(loaded, ['Ubuntu']);
      resolver.prepareText('\u0250', 'Ubuntu, sans-serif');
      expect(loaded, ['Ubuntu', 'LiberationSans', 'LiberationSans']);
    });

    test('a CJK family a page names loads its bold face too', () {
      final (resolver, loaded) = _resolver();
      expect(resolver.resolve('Noto Sans CJK JP').family, 'NotoSansCJKJP');
      // Chrome draws its bold in Noto Sans CJK Bold, not emboldened.
      expect(loaded, ['NotoSansCJKJP', 'NotoSansCJKJP']);
    });

    test('missing names are skipped, metric equivalents taken', () {
      final (resolver, _) = _resolver();
      expect(resolver.resolve('Verdana, Arial').family, 'LiberationSans');
      expect(resolver.resolve('"Segoe UI", Roboto').family, 'LiberationSerif');
      // Blink tries Arial for a missing Helvetica.
      expect(resolver.resolve('Helvetica, serif').family, 'LiberationSans');
    });

    test('a page without a font is in the standard font', () {
      final (resolver, _) = _resolver();
      expect(resolver.resolve(null).family, 'LiberationSerif');
      expect(resolver.resolve('cursive').family, 'LiberationSerif');
      expect(
        resolver.resolve('-apple-system, BlinkMacSystemFont').family,
        'LiberationSerif',
      );
    });

    test('generic families resolve as Chrome resolves them on Linux', () {
      final (resolver, _) = _resolver();
      expect(resolver.resolve('monospace').family, 'DejaVuSansMono');
      expect(resolver.resolve('system-ui').family, 'NotoSans');
      expect(resolver.resolve('emoji').family, 'NotoColorEmoji');
    });

    test('a page font comes before an installed one of the same name', () {
      final (resolver, _) = _resolver();
      resolver.alias('Ubuntu', 'fx_Ubuntu');
      expect(resolver.resolve('Ubuntu').family, 'fx_Ubuntu');
    });

    test('text in another language than the page gets the generic '
        'families of its own', () {
      final (resolver, _) = _resolver();
      expect(
        resolver.resolve('sans-serif', lang: 'ja').family,
        'NotoSansCJKJP',
      );
      expect(resolver.resolve('serif', lang: 'ja').family, 'NotoSerifCJKJP');
      expect(resolver.resolve('sans-serif').family, isNot('NotoSansCJKJP'));
      expect(resolver.localeFor('ja')?.languageCode, 'ja');
      expect(resolver.localeFor(null), isNull);
    });

    test('Japanese pages get the CJK fonts for generic families', () {
      final (resolver, _) = _resolver(lang: 'ja');
      expect(resolver.resolve('sans-serif').family, 'NotoSansCJKJP');
      expect(resolver.resolve('serif').family, 'NotoSerifCJKJP');
      expect(resolver.resolve(null).family, 'NotoSansCJKJP');
    });
  });

  group('characters no font of the text has', () {
    test('load the face Chrome falls back to, after the text fonts', () {
      final (resolver, loaded) = _resolver();
      final before = resolver.fallbackVersion;
      final measured = resolver.version;
      resolver.prepareText('قهوة ქართული', 'Liberation Sans');
      expect(resolver.fallbackVersion, greaterThan(before));
      expect(resolver.version, measured);
      expect(resolver.resolve('Liberation Sans').fallbacks, [
        'NotoSansArabic',
        'NotoSansGeorgian',
      ]);
      expect(loaded, containsAll(['NotoSansArabic', 'NotoSansGeorgian']));
    });

    test('symbols the text font has stay in it', () {
      final (resolver, _) = _resolver();
      resolver.prepareText('✓✗☀♠', 'Liberation Sans');
      expect(resolver.resolve('Liberation Sans').fallbacks, ['DejaVuSans']);
      resolver.prepareText('♠ → ', 'Liberation Sans');
      expect(resolver.resolve('Liberation Sans').fallbacks, ['DejaVuSans']);
    });

    test(
      'a fallback face named elsewhere does not stand for the text fonts',
      () {
        final (resolver, _) = _resolver();
        resolver
          ..resolve('DejaVu Sans')
          ..prepareText('✓', 'Liberation Sans')
          ..prepareText('ქართული', 'Liberation Sans');
        expect(resolver.resolve('Liberation Sans').fallbacks, [
          'NotoSansGeorgian',
          'DejaVuSans~fallback',
        ]);
      },
    );

    test('fall back to the upright face alone, apart from the bold of the '
        'same family a page names, which Chrome does not take for them', () {
      final (named, namedLoaded) = _resolver();
      expect(named.resolve('DejaVu Sans').family, 'DejaVuSans');
      named.prepareText('✓', 'Liberation Sans');
      expect(named.resolve('Liberation Sans').fallbacks, [
        'DejaVuSans~fallback',
      ]);
      expect(namedLoaded, [
        'DejaVuSans',
        'DejaVuSans',
        'LiberationSans',
        'LiberationSans',
        'DejaVuSans~fallback',
      ]);
      final (fallen, fallenLoaded) = _resolver();
      fallen.prepareText('✓', 'Liberation Sans');
      expect(fallen.resolve('Liberation Sans').fallbacks, ['DejaVuSans']);
      expect(fallen.resolve('DejaVu Sans').family, 'DejaVuSans~named');
      expect(
        fallenLoaded.where((family) => family.startsWith('DejaVu')),
        ['DejaVuSans', 'DejaVuSans~named', 'DejaVuSans~named'],
      );
    });

    test("follow the document's language", () {
      final (resolver, _) = _resolver(lang: 'ar');
      resolver.prepareText('ქართული', 'Liberation Sans');
      expect(resolver.resolve('Liberation Sans').fallbacks, ['DejaVuSans']);
    });

    test("follow the text's own language over the document's", () {
      final (resolver, _) = _resolver();
      resolver.prepareText('ქართული', 'Liberation Sans', lang: 'ar');
      expect(resolver.resolve('Liberation Sans', lang: 'ar').fallbacks, [
        'DejaVuSans',
      ]);
    });

    test('emoji go to the color emoji font', () {
      final (resolver, _) = _resolver();
      resolver.prepareText('ok 😀', 'Liberation Sans');
      expect(resolver.resolve('Liberation Sans').fallbacks, ['NotoColorEmoji']);
    });

    test('emoji put their font ahead of the fallbacks of other text', () {
      final (resolver, _) = _resolver();
      expect(resolver.resolveEmoji('Liberation Sans'), isNull);
      resolver.prepareText('✓ 😀', 'Liberation Sans');
      expect(resolver.resolve('Liberation Sans').fallbacks, [
        'DejaVuSans',
        'NotoColorEmoji',
      ]);
      expect(resolver.resolveEmoji('Liberation Sans')?.fallbacks, [
        'NotoColorEmoji',
        'DejaVuSans',
      ]);
      expect(resolver.resolveEmoji('Ubuntu, Liberation Sans')?.fallbacks, [
        'LiberationSans',
        'NotoColorEmoji',
        'DejaVuSans',
      ]);
    });

    test('Latin text in a font without Latin letters falls back too', () {
      final (resolver, _) = _resolver();
      resolver.prepareText('abc', 'Noto Sans Arabic');
      expect(resolver.resolve('Noto Sans Arabic').fallbacks, ['NotoSans']);
    });

    test('plain Latin text loads nothing and changes nothing', () {
      final (resolver, loaded) = _resolver();
      resolver.resolve('Liberation Sans');
      final before = resolver.fallbackVersion;
      final count = loaded.length;
      resolver.prepareText('Hello, world', 'Liberation Sans');
      expect(resolver.fallbackVersion, before);
      expect(loaded, hasLength(count));
    });

    test('every face is loaded once for the process', () {
      final loaded = <String>[];
      final fonts = PlatformFonts(
        FontconfigCatalog(fixtureSnapshot()),
        SystemFontLoader(
          read: (path) => Uint8List(16),
          register: (bytes, family) => loaded.add(family),
        ),
      );
      for (var page = 0; page < 3; page++) {
        (FontResolver()..usePlatformFonts(fonts))
          ..resolve('Ubuntu')
          ..prepareText('ქართული', 'Ubuntu');
      }
      expect(loaded, ['Ubuntu', 'NotoSansGeorgian']);
    });
  });

  group('the emoji form a variation selector asks for', () {
    test('a character with the selector is drawn in the color emoji font, '
        'ahead of the families that have its text form', () {
      // Chrome draws ☀️ in Noto Color Emoji where DejaVu Sans, which comes
      // first, has a black and white ☀; measured in DejaVu Sans, a line
      // with ⏱️ stood 13px taller than Chrome's on docusaurus.io.
      final (resolver, _) = _resolver();
      const text = 'x ☀️ y';
      resolver.prepareText(text, 'Liberation Sans');
      expect(resolver.hintedFaces(text, 'Liberation Sans'), [
        (2, 4, 'NotoColorEmoji'),
      ]);
      resolver.prepareText(text, 'DejaVu Sans');
      expect(resolver.hintedFaces(text, 'DejaVu Sans'), [
        (2, 4, 'NotoColorEmoji'),
      ]);
    });

    test('a selector after a character below the emoji blocks marks it '
        'too', () {
      // ©️ is drawn in color by Chrome; the quick pass over plain text
      // stepped past the © to the selector after it.
      expect(EmojiPresentation.runsIn('Copy ©️ ©'), [(5, 7)]);
      expect(EmojiPresentation.runsIn('©️'), [(0, 2)]);
      expect(EmojiPresentation.runsIn('Copy ©'), isNull);
    });

    test('the same character without the selector keeps its text face', () {
      final (resolver, _) = _resolver();
      const text = 'x ☀ y';
      resolver.prepareText(text, 'Liberation Sans');
      expect(resolver.hintedFaces(text, 'Liberation Sans'), isEmpty);
    });

    test('a selector after a character the emoji font lacks changes '
        'nothing', () {
      final (resolver, _) = _resolver();
      const text = 'x ←️ y';
      resolver.prepareText(text, 'Liberation Sans');
      expect(resolver.hintedFaces(text, 'Liberation Sans'), isEmpty);
    });
  });

  group('the faces Chrome picks by a hint character', () {
    test('a lone corner bracket takes its own face in the language', () {
      final (resolver, _) = _resolver();
      resolver.prepareText('x「', 'Liberation Sans');
      expect(resolver.hintedFaces('x「', 'Liberation Sans'), [
        (1, 2, 'NotoSansMongolian'),
      ]);
      expect(
        resolver.resolveFaced('Liberation Sans', 'NotoSansMongolian').fallbacks,
        ['NotoSansMongolian', 'NotoSansCJKJP'],
      );
    });

    test('a joiner that starts Arabic text is drawn in the letters\' face', () {
      // The joiner keeps a bold letter joined to the regular one before:
      // drawn in the first font of the list, it left the letter alone.
      final (resolver, _) = _resolver(lang: 'ar');
      const text = '\u200d\u0628\u0628\u200d';
      resolver.prepareText(text, 'Liberation Sans');
      expect(resolver.hintedFaces(text, 'Liberation Sans'), [
        (0, 4, 'NotoSansArabic'),
      ]);
      const inside = '\u0628\u200d\u0628';
      resolver.prepareText(inside, 'Liberation Sans');
      expect(resolver.hintedFaces(inside, 'Liberation Sans'), isEmpty);
    });

    test('a bracket with an ideograph takes the face of the ideograph', () {
      final (resolver, _) = _resolver();
      resolver.prepareText('x「次」', 'Liberation Sans');
      expect(resolver.hintedFaces('x「次」', 'Liberation Sans'), isEmpty);
    });

    test('two marks before an ideograph take the face of the second', () {
      final (resolver, _) = _resolver();
      resolver.prepareText('x「「次', 'Liberation Sans');
      expect(resolver.hintedFaces('x「「次', 'Liberation Sans'), [
        (1, 3, 'NotoSansMongolian'),
      ]);
    });

    test('a closing bracket after Latin text is a run of its own', () {
      final (resolver, _) = _resolver();
      resolver.prepareText('「次x」', 'Liberation Sans');
      expect(resolver.hintedFaces('「次x」', 'Liberation Sans'), [
        (3, 4, 'NotoSansMongolian'),
      ]);
    });
  });
}
