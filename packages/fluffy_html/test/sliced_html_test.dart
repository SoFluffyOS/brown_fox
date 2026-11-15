import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:test/test.dart';

const _page =
    '<!doctype html><html><head><title>t</title>'
    '<script src="head.js"></script></head><body>'
    '<div id="a">a</div>'
    '<script>var inline = 1;</script>'
    '<div id="b">b</div>'
    '<script src="later.js" defer></script>'
    '<script src="any.js" async></script>'
    '<script type="module">var m = 1;</script>'
    '<script type="application/json">{"a": "<b>"}</script>'
    '<table><tr><td>c<script>var cell = 1;</script></td><td>d</td></tr></table>'
    '<div id="e">e</div>'
    '</body></html>';

int _byId(DocumentArena arena, String id) {
  for (var node = 0; node < arena.length; node++) {
    if (!arena.isElement(node)) continue;
    if (arena.attribute(node, Atoms.idAttr) == id) return node;
  }
  return DocumentArena.noNode;
}

String _scriptText(DocumentArena arena, int script) =>
    arena.textContent(script);

void main() {
  test('stops right after each script the parser waits for, with nothing '
      'after it in the arena', () {
    final arena = DocumentArena(AtomTable.fromShared());
    final sliced = SlicedHtml(arena, const StringSourceText(_page));

    final head = sliced.advance();
    expect(head.blockingScript, isNot(DocumentArena.noNode));
    expect(arena.attribute(head.blockingScript, Atoms.srcAttr), 'head.js');
    expect(head.blockingScript, arena.length - 1);
    expect(_byId(arena, 'a'), DocumentArena.noNode);
    expect(sliced.isComplete, isFalse);

    final inline = sliced.advance();
    expect(_scriptText(arena, inline.blockingScript), 'var inline = 1;');
    expect(inline.first, head.blockingScript + 1);
    expect(_byId(arena, 'a'), isNot(DocumentArena.noNode));
    expect(_byId(arena, 'b'), DocumentArena.noNode);
    // The open elements hold what was parsed so far, and the body, there
    // before this step, is dirty for its new children.
    final body = arena.parentIdx[_byId(arena, 'a')];
    expect(arena.tagAtom[body], Atoms.body);
    expect(arena.subtreeSize[body], arena.length - body);
    expect(arena.subtreeSize[0], arena.length);
    expect(arena.dirtyFlags[body] & DirtyFlags.layout, isNot(0));

    // Deferred, async, module and data scripts do not stop the parser; the
    // inline script in the table cell does.
    final cell = sliced.advance();
    expect(_scriptText(arena, cell.blockingScript), 'var cell = 1;');
    expect(_byId(arena, 'b'), isNot(DocumentArena.noNode));
    expect(_byId(arena, 'e'), DocumentArena.noNode);

    final rest = sliced.advance();
    expect(rest.blockingScript, DocumentArena.noNode);
    expect(sliced.isComplete, isTrue);
    expect(_byId(arena, 'e'), isNot(DocumentArena.noNode));
    expect(sliced.result.scriptNodes, hasLength(7));
  });

  test('the finished arena is the one a whole parse makes', () {
    final sliced = DocumentArena(AtomTable.fromShared());
    final parse = SlicedHtml(sliced, const StringSourceText(_page));
    var stops = 0;
    while (!parse.isComplete) {
      if (parse.advance().blockingScript != DocumentArena.noNode) stops++;
    }
    expect(stops, 3);
    final whole = DocumentArena(AtomTable.fromShared());
    final result = HtmlParser(whole).parse(const StringSourceText(_page));
    expect(sliced.length, whole.length);
    expect(sliced.textContent(0), whole.textContent(0));
    expect(sliced.isLinear, isTrue);
    expect(parse.result.scriptNodes, result.scriptNodes);
    expect(parse.result.quirksMode, isFalse);
  });

  test('a budget cuts a long page into steps that end complete', () {
    final body = [
      for (var index = 0; index < 4000; index++)
        '<p class="f">paragraph $index with some words in it</p>',
    ].join();
    final text = '<!doctype html><body>$body<p id="end">end</p></body>';
    final arena = DocumentArena(AtomTable.fromShared());
    final parse = SlicedHtml(arena, StringSourceText(text));
    var steps = 0;
    while (!parse.isComplete) {
      final step = parse.advance(budget: Duration.zero);
      expect(step.blockingScript, DocumentArena.noNode);
      steps++;
    }
    expect(steps, greaterThan(4));
    expect(_byId(arena, 'end'), isNot(DocumentArena.noNode));
    final whole = DocumentArena(AtomTable.fromShared());
    HtmlParser(whole).parse(StringSourceText(text));
    expect(arena.length, whole.length);
    expect(arena.textContent(0), whole.textContent(0));
  });

  test('a script longer than a step still ends where its end tag is', () {
    final code = 'var x = "${'y' * 70000}";';
    final text = '<body><script>$code</script><p id="after">p</p></body>';
    final arena = DocumentArena(AtomTable.fromShared());
    final parse = SlicedHtml(arena, StringSourceText(text));
    final step = parse.advance();
    expect(_scriptText(arena, step.blockingScript), code);
    expect(_byId(arena, 'after'), DocumentArena.noNode);
    parse.advance();
    expect(parse.isComplete, isTrue);
    expect(_byId(arena, 'after'), isNot(DocumentArena.noNode));
  });
}
