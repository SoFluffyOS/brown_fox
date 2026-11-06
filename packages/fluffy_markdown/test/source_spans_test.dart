import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:test/test.dart';

/// Builds [markdown] and returns the arena and the builder.
(DocumentArena, MarkdownBuilder) _build(String markdown) {
  final arena = DocumentArena(AtomTable(), capacity: 16);
  final builder = MarkdownBuilder(arena);
  builder.build(markdown);
  return (arena, builder);
}

List<int> _texts(DocumentArena arena) => [
  for (var node = 0; node < arena.length; node++)
    if (arena.tagAtom[node] == Atoms.text) node,
];

int _element(DocumentArena arena, int tag) {
  for (var node = 0; node < arena.length; node++) {
    if (arena.tagAtom[node] == tag) return node;
  }
  return DocumentArena.noNode;
}

void main() {
  test('text is spans of the Markdown, copied nowhere', () {
    const markdown = '# Title\n\nSome *emphasis* and `code`\nover lines.\n';
    final (arena, builder) = _build(markdown);
    final texts = _texts(arena);
    expect(texts, isNotEmpty);
    for (final node in texts) {
      expect(arena.bufferId[node], builder.buffer);
      expect(arena.textOverrides.containsKey(node), isFalse);
    }
    expect(
      [for (final node in texts) arena.textOf(node)],
      ['Title', 'Some ', 'emphasis', ' and ', 'code', '\nover lines.'],
    );
  });

  test('a fenced code block is one span; a link destination too', () {
    const markdown =
        '```dart\nvoid main() {}\nprint(1);\n```\n\n[a](http://x.y/z)\n';
    final (arena, builder) = _build(markdown);
    final code = _element(arena, Atoms.code);
    final text = arena.firstChildIdx[code];
    expect(arena.textOf(text), 'void main() {}\nprint(1);\n');
    expect(arena.textOverrides.containsKey(text), isFalse);
    expect(arena.attribute(code, Atoms.classAttr), 'language-dart');
    final link = _element(arena, Atoms.a);
    final href = arena.findAttribute(link, Atoms.hrefAttr);
    expect(arena.attrBuffer[href], builder.buffer);
    expect(arena.attributeAt(href), 'http://x.y/z');
  });

  test('text is its own only where the arena would read it otherwise', () {
    const markdown = 'AT&amp;T &ouml; \\* &#123456789; `&amp;`\n';
    final (arena, _) = _build(markdown);
    final texts = _texts(arena);
    expect(
      [for (final node in texts) arena.textOf(node)].join('|'),
      'AT&T ö |* &#123456789; |&amp;',
    );
    final code = _element(arena, Atoms.code);
    expect(arena.textOverrides.containsKey(arena.firstChildIdx[code]), isTrue);
  });

  test('elements record the source they come from', () {
    const markdown = 'para\n\n## Heading ##\n\n- one\n- two\n';
    final (arena, _) = _build(markdown);
    final heading = _element(arena, Atoms.h2);
    expect(arena.sourceStart[heading], 6);
    expect(arena.sourceEnd[heading], 19);
    final list = _element(arena, Atoms.ul);
    expect(
      markdown.substring(arena.sourceStart[list], arena.sourceEnd[list]),
      '- one\n- two',
    );
  });
}
