import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

const _html =
    '<div class="card wide" id="main"><p class="note" title="t">x</p>'
    '<ul><li class="item">a</li><li class="item on">b</li></ul>'
    '<span class="brand">s</span></div>';

const _sheet = '''
@layer base, theme;
@layer theme { .note { color: #0000ff } }
@layer base { .note { color: #ff0000; margin-left: 3px } }
.card .note[title] { padding-left: 5px }
.item + .item.on { margin-top: 7px }
.card:has(.on) .brand { font-family: "Fancy Sans", serif }
#main > ul { transform: rotate(10deg) }
.brand::before { content: "->" }
@media (min-width: 100px) { .wide .item { padding-top: 9px } }
@layer { .item { margin-bottom: 2px } }
@keyframes fade { from { opacity: 0 } to { opacity: 1 } }
''';

/// Styles [_html] with [sheets] in a document of its own, every sheet either
/// through the shared cache or parsed afresh.
List<String> _styles(
  List<String> sheets, {
  required bool cached,
  String noise = '',
}) {
  final arena = DocumentArena(AtomTable());
  // Names the page interns first move the ids the sheet's names get.
  for (final name in noise.split(' ')) {
    arena.atoms.intern(name);
  }
  HtmlParser(arena).parse(const StringSourceText(_html));
  final engine = StyleEngine(arena);
  for (final css in sheets) {
    // The reference parses every sheet with the cache out of the way.
    if (!cached) SheetCache.shared.clear();
    engine.addAuthorSheet(css);
  }
  if (!cached) SheetCache.shared.clear();
  return _lanes(engine, arena);
}

/// [_styles] by [StyleEngine.svg], whose sheets go through [SheetCache.svg].
List<String> _svgStyles(
  List<String> sheets, {
  required bool cached,
  String noise = '',
}) {
  final arena = DocumentArena(AtomTable());
  for (final name in noise.split(' ')) {
    arena.atoms.intern(name);
  }
  HtmlParser(arena).parse(const StringSourceText(_html));
  final engine = StyleEngine.svg(arena);
  for (final css in sheets) {
    if (!cached) SheetCache.svg.clear();
    engine.addAuthorSheet(css);
  }
  if (!cached) SheetCache.svg.clear();
  return _lanes(engine, arena);
}

List<String> _lanes(StyleEngine engine, DocumentArena arena) {
  engine.resolveAll();
  return [
    for (var node = 0; node < arena.length; node++)
      if (arena.isElement(node))
        [
          arena.atoms.resolve(arena.tagAtom[node]),
          for (var prop = 0; prop < Prop.count; prop++)
            switch (engine.styleOf(node).kindOf(prop) == ValueKind.atom) {
              true => arena.atoms.resolve(engine.styleOf(node).rawAtom(prop)),
              false =>
                '${engine.styleOf(node).numberOf(prop)}/'
                    '${engine.styleOf(node).pxOf(prop)}',
            },
        ].join(','),
  ];
}

void main() {
  setUp(SheetCache.shared.clear);
  tearDown(SheetCache.shared.clear);

  group('a sheet parsed once serves every document', () {
    test('a second document takes the parsed sheet with its own atoms', () {
      final reference = _styles([_sheet], cached: false);
      final hits = SheetCache.shared.hits;
      final first = _styles([_sheet], cached: true);
      final second = _styles(
        [_sheet],
        cached: true,
        noise: 'zebra brand-new note-x fancy item2 on2',
      );
      expect(SheetCache.shared.hits, hits + 1);
      expect(first, reference);
      expect(second, reference);
    });

    test('layers keep their order behind sheets that named others', () {
      const before = '@layer theme, base; @layer base { p { color: #00ff00 } }';
      final reference = _styles([before, _sheet], cached: false);
      _styles([_sheet], cached: true);
      expect(_styles([before, _sheet], cached: true), reference);
    });

    test('a sheet added again later in the order keeps its precedence', () {
      const other = '.note { color: #123456; padding-left: 1px }';
      final reference = _styles([other, _sheet, other], cached: false);
      _styles([_sheet, other], cached: true);
      expect(_styles([other, _sheet, other], cached: true), reference);
    });

    test('the cache keeps sheets within its budget', () {
      final cache = SheetCache(maxChars: 200);
      final parser = StyleSheetParser(AtomTable());
      for (var index = 0; index < 10; index++) {
        cache.parse(parser, '.c$index { color: red; margin: ${index}px }');
      }
      expect(cache.chars, lessThanOrEqualTo(200));
      cache.parse(parser, '.c9 { color: red; margin: 9px }');
      expect(cache.hits, 1);
      cache.parse(parser, '.c0 { color: red; margin: 0px }');
      expect(cache.hits, 1);
    });
  });

  group('a picture\'s sheet', () {
    setUp(SheetCache.svg.clear);
    tearDown(SheetCache.svg.clear);

    test('is parsed again for another table and kept for one alike', () {
      final reference = _svgStyles([_sheet], cached: false);
      final first = _svgStyles([_sheet], cached: true);
      final hits = SheetCache.svg.hits;
      final second = _svgStyles(
        [_sheet],
        cached: true,
        noise: 'zebra brand-new note-x fancy item2 on2',
      );
      expect(SheetCache.svg.hits, hits + 1);
      expect(first, reference);
      expect(second, reference);
      const before = '@layer theme, base; @layer base { p { color: #00ff00 } }';
      expect(
        _svgStyles([before, _sheet], cached: true),
        _svgStyles([before, _sheet], cached: false),
      );
    });
  });

  group('a sheet parsed off the isolate', () {
    test('styles a document as one parsed here does', () async {
      final reference = _styles([_sheet], cached: false);
      expect(await SheetParseWorker.parseInto(SheetCache.shared, _sheet), true);
      expect(SheetCache.shared.holds(_sheet), true);
      final hits = SheetCache.shared.hits;
      final adopted = _styles(
        [_sheet],
        cached: true,
        noise: 'zebra brand-new note-x fancy item2 on2',
      );
      expect(SheetCache.shared.hits, hits + 1);
      expect(adopted, reference);
    });

    test('its blocks keep ids no block made here takes', () async {
      final parser = StyleSheetParser(AtomTable());
      const sheet = '.a { color: red } .b { margin: 1px } .c { padding: 2px }';
      await SheetParseWorker.parseInto(SheetCache.shared, sheet);
      final adopted = SheetCache.shared.parse(parser, sheet);
      final local = parser.parse('.d { color: blue } .e { margin: 3px }');
      final ids = {
        for (final rule in [...adopted.rules, ...local.rules]) rule.block.id,
      };
      expect(ids.length, adopted.rules.length + local.rules.length);
    });
  });
}
