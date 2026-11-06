import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:test/test.dart';

void main() {
  const markdown =
      '# Title\n'
      '\n'
      'A *word* and `code` here.\n'
      '\n'
      '- tight item\n'
      '- [ ] task\n'
      '\n'
      '> quoted line\n'
      '\n'
      '```dart\n'
      'main() {}\n'
      '```\n'
      '\n'
      '| a | b |\n'
      '|---|---|\n'
      '| cell | other |\n'
      '\n'
      '---\n'
      '\n'
      '1. loose\n'
      '\n'
      '2. items\n';
  late DocumentArena arena;
  late MarkdownSourceMap map;

  setUp(() {
    arena = DocumentArena(AtomTable(), capacity: 64);
    final document = MarkdownDocument()..build(arena, markdown);
    map = document.sourceMap ?? (throw StateError('no map'));
  });

  int tagAt(String needle, {int shift = 1}) {
    final block = map.blockAt(markdown.indexOf(needle) + shift);
    if (block == DocumentArena.noNode) return -1;
    return arena.tagAtom[block];
  }

  test('a heading, a paragraph and the inline elements in them', () {
    expect(tagAt('Title'), Atoms.h1);
    expect(tagAt('# Title', shift: 0), Atoms.h1);
    expect(tagAt('word'), Atoms.p);
    expect(tagAt('code` here'), Atoms.p);
  });

  test('list items, tight and loose, and a task', () {
    expect(tagAt('tight'), Atoms.li);
    expect(tagAt('- tight', shift: 0), Atoms.li);
    expect(tagAt('task'), Atoms.li);
    expect(tagAt('loose'), Atoms.p);
    expect(tagAt('1. loose', shift: 0), Atoms.li);
  });

  test('a quote, a code block, a table cell and a rule', () {
    expect(tagAt('quoted'), Atoms.p);
    expect(tagAt('main()'), Atoms.pre);
    expect(tagAt('```dart', shift: 0), Atoms.pre);
    expect(tagAt('cell'), Atoms.td);
    expect(tagAt('a |'), Atoms.th);
    expect(tagAt('---\n\n1.', shift: 0), Atoms.hr);
    expect(tagAt('---\n\n1.', shift: 2), Atoms.hr);
    expect(tagAt('---\n\n1.', shift: 3), Atoms.hr);
  });

  test('nothing between blocks', () {
    expect(map.blockAt(markdown.indexOf('\n\nA') + 1), DocumentArena.noNode);
  });

  test('a block found is the one whose Markdown holds the offset', () {
    for (var offset = 0; offset <= markdown.length; offset++) {
      final block = map.blockAt(offset);
      if (block == DocumentArena.noNode) continue;
      final range = map.rangeOf(block);
      expect(range, isNotNull);
      final (start, end) = range ?? (0, 0);
      expect(offset, inInclusiveRange(start, end), reason: 'at $offset');
    }
  });
}
