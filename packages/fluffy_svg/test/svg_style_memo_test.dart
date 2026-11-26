import 'dart:io';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/engine.dart';
import 'package:fluffy_svg_test_support/fluffy_svg_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

const String _svg = '<svg xmlns="http://www.w3.org/2000/svg"';

/// [source] parsed into an arena of [memo]'s atoms.
DocumentArena _parse(SvgStyleMemo memo, String source) {
  final arena = DocumentArena(memo.atoms);
  SvgXmlParser(arena).parse(source);
  return arena;
}

/// The style of each node of [arena] after the cascade [SvgImage.parse]
/// runs, over [memo]'s pool.
List<int> _cascade(
  SvgStyleMemo memo,
  DocumentArena arena,
  String scope, {
  List<String> sheets = const [],
}) {
  final engine = StyleEngine(arena, pool: memo.pool, sharedAtoms: true)
    ..styleOnDemand = false
    ..sharesStylesAcrossDocuments = true;
  if (scope.isNotEmpty) engine.addAuthorSheet('svg { color: #$scope }');
  for (final sheet in sheets) {
    engine.addAuthorSheet(sheet);
  }
  engine.resolveAll();
  return [for (var node = 0; node < arena.length; node++) arena.styleId[node]];
}

/// Whether [later], parsed after [earlier] was styled by the cascade and
/// remembered, is given from the memo the styles the cascade gives it.
void _expectSameStyles(
  String earlier,
  String later, {
  String scope = '',
  List<String> sheets = const [],
  bool filled = true,
}) {
  final memo = SvgStyleMemo(documentAtoms(), StylePool());
  final first = _parse(memo, earlier);
  _cascade(memo, first, scope, sheets: sheets);
  memo.learn(first, scope, sheets: sheets);
  final second = _parse(memo, later);
  final remembers = memo.fill(second, scope, sheets: sheets) != null;
  expect(remembers, filled, reason: later);
  if (!remembers) return;
  final remembered = [
    for (var node = 0; node < second.length; node++)
      switch (second.isElement(node) || second.tagAtom[node] == Atoms.text) {
        true => second.styleId[node],
        false => -1,
      },
  ];
  final cascaded = _cascade(memo, second, scope, sheets: sheets);
  for (var node = 0; node < second.length; node++) {
    if (remembered[node] < 0) continue;
    expect(
      remembered[node],
      cascaded[node],
      reason: '${memo.atoms.resolve(second.tagAtom[node])} in $later',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a document like one styled before', () {
    test('is styled without a cascade, though its shapes differ', () {
      const icon =
          '$_svg width="24" height="24" viewBox="0 0 24 24" fill="none" '
          'stroke="currentColor"><path d="M1 1h4"/><circle cx="4" cy="4" '
          'r="2" fill="red"/></svg>';
      const another =
          '$_svg width="24" height="24" viewBox="0 0 16 16" fill="none" '
          'stroke="currentColor"><circle cx="9" cy="2" r="7" fill="red"/>'
          '<path d="M3 3v9"/><path d="M0 0z"/></svg>';
      SvgImage.parse(icon);
      final before = svgDocumentCascades;
      expect(SvgImage.parse(icon), isNotNull);
      expect(SvgImage.parse(another), isNotNull);
      expect(svgDocumentCascades, before);
      // One that sets an attribute none set before is styled by one.
      SvgImage.parse(another.replaceFirst('fill="red"', 'fill="blue"'));
      expect(svgDocumentCascades, before + 1);
    });

    test('tells values apart by every character, and reads a reference '
        'in one as the character it stands for', () {
      const plain =
          '$_svg viewBox="0 0 4 4"><rect width="4" height="4" '
          'fill="#ff0000"/><rect fill="red" stroke="red"/></svg>';
      SvgImage.parse(plain);
      final before = svgDocumentCascades;
      // The same values, one written with a reference: no cascade.
      SvgImage.parse(plain.replaceFirst('fill="red"', 'fill="r&#x65;d"'));
      expect(svgDocumentCascades, before);
      // A value as long as one met before, a character apart: a cascade.
      SvgImage.parse(plain.replaceFirst('#ff0000', '#ff0001'));
      expect(svgDocumentCascades, before + 1);
      _expectSameStyles(plain, plain.replaceFirst('"red"', '"r&#x65;d"'));
      _expectSameStyles(
        plain,
        plain.replaceFirst('stroke="red"', 'stroke="rod"'),
        filled: false,
      );
    });

    test('draws the copies its <use> elements show without a cascade, in '
        'the colors they inherit there', () async {
      const source =
          '$_svg viewBox="0 0 20 10"><defs><g id="a"><rect width="10" '
          'height="10"/></g></defs><use href="#a" fill="#ff0000"/>'
          '<use href="#a" x="10" fill="#0000ff"/></svg>';
      Future<(int, int)> colors() async {
        final pixels = await renderSvg(source, width: 20, height: 10);
        return (pixels.at(5, 5), pixels.at(15, 5));
      }

      final first = await colors();
      expect(first, (0xFFFF0000, 0xFF0000FF));
      // The second draw meets copies styled under the first's engine.
      expect(await colors(), first);
      final before = svgDocumentCascades;
      expect(await colors(), first);
      expect(svgDocumentCascades, before);
    });

    test('is given the styles the cascade gives it', () {
      const root = '$_svg viewBox="0 0 10 10" fill="#123"';
      final cases = [
        '$root><g stroke="red" stroke-width="2"><path d="M0 0h1"/>'
            '<rect width="3" height="3" opacity=".5"/></g>text</svg>',
        '$root><g hidden=""><rect width="1" height="1"/></g></svg>',
        '$root><g style="--c: red; fill: var(--c)"><rect fill="var(--c)"/>'
            '</g></svg>',
        '$root><svg width="5" height="5"><rect width="1" height="1"/></svg>'
            '</svg>',
        '$root><a href="#x"><rect width="1" height="1"/></a><a><rect/></a>'
            '</svg>',
        '$root lang="ar" dir="rtl"><text font-size="9">a<tspan dx="1" '
            'font-weight="bold">b</tspan></text></svg>',
        '$root><style type="text/plain">x</style><switch><rect '
            'display="none"/></switch><foo fill="red"><rect/></foo></svg>',
        '$root><defs><linearGradient id="g"><stop offset="0" '
            'stop-color="red"/></linearGradient></defs><rect '
            'fill="url(#g)" style="mix-blend-mode: multiply"/></svg>',
        '$root><foreignObject><div xmlns="http://www.w3.org/1999/xhtml">'
            'a</div></foreignObject></svg>',
      ];
      for (final source in cases) {
        _expectSameStyles(source, source);
      }
      _expectSameStyles(cases[0], cases[0], scope: 'ff0000ff');
    });

    test('is not styled by the memo when its text sets its direction, or '
        'it holds an HTML root, which sets what rem reads after it', () {
      for (final source in [
        '$_svg><text dir="auto">a</text></svg>',
        '$_svg><html style="font-size: 30px"/><rect width="1rem"/></svg>',
      ]) {
        final memo = SvgStyleMemo(documentAtoms(), StylePool());
        final first = _parse(memo, source);
        _cascade(memo, first, '');
        memo.learn(first, '');
        expect(memo.fill(_parse(memo, source), ''), isNull);
      }
    });

    test('of the corpus is given the styles the cascade gives it', () {
      final files = [
        for (final set in ['lumide_icons', 'badges', 'illustrations'])
          for (final entry in Directory(
            'tool/corpus/$set',
          ).listSync(recursive: true))
            if (entry is File && entry.path.endsWith('.svg')) entry,
      ];
      expect(files, hasLength(greaterThan(100)));
      for (final file in files) {
        final source = file.readAsStringSync();
        if (source.contains('<style')) continue;
        _expectSameStyles(source, source);
      }
    });
  });

  group('a document with a sheet of its own', () {
    test('like one styled before under the same sheet is styled without a '
        'cascade', () {
      const badge =
          '$_svg width="20" height="20"><style>a:hover #l{fill:red}.k{fill:'
          'blue}</style><a href="#x"><rect id="l" width="9" height="9"/>'
          '<rect class="k" x="9" width="9" height="9"/></a></svg>';
      SvgImage.parse(badge);
      final before = svgDocumentCascades;
      expect(SvgImage.parse(badge), isNotNull);
      expect(
        SvgImage.parse(badge.replaceAll('width="9"', 'width="8"')),
        isNotNull,
      );
      expect(svgDocumentCascades, before);
      // Another sheet is another set of styles.
      SvgImage.parse(badge.replaceFirst('fill:red', 'fill:lime'));
      expect(svgDocumentCascades, before + 1);
    });

    test('is given the styles the cascade gives it, ids and classes '
        'told apart', () {
      const sheet =
          '#a { fill: red } .b rect { stroke: blue } g > .c { opacity: .5 } '
          'a:hover rect { fill: lime } rect:not(.b) { stroke-width: 3 }';
      const root = '$_svg viewBox="0 0 10 10"><style>$sheet</style>';
      const earlier =
          '$root<g class="b"><rect id="a"/><rect class="c"/></g>'
          '<a href="#x"><rect/></a></svg>';
      _expectSameStyles(earlier, earlier, sheets: [sheet]);
      // An id or a class no element had before stands nowhere known.
      for (final later in [
        earlier.replaceFirst('id="a"', 'id="z"'),
        earlier.replaceFirst('class="c"', 'class="b"'),
      ]) {
        _expectSameStyles(earlier, later, sheets: [sheet], filled: false);
      }
      _expectSameStyles(
        earlier,
        earlier.replaceFirst('<rect class="c"/>', '<rect class="c" x="4"/>'),
        sheets: [sheet],
      );
    });

    test('is styled by a cascade when its rules read what the path of an '
        'element does not tell: its siblings, its children, attributes, '
        'or at-rules', () {
      for (final sheet in [
        'rect + rect { fill: red }',
        'rect ~ rect { fill: red }',
        'rect:nth-child(2) { fill: red }',
        'rect:first-child { fill: red }',
        'rect:last-of-type { fill: red }',
        'g:empty { fill: red }',
        'g:has(rect) { fill: red }',
        '[x] { fill: red }',
        '@media (min-width: 10px) { rect { fill: red } }',
      ]) {
        final source =
            '$_svg viewBox="0 0 10 10"><style>$sheet</style><g><rect/>'
            '<rect x="1"/></g></svg>';
        _expectSameStyles(source, source, sheets: [sheet], filled: false);
      }
    });

    test('of the corpus is given the styles the cascade gives it', () {
      final sources = [
        for (final set in ['lumide_icons', 'badges', 'illustrations'])
          for (final entry in Directory(
            'tool/corpus/$set',
          ).listSync(recursive: true))
            if (entry is File && entry.path.endsWith('.svg'))
              entry.readAsStringSync(),
      ].where((source) => source.contains('<style'));
      expect(sources, isNotEmpty);
      for (final source in sources) {
        final sheet = RegExp(
          r'<style[^>]*>([^<]*)</style>',
        ).firstMatch(source)?.group(1);
        _expectSameStyles(source, source, sheets: [sheet ?? '']);
      }
    });
  });
}
