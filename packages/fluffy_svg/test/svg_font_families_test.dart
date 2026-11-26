import 'dart:io';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/engine.dart';
import 'package:fluffy_svg/src/text/svg_font_families.dart';
import 'package:fluffy_svg/src/text/svg_system_fonts.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// A system with [families] and generic families standing for [generics],
/// counting the questions it is asked.
final class _FakeSystem implements SvgSystemFonts {
  _FakeSystem(this.families, this.generics);

  final Set<String> families;
  final Map<String, String> generics;
  final List<String> asked = [];

  @override
  bool has(String family) {
    asked.add(family);
    return families.contains(family);
  }

  @override
  String? genericFamily(String generic) {
    asked.add(generic);
    return generics[generic];
  }
}

/// The black text style [fonts] gives the `<text>` of [source].
String _textStyleOf(String source, {SvgFonts fonts = SvgFonts.platform}) {
  final atoms = svgDocumentAtoms();
  final arena = DocumentArena.xml(atoms);
  SvgXmlParser(arena).parse(source);
  final engine = StyleEngine.svg(arena, pool: StylePool(), sharedAtoms: true)
    ..resolveAll();
  final text = atoms.intern('text');
  final node = [
    for (var node = 0; node < arena.length; node++)
      if (arena.tagAtom[node] == text) node,
  ].first;
  return fonts
      .stylerFor(atoms)
      .textStyle(engine.styleOf(node), color: 0xFF000000)
      .toString();
}

/// The first family and the fallbacks of [resolved], in order.
List<String?> _flat((String?, List<String>) resolved) => [
  resolved.$1,
  ...resolved.$2,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a font-family list', () {
    final system = _FakeSystem(
      {'DejaVu Sans', 'Noto Sans', 'Noto Serif'},
      {'sans-serif': 'Noto Sans', 'serif': 'Noto Serif', 'cursive': 'Comic'},
    );

    test('keeps the families the system has, first the first of them', () {
      final families = SvgFontFamilies(system);
      expect(
        _flat(families.resolve(['Verdana', 'DejaVu Sans', 'Noto Serif'])),
        ['DejaVu Sans', 'Noto Serif'],
      );
    });

    test('leaves its generic families to the characters no family before '
        'them has, which the text engine finds a font for', () {
      final families = SvgFontFamilies(system);
      expect(
        _flat(
          families.resolve(['Verdana', 'Geneva', 'DejaVu Sans', 'sans-serif']),
        ),
        ['DejaVu Sans'],
      );
      expect(
        _flat(families.resolve(['Verdana', 'sans-serif', 'DejaVu Sans'])),
        ['Noto Sans', 'DejaVu Sans'],
      );
    });

    test('gives a generic family as the family it stands for', () {
      final families = SvgFontFamilies(system);
      expect(_flat(families.resolve(['serif'])), ['Noto Serif']);
      // One the text engine lacks stays the generic name.
      expect(_flat(families.resolve(['cursive'])), ['cursive']);
    });

    test('names a family once', () {
      final families = SvgFontFamilies(system);
      expect(
        _flat(families.resolve(['Noto Sans', 'DejaVu Sans', 'noto sans'])),
        ['Noto Sans', 'DejaVu Sans'],
      );
    });

    test('none of whose families the system has is left to the text '
        "engine's own font", () {
      final families = SvgFontFamilies(system);
      expect(_flat(families.resolve(['Verdana', 'Geneva'])), [null]);
    });

    test('is given as it is where the system cannot be asked', () {
      final families = SvgFontFamilies(null);
      expect(_flat(families.resolve(['Verdana', 'sans-serif'])), [
        'Verdana',
        'sans-serif',
      ]);
    });

    test('asks the system about each name once, until its fonts change', () {
      final counting = _FakeSystem({'DejaVu Sans'}, {});
      final families = SvgFontFamilies(counting)
        ..resolve(['Verdana', 'DejaVu Sans'])
        ..resolve(['Verdana', 'DejaVu Sans', 'Verdana']);
      expect(counting.asked, ['Verdana', 'DejaVu Sans']);
      final generation = families.generation;
      families
        ..forget()
        ..resolve(['Verdana']);
      expect(counting.asked, ['Verdana', 'DejaVu Sans', 'Verdana']);
      expect(families.generation, generation + 1);
    });
  });

  group("the platform's fonts", () {
    test('tell a family the text engine has from one it lacks', () async {
      final system = openSvgSystemFonts();
      if (system == null) return;
      const file = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
      if (!File(file).existsSync()) return;
      final loader = FontLoader('SvgFamiliesProbe')
        ..addFont(
          Future.value(ByteData.sublistView(File(file).readAsBytesSync())),
        );
      await loader.load();
      expect(system.has('SvgFamiliesProbe'), isTrue);
      expect(system.has('fluffy-svg no such family'), isFalse);
    });

    test('set text in the first family of its list the text engine has, '
        'and leave out those it lacks', () async {
      const file = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
      if (openSvgSystemFonts() == null || !File(file).existsSync()) return;
      final loader = FontLoader('SvgFamiliesFirst')
        ..addFont(
          Future.value(ByteData.sublistView(File(file).readAsBytesSync())),
        );
      await loader.load();
      final style = _textStyleOf(
        '<svg xmlns="http://www.w3.org/2000/svg"><text font-family='
        '"fluffy-svg missing, SvgFamiliesFirst, fluffy-svg missing too">'
        'a</text></svg>',
      );
      expect(style, contains('fontFamily: SvgFamiliesFirst'));
      expect(style, isNot(contains('missing')));
    });
  });
}
