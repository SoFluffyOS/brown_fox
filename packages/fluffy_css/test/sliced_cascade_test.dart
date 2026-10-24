import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

const _css = '''
:root { --gap: 3px; }
body { color: rgb(1, 2, 3); }
.card { padding: var(--gap); border: 1px solid red; }
.card > h2 { font-size: 20px; }
.list li:nth-child(odd) { color: blue; }
.list li + li { margin-top: 2px; }
.list li ~ li.late { font-weight: 700; }
section .deep span { text-decoration: underline; }
.card:has(.flag) { background: green; }
.card::before { content: "*"; }
#last { width: 7px; }
''';

String _page() {
  final body = StringBuffer();
  for (var index = 0; index < 120; index++) {
    final late = switch (index % 5) {
      0 => ' late',
      _ => '',
    };
    final flag = switch (index % 7) {
      0 => '<i class="flag"></i>',
      _ => '',
    };
    body.write(
      '<section class="card"><h2>t$index</h2>$flag'
      '<ul class="list"><li>a</li><li class="x$late">b</li><li>c</li></ul>'
      '<div class="deep"><p><span>s</span> text</p></div></section>',
    );
  }
  return '<html><head><style>$_css</style></head><body>$body'
      '<p id="last">end</p></body></html>';
}

(DocumentArena, StyleEngine) _parsed() {
  final arena = DocumentArena(AtomTable());
  final result = HtmlParser(arena).parse(StringSourceText(_page()));
  final engine = StyleEngine(arena);
  for (final node in result.styleNodes) {
    engine.addAuthorSheet(arena.textContent(node));
  }
  return (arena, engine);
}

void main() {
  test('a cascade in slices styles every element as one pass does', () {
    final (wholeArena, whole) = _parsed();
    whole.resolveAll();
    final (arena, sliced) = _parsed();
    var slices = 1;
    while (!sliced.resolveSlice(Duration.zero)) {
      slices++;
      expect(slices, lessThan(10000));
    }
    expect(slices, greaterThan(10));
    expect(arena.pipelineDirtyMask & DirtyFlags.style, 0);
    expect(arena.length, wholeArena.length);
    for (var node = 0; node < arena.length; node++) {
      if (!arena.isElement(node)) continue;
      expect(
        sliced.styleOf(node),
        whole.styleOf(node),
        reason: 'element $node ${arena.atoms.resolve(arena.tagAtom[node])}',
      );
    }
  });

  test('a sliced pass left unfinished is finished by resolveDirty', () {
    final (wholeArena, whole) = _parsed();
    whole.resolveAll();
    final (arena, sliced) = _parsed();
    expect(sliced.resolveSlice(Duration.zero), isFalse);
    sliced.resolveDirty();
    final last = arena.elementById(arena.atoms.intern('last'));
    expect(sliced.styleOf(last).pxOf(Prop.width), 7);
    for (var node = 0; node < arena.length; node++) {
      if (!arena.isElement(node)) continue;
      expect(sliced.styleOf(node), whole.styleOf(node));
    }
  });

  test('a long slice styles the whole page at once', () {
    final (_, engine) = _parsed();
    expect(engine.resolveSlice(const Duration(seconds: 5)), isTrue);
  });
}
