import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:test/test.dart';

void main() {
  const markdown =
      '# Title\n\nA *word* here and `code` too.\n\n'
      '- one\n- two\n\n| a | b |\n|---|---|\n| cell | d |\n\n```\nx\n```\n';
  late DocumentArena arena;
  late MarkdownSourceMap map;

  setUp(() {
    arena = DocumentArena(AtomTable(), capacity: 64);
    final document = MarkdownDocument()..build(arena, markdown);
    map = document.sourceMap ?? (throw StateError('no map'));
  });

  /// The text node holding [text], and the offset of [text] in it.
  (int, int) at(String text) {
    for (var node = 0; node < arena.length; node++) {
      if (arena.isElement(node)) continue;
      final at = arena.textOf(node).indexOf(text);
      if (at >= 0) return (node, at);
    }
    throw StateError('no $text');
  }

  String between(String from, String to) {
    final (startNode, startOffset) = at(from);
    final (endNode, endAt) = at(to);
    return map.markdownBetween(
      startNode,
      startOffset,
      endNode,
      endAt + to.length,
    );
  }

  int element(int tag) {
    for (var node = 0; node < arena.length; node++) {
      if (arena.tagAtom[node] == tag) return node;
    }
    throw StateError('no $tag');
  }

  test('text in one node is the Markdown there', () {
    expect(between('itl', 'itl'), 'itl');
    expect(between('here', 'and'), 'here and');
  });

  test('an end inside emphasis or code takes the whole of it', () {
    expect(between('ord', 'here'), '*word* here');
    expect(between('here', 'od'), 'here and `code`');
  });

  test('blocks are cut where the selection is', () {
    expect(between('tle', 'A '), 'tle\n\nA ');
    expect(between('ne', 'tw'), 'ne\n- tw');
  });

  test('a table or a code block cut takes it whole', () {
    expect(between('two', 'cel'), 'two\n\n| a | b |\n|---|---|\n| cell | d |');
    expect(
      between('two', 'x'),
      'two\n\n| a | b |\n|---|---|\n| cell | d |\n\n```\nx\n```',
    );
  });

  test('an element end is the element whole', () {
    final pre = element(Atoms.pre);
    final (two, offset) = at('two');
    expect(map.markdownBetween(two, offset, pre, 0), endsWith('```\nx\n```'));
    expect(map.markdownBetween(pre, 0, pre, 0), '```\nx\n```');
  });
}
