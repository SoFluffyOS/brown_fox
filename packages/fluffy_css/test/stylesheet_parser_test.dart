import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:test/test.dart';

void main() {
  late StyleSheetParser parser;
  setUp(() => parser = StyleSheetParser(AtomTable()));

  group('rules', () {
    test('parses rules, comments and selector lists', () {
      final sheet = parser.parse('''
        /* header */
        a, b > c { color: red; margin: 1px 2px }
        .x { color: blue }
      ''');
      expect(sheet.rules.length, 3);
      expect(sheet.rules[0].block, same(sheet.rules[1].block));
      expect(sheet.rules.map((rule) => rule.order), [0, 1, 2]);
      final colorDecls = sheet.rules[2].block.declarations;
      expect(colorDecls.single.prop, Prop.color);
      expect(colorDecls.single.value?.number, 0xFF0000FF);
      expect(sheet.rules[0].block.declarations.length, 5);
    });

    test('skips invalid declarations and keeps valid ones', () {
      final sheet = parser.parse(
        'p { color: red; bogus: 1; width: ; display: banana; margin: 0 }',
      );
      final props = sheet.rules.single.block.declarations
          .map((d) => d.prop)
          .toList();
      expect(props.first, Prop.color);
      expect(props.length, 5);
    });

    test('recognizes !important and custom properties', () {
      final sheet = parser.parse(
        'p { color: red !important; --accent: #fff; width: var(--w) }',
      );
      final declarations = sheet.rules.single.block.declarations;
      expect(declarations[0].important, isTrue);
      expect(declarations[1].kind, DeclarationKind.custom);
      expect(declarations[1].name, '--accent');
      expect(declarations[2].kind, DeclarationKind.deferred);
    });

    test('an escaped quote or bracket in a selector opens nothing', () {
      final sheet = parser.parse(
        r".a\'b { color: red } .c\(d { color: blue } .e { color: green }",
      );
      expect(sheet.rules.length, 3);
      expect(
        parser.atoms.resolve(sheet.rules[0].selector.subject.classes.single),
        "a'b",
      );
      expect(
        parser.atoms.resolve(sheet.rules[2].selector.subject.classes.single),
        'e',
      );
    });

    test('recovers from broken input', () {
      final sheet = parser.parse('p { color: red } } } q { color: blue ');
      expect(sheet.rules.length, 2);
      expect(parser.parse('@@@ { }').rules, isEmpty);
      expect(() => parser.parse('p { content: "unterminated'), returnsNormally);
      expect(() => parser.parse('/* never closed'), returnsNormally);
    });

    test('semicolons inside strings and urls do not split', () {
      final sheet = parser.parse(
        'p { background: url("a;b.png") #123; color: red }',
      );
      final props = sheet.rules.single.block.declarations;
      expect(props.first.prop, Prop.backgroundColor);
      expect(props.last.prop, Prop.color);
    });
  });

  group('at-rules', () {
    test('@media wraps its rules with a condition', () {
      final sheet = parser.parse('''
        p { color: red }
        @media (min-width: 600px) { p { color: blue } .a { color: green } }
        q { color: pink }
      ''');
      expect(sheet.rules.length, 4);
      expect(sheet.rules[0].media, isEmpty);
      expect(sheet.rules[1].media.length, 1);
      expect(sheet.rules[3].media, isEmpty);
      expect(
        sheet.rules[1].media.single.matches(const MediaEnvironment(width: 700)),
        isTrue,
      );
      expect(
        sheet.rules[1].media.single.matches(const MediaEnvironment(width: 500)),
        isFalse,
      );
    });

    test('nested @media conditions all apply', () {
      final sheet = parser.parse(
        '@media screen { @media (max-width: 500px) { p { color: red } } }',
      );
      expect(sheet.rules.single.media.length, 2);
    });

    test('@import urls are collected and font-face/keyframes skipped', () {
      final sheet = parser.parse('''
        @import url("a.css");
        @import 'b.css';
        @charset "utf-8";
        @font-face { font-family: X; src: url(x.woff) }
        @keyframes spin { from { opacity: 0 } to { opacity: 1 } }
        p { color: red }
      ''');
      expect(sheet.imports, ['a.css', 'b.css']);
      expect(sheet.rules.length, 1);
    });

    test('@supports and @layer contents apply', () {
      final sheet = parser.parse(
        '@supports (display: flex) { p { color: red } } @layer base { q { color: blue } }',
      );
      expect(sheet.rules.length, 2);
    });
  });

  group('media conditions', () {
    bool test_(String query, MediaEnvironment environment) =>
        MediaCondition.parse(query).matches(environment);

    test('width, height and color scheme', () {
      const wide = MediaEnvironment(width: 1000, height: 500);
      expect(test_('(min-width: 800px)', wide), isTrue);
      expect(test_('(max-width: 800px)', wide), isFalse);
      expect(test_('(min-width: 800px) and (max-width: 1200px)', wide), isTrue);
      expect(test_('screen and (min-height: 400px)', wide), isTrue);
      expect(test_('print', wide), isFalse);
      expect(test_('not print', wide), isTrue);
      expect(test_('(width >= 900px)', wide), isTrue);
      expect(test_('(orientation: landscape)', wide), isTrue);
      expect(test_('(prefers-color-scheme: dark)', wide), isFalse);
      expect(
        test_(
          '(prefers-color-scheme: dark)',
          const MediaEnvironment(prefersDark: true),
        ),
        isTrue,
      );
      expect(test_('(max-width: 400px), (min-width: 900px)', wide), isTrue);
      expect(
        test_('(min-width: 60em)', const MediaEnvironment(width: 1000)),
        isTrue,
      );
      expect(test_('(unknown-feature: 1)', wide), isFalse);
      expect(test_('not (min-width: 2000px)', wide), isTrue);
      expect(
        test_(
          '(not (prefers-color-scheme: dark)) and (prefers-contrast: more)',
          wide,
        ),
        isFalse,
      );
      expect(
        test_(
          '(prefers-color-scheme: dark) and (not (prefers-contrast: more))',
          const MediaEnvironment(prefersDark: true),
        ),
        isTrue,
      );
      expect(test_('(max-width: 100px) or (min-width: 900px)', wide), isTrue);
      expect(test_('(min-resolution: 2dppx)', wide), isFalse);
      expect(
        test_('screen and (max-width:calc(1120px - 1px))', wide),
        isTrue,
      );
      expect(
        test_(
          'screen and (max-width:calc(1120px - 1px))',
          const MediaEnvironment(width: 1200),
        ),
        isFalse,
      );
    });
  });

  group('font faces', () {
    test('@font-face rules keep family, sources, weight and style', () {
      final sheet = parser.parse('''
        @font-face {
          font-family: "My Font";
          src: url(fonts/a.woff2) format("woff2"), url('fonts/a.ttf') format('truetype');
          font-weight: 700;
          font-style: italic;
        }
        @font-face { font-family: Plain; src: url(p.otf) }
        @font-face { font-family: Broken }
        p { color: red }
      ''');
      expect(sheet.fontFaces.length, 2);
      final first = sheet.fontFaces.first;
      expect(first.family, 'My Font');
      expect(first.weight, 700);
      expect(first.italic, isTrue);
      expect(first.sources.map((source) => source.url), [
        'fonts/a.woff2',
        'fonts/a.ttf',
      ]);
      expect(first.sources.map((source) => source.format), [
        'woff2',
        'truetype',
      ]);
      expect(sheet.fontFaces.last.family, 'Plain');
      expect(sheet.rules.length, 1);
    });
  });

  group('size-adjust', () {
    test('the descriptor is read as a factor, 1 when missing or invalid', () {
      final sheet = parser.parse('''
        @font-face { font-family: A; src: url(a.woff2); size-adjust: 95% }
        @font-face { font-family: B; src: url(b.woff2) }
        @font-face { font-family: C; src: url(c.woff2); size-adjust: 2 }
      ''');
      expect(sheet.fontFaces.map((face) => face.sizeAdjust), [0.95, 1, 1]);
    });
  });

  group('font-display', () {
    test('the descriptor is read, auto when missing or unknown', () {
      final sheet = parser.parse('''
        @font-face { font-family: A; src: url(a.woff2); font-display: swap }
        @font-face { font-family: B; src: url(b.woff2); font-display: OPTIONAL }
        @font-face { font-family: C; src: url(c.woff2); font-display: fallback !important }
        @font-face { font-family: D; src: url(d.woff2); font-display: block }
        @font-face { font-family: E; src: url(e.woff2); font-display: soon }
        @font-face { font-family: F; src: url(f.woff2) }
      ''');
      expect(sheet.fontFaces.map((face) => face.display), [
        FontDisplay.swap,
        FontDisplay.optional,
        FontDisplay.fallback,
        FontDisplay.block,
        FontDisplay.auto,
        FontDisplay.auto,
      ]);
    });

    test('periods follow Chrome: auto 2 s, block 3 s, swap none, 100 ms', () {
      expect(FontDisplay.auto.periodAt(1999), FontPeriod.block);
      expect(FontDisplay.auto.periodAt(2000), FontPeriod.swap);
      expect(FontDisplay.block.periodAt(2999), FontPeriod.block);
      expect(FontDisplay.block.periodAt(3000), FontPeriod.swap);
      expect(FontDisplay.swap.periodAt(0), FontPeriod.swap);
      expect(FontDisplay.fallback.periodAt(99), FontPeriod.block);
      expect(FontDisplay.fallback.periodAt(100), FontPeriod.swap);
      expect(FontDisplay.fallback.periodAt(2999), FontPeriod.swap);
      expect(FontDisplay.fallback.periodAt(3000), FontPeriod.failure);
      expect(FontDisplay.optional.periodAt(99), FontPeriod.block);
      expect(FontDisplay.optional.periodAt(100), FontPeriod.failure);
      expect(FontDisplay.optional.nextChangeMs(0), 100);
      expect(FontDisplay.optional.nextChangeMs(100), isNull);
      expect(FontDisplay.fallback.nextChangeMs(100), 3000);
      expect(FontDisplay.swap.nextChangeMs(0), isNull);
      expect(FontDisplay.auto.nextChangeMs(10), 2000);
      expect(FontDisplay.block.nextChangeMs(10), 3000);
    });
  });

  group('font subsets', () {
    test('unicode-range tells the Latin subset from the others', () {
      final sheet = parser.parse('''
        @font-face { font-family: F; src: url(a.woff2); unicode-range: U+400-45F, U+490-491 }
        @font-face { font-family: F; src: url(b.woff2); unicode-range: U+0-7D, U+131 }
        @font-face { font-family: F; src: url(c.woff2); unicode-range: U+?? }
        @font-face { font-family: F; src: url(d.woff2); unicode-range: U+100-24F }
        @font-face { font-family: F; src: url(e.woff2) }
      ''');
      expect(sheet.fontFaces.map((face) => face.coversBasicLatin), [
        false,
        true,
        true,
        false,
        true,
      ]);
    });
  });

  group('keyframes', () {
    test('@keyframes collects stops by offset and keeps the declarations', () {
      final sheet = parser.parse('''
        @keyframes fade {
          from { opacity: 0 }
          50%, 75% { opacity: 0.5; margin-left: 4px }
          to { opacity: 1 }
        }
        @-webkit-keyframes old { 0% { opacity: 0 } 100% { opacity: 1 } }
        p { color: red }
      ''');
      final fade = sheet.keyframes['fade']!;
      expect(fade.map((frame) => frame.offset), [0, 0.5, 0.75, 1]);
      expect(fade[1].declarations.length, 2);
      expect(sheet.keyframes['old']!.length, 2);
      expect(sheet.rules.length, 1);
    });
  });
}
