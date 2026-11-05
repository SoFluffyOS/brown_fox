import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_html/testing/testing.dart';
import 'package:test/test.dart';

/// Builds the body from [steps] over [text], as a Markdown parser does.
String _build(String text, void Function(HtmlParser parser) steps) {
  final arena = DocumentArena(AtomTable(), capacity: 16);
  final parser = HtmlParser(arena)..beginHosted(StringSourceText(text));
  steps(parser);
  final result = parser.finishHosted();
  for (final node in arena.descendants(result.root)) {
    if (arena.tagAtom[node] == Atoms.body) return dump(arena, node);
  }
  return 'no body';
}

void main() {
  test('host elements and text make the tree in order', () {
    final tree = _build('hi there', (parser) {
      parser.openElement(Atoms.p, start: 0, end: 0);
      parser
        ..addText(0, 2)
        ..openElement(Atoms.em, start: 2, end: 3);
      parser
        ..addText(3, 5)
        ..closeElement(Atoms.em, end: 8)
        ..closeElement(Atoms.p, end: 8);
    });
    expect(tree, 'body(p("hi"em("there")))');
  });

  test('a host element goes inside an element markup left open', () {
    const text = '<details><summary>s</summary>x</details>';
    final tree = _build(text, (parser) {
      parser.parseMarkup(0, 29);
      parser.openElement(Atoms.p, start: 29, end: 29);
      parser
        ..addText(29, 1)
        ..closeElement(Atoms.p, end: 30)
        ..parseMarkup(30, text.length);
    });
    expect(tree, 'body(details(summary("s")p("x")))');
  });

  test('closing a host element closes what markup left open in it', () {
    const text = 'a <span>b';
    final tree = _build(text, (parser) {
      parser.openElement(Atoms.p, start: 0, end: 0);
      parser
        ..addText(0, 2)
        ..parseMarkup(2, 8)
        ..addText(8, 1)
        ..closeElement(Atoms.p, end: 9);
      parser.openElement(Atoms.p, start: 9, end: 9);
      parser.closeElement(Atoms.p, end: 9);
    });
    expect(tree, 'body(p("a "span("b"))p())');
  });

  test('a host block closes a paragraph markup left open', () {
    const text = '<p>a';
    final tree = _build(text, (parser) {
      parser.parseMarkup(0, 4);
      parser.openElement(Atoms.ul, start: 4, end: 4);
      parser.closeElement(Atoms.ul, end: 4);
    });
    expect(tree, 'body(p("a")ul())');
  });

  test('closing a paragraph markup closed leaves an empty one', () {
    const text = 'a<div>b';
    final tree = _build(text, (parser) {
      parser.openElement(Atoms.p, start: 0, end: 0);
      parser
        ..addText(0, 1)
        ..parseMarkup(1, text.length)
        ..closeElement(Atoms.p, end: text.length);
    });
    expect(tree, 'body(p("a")div("b"p()))');
  });

  test('refused tags are read as text', () {
    const text = '<script>alert(1)</script><b>x</b><scripts>';
    final tree = _build(text, (parser) {
      final atoms = parser.arena.atoms;
      parser
        ..refusedTags = {Atoms.script, atoms.intern('plaintext')}
        ..parseMarkup(0, text.length);
    });
    expect(tree, 'body("<script>alert(1)</script>"b("x")scripts())');
  });

  test('an empty build still has a body', () {
    expect(_build('', (parser) {}), 'body()');
  });
}
