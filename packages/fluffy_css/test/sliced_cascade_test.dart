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

  /// Styles [arena] with [engine] a slice at a time and checks every
  /// element against [whole], styled in one pass after the same change.
  void expectSame(
    DocumentArena arena,
    StyleEngine engine,
    StyleEngine whole, {
    bool everything = false,
  }) {
    var slices = 1;
    while (!engine.restyleSlice(Duration.zero, everything: everything)) {
      everything = false;
      slices++;
      expect(slices, lessThan(10000));
    }
    expect(slices, greaterThan(3));
    for (var node = 0; node < arena.length; node++) {
      if (!arena.isElement(node)) continue;
      expect(
        engine.styleOf(node),
        whole.styleOf(node),
        reason: 'element $node ${arena.atoms.resolve(arena.tagAtom[node])}',
      );
    }
  }

  test('a restyle after a change that reaches down, in slices, gives what '
      'one pass gives', () {
    final (wholeArena, whole) = _parsed();
    whole.resolveAll();
    final (arena, sliced) = _parsed();
    sliced.resolveAll();
    // An inherited colour and a custom property on body reach every element
    // below it.
    for (final target in [wholeArena, arena]) {
      target.setAttribute(
        _body(target),
        target.atoms.intern('style'),
        'color: rgb(9, 8, 7); --gap: 11px',
      );
    }
    whole.resolveDirty();
    expectSame(arena, sliced, whole);
  });

  test('a restyle of every element, in slices, gives what one pass gives', () {
    final (wholeArena, whole) = _parsed();
    whole.resolveAll();
    final (arena, sliced) = _parsed();
    sliced.resolveAll();
    for (final engine in [whole, sliced]) {
      engine.addAuthorSheet('li { letter-spacing: 2px } span { color: red }');
    }
    whole.resolveAll();
    expectSame(arena, sliced, whole, everything: true);
    expect(wholeArena.length, arena.length);
  });

  test('a rule index too large for a slice is built over several, and a '
      'sheet added meanwhile starts it again', () {
    final big = [
      for (var rule = 0; rule < 3000; rule++)
        '.list .x$rule, section .k$rule > span { margin-left: ${rule % 7}px }',
    ].join('\n');
    final (_, whole) = _parsed();
    whole.resolveAll();
    final (arena, sliced) = _parsed();
    sliced.resolveAll();
    for (final engine in [whole, sliced]) {
      engine
        ..addAuthorSheet(big)
        ..flagAll();
    }
    // A few slices into the build, a sheet that changes styles comes.
    var slices = 0;
    while (slices < 2 && !sliced.restyleSlice(Duration.zero)) {
      slices++;
    }
    expect(slices, 2);
    for (final engine in [whole, sliced]) {
      engine
        ..addAuthorSheet('li { letter-spacing: 3px }')
        ..flagAll();
    }
    whole.resolveDirty();
    expectSame(arena, sliced, whole);
    final li = _first(arena, arena.atoms.intern('li'));
    expect(sliced.styleOf(li).pxOf(Prop.letterSpacing), 3);
  });
}

int _first(DocumentArena arena, int tag) {
  for (var node = 0; node < arena.length; node++) {
    if (arena.isElement(node) && arena.tagAtom[node] == tag) return node;
  }
  return DocumentArena.noNode;
}

int _body(DocumentArena arena) {
  for (var node = 0; node < arena.length; node++) {
    if (arena.isElement(node) && arena.tagAtom[node] == Atoms.body) {
      return node;
    }
  }
  return DocumentArena.noNode;
}
