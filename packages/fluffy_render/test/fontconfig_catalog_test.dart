import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fontconfig_fixture.dart';

void main() {
  group('names', () {
    final catalog = FontconfigCatalog(fixtureSnapshot());

    test('an installed family answers to any of its names, in any case', () {
      expect(catalog.familyFor('Ubuntu'), 'Ubuntu');
      expect(catalog.familyFor('liberation sans'), 'Liberation Sans');
      expect(catalog.familyFor('Noto Sans CJK'), 'Noto Sans CJK JP');
    });

    test('a missing font is replaced only by one of its metric class', () {
      expect(catalog.familyFor('Arial'), 'Liberation Sans');
      expect(catalog.familyFor('Times New Roman'), 'Liberation Serif');
      expect(catalog.familyFor('Courier New'), isNull);
      expect(catalog.familyFor('Verdana'), isNull);
      expect(catalog.familyFor('Helvetica'), isNull);
    });

    test('the faces of a family exclude the instances of a variable font', () {
      final faces = catalog.facesOf('Ubuntu');
      expect(faces, hasLength(1));
      expect(faces.single.bold, isFalse);
      expect(catalog.facesOf('Liberation Sans'), hasLength(2));
    });
  });

  group('generic families', () {
    final catalog = FontconfigCatalog(fixtureSnapshot());

    test('resolve through the fonts Chrome names on Linux', () {
      expect(catalog.genericFamily('serif', 'en-us'), 'Liberation Serif');
      expect(catalog.genericFamily('standard', 'en-us'), 'Liberation Serif');
      expect(catalog.genericFamily('sans-serif', 'en-us'), 'Liberation Sans');
      expect(catalog.genericFamily('monospace', 'en-us'), 'DejaVu Sans Mono');
      expect(catalog.genericFamily('system-ui', 'en-us'), 'Noto Sans');
      expect(catalog.genericFamily('emoji', 'en-us'), 'Noto Color Emoji');
    });

    test('cursive and fantasy resolve to nothing without their fonts', () {
      expect(catalog.genericFamily('cursive', 'en-us'), isNull);
      expect(catalog.genericFamily('fantasy', 'en-us'), isNull);
    });

    test('Japanese text takes the CJK font fontconfig gives an ideograph', () {
      expect(catalog.genericFamily('serif', 'ja'), 'Noto Serif CJK JP');
      expect(catalog.genericFamily('sans-serif', 'ja'), 'Noto Sans CJK JP');
      expect(catalog.genericFamily('standard', 'ja'), 'Noto Sans CJK JP');
      expect(catalog.genericFamily('monospace', 'ja'), 'DejaVu Sans Mono');
    });
  });

  group('fallback', () {
    test('a character goes to the first face of the order that has it', () {
      final catalog = FontconfigCatalog(fixtureSnapshot());
      expect(catalog.fallbackFor(0x0627, 'en-us')?.family, 'Noto Sans Arabic');
      expect(
        catalog.fallbackFor(0x10D0, 'en-us')?.family,
        'Noto Sans Georgian',
      );
      expect(catalog.fallbackFor(0x2713, 'en-us')?.family, 'DejaVu Sans');
      expect(catalog.fallbackFor(0x4E00, 'en-us')?.family, 'Noto Sans CJK JP');
      expect(catalog.fallbackFor(0xE000, 'en-us'), isNull);
    });

    test('Chinese and Japanese punctuation goes to a face with ideographs, '
        'as fontconfig matches it', () {
      final catalog = FontconfigCatalog(fixtureSnapshot());
      expect(catalog.fallbackFor(0x3002, 'en-us')?.family, 'Noto Sans CJK JP');
      expect(catalog.fallbackFor(0x300C, 'en-us')?.family, 'Noto Sans CJK JP');
      expect(
        catalog.fallbackFor(0x1820, 'en-us')?.family,
        'Noto Sans Mongolian',
      );
    });

    test('a face of another script with CJK punctuation ranks after the '
        'face that draws ideographs', () {
      final catalog = FontconfigCatalog(fixtureSnapshot());
      SystemFontFace face(String family) =>
          catalog.facesOf(family).firstWhere((face) => !face.bold);
      expect(
        catalog.rankOf(face('Noto Sans Mongolian'), 'en-us'),
        greaterThan(catalog.rankOf(face('Noto Sans CJK JP'), 'en-us')),
      );
      expect(
        catalog.rankOf(face('DejaVu Sans'), 'en-us'),
        lessThan(catalog.rankOf(face('Noto Sans CJK JP'), 'en-us')),
      );
    });

    test("the text's language reorders the faces", () {
      final catalog = FontconfigCatalog(fixtureSnapshot());
      // Arabic text puts DejaVu Sans, which also has Arabic, ahead of the
      // Noto fonts of other scripts.
      expect(catalog.fallbackFor(0x10D0, 'ar')?.family, 'DejaVu Sans');
      expect(catalog.fallbackFor(0x0531, 'ar')?.family, 'DejaVu Sans');
      expect(
        catalog.fallbackFor(0x0531, 'en-us')?.family,
        'Noto Sans Armenian',
      );
      expect(
        catalog.fallbackFor(0x1F600, FontconfigCatalog.emojiLang)?.family,
        'Noto Color Emoji',
      );
    });

    test('ranks follow the order of the language', () {
      final catalog = FontconfigCatalog(fixtureSnapshot());
      final dejaVu = catalog.facesOf('DejaVu Sans').first;
      final arabic = catalog.facesOf('Noto Sans Arabic').single;
      expect(
        catalog.rankOf(arabic, 'en-us'),
        lessThan(catalog.rankOf(dejaVu, 'en-us')),
      );
      expect(
        catalog.rankOf(arabic, 'ar'),
        lessThan(catalog.rankOf(dejaVu, 'ar')),
      );
    });
  });

  group('languages learned later', () {
    test('follow the default order until fontconfig answers', () async {
      final asked = <String>[];
      final catalog = FontconfigCatalog(
        fixtureSnapshot(),
        learn: (lang, patterns) async {
          asked.add('$lang ${patterns.length}');
          return FontconfigSnapshot(
            faces: '',
            sorts: {lang: '/f/DejaVuSans.ttf\t0\n'},
          );
        },
      );
      var heard = 0;
      catalog.addListener(() => heard++);
      expect(catalog.fallbackFor(0x10D0, 'ka')?.family, 'Noto Sans Georgian');
      catalog.prepare('ka');
      await Future<void>.delayed(Duration.zero);
      expect(asked, ['ka 0']);
      expect(heard, 1);
      expect(catalog.fallbackFor(0x10D0, 'ka')?.family, 'DejaVu Sans');
    });

    test('a CJK language asks for the fonts of its generic families', () {
      final asked = <List<String>>[];
      FontconfigCatalog(
        fixtureSnapshot(),
        learn: (lang, patterns) async {
          asked.add(patterns);
          return null;
        },
      ).prepare('ko');
      expect(asked.single, hasLength(3));
      expect(asked.single.first, 'serif:lang=ko:charset=ac00');
    });
  });

  test('a snapshot reads back what it wrote', () {
    final snapshot = fixtureSnapshot();
    final again = FontconfigSnapshot.parse(snapshot.toText());
    expect(again.faces, snapshot.faces);
    expect(again.sorts, snapshot.sorts);
    expect(again.matches, snapshot.matches);
  });

  test('coverage reads fontconfig ranges', () {
    final coverage = CodepointCoverage('20-7e a0-24f 2bc 1f600-1f64f');
    expect(coverage.contains(0x41), isTrue);
    expect(coverage.contains(0x7F), isFalse);
    expect(coverage.contains(0x2BC), isTrue);
    expect(coverage.contains(0x2BD), isFalse);
    expect(coverage.contains(0x1F64F), isTrue);
    expect(coverage.contains(0x10), isFalse);
  });

  test('emoji runs take their whole sequences', () {
    expect(EmojiPresentation.runsIn('plain text, ✓ ☀'), isNull);
    expect(EmojiPresentation.runsIn('a😀b'), [(1, 3)]);
    // A text-default character asked for as emoji, then a family joined
    // with zero-width joiners and a skin tone.
    expect(EmojiPresentation.runsIn('☀\uFE0F x'), [(0, 2)]);
    expect(EmojiPresentation.runsIn('👩\u200D👩\u200D👧 ok'), [(0, 8)]);
    expect(EmojiPresentation.runsIn('👍🏽!'), [(0, 4)]);
  });

  test('emoji presentation follows Unicode', () {
    expect(EmojiPresentation.of(0x1F600), isTrue);
    expect(EmojiPresentation.of(0x2705), isTrue);
    expect(EmojiPresentation.of(0x2713), isFalse);
    expect(EmojiPresentation.of(0x2600), isFalse);
    expect(EmojiPresentation.of(0x41), isFalse);
  });
}
