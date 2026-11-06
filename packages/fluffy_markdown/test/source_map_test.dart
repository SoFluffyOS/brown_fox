import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:test/test.dart';

void main() {
  const markdown = '# Title\n\nA *word* here.\n\n```\ncode\n```\n';
  late DocumentArena arena;
  late MarkdownSourceMap map;

  setUp(() {
    arena = DocumentArena(AtomTable(), capacity: 32);
    final document = MarkdownDocument()..build(arena, markdown);
    map = document.sourceMap ?? (throw StateError('no map'));
  });

  int find(int tag) {
    for (var node = 0; node < arena.length; node++) {
      if (arena.tagAtom[node] == tag) return node;
    }
    return DocumentArena.noNode;
  }

  test('a node maps to the Markdown it comes from', () {
    expect(map.markdownOf(find(Atoms.h1)), '# Title');
    expect(map.markdownOf(find(Atoms.em)), '*word*');
    expect(map.markdownOf(find(Atoms.pre)), '```\ncode\n```');
  });

  test('a rule maps to the whole line it is written on', () {
    const rule = 'Above\n\n- - -\n';
    final ruleArena = DocumentArena(AtomTable(), capacity: 16);
    final ruleMap =
        (MarkdownDocument()..build(ruleArena, rule)).sourceMap ??
        (throw StateError('no map'));
    var hr = DocumentArena.noNode;
    for (var node = 0; node < ruleArena.length; node++) {
      if (ruleArena.tagAtom[node] == Atoms.hr) hr = node;
    }
    expect(ruleMap.markdownOf(hr), '- - -');
  });

  test('an offset maps to the deepest node there', () {
    final word = markdown.indexOf('word');
    final node = map.nodeAt(word + 1);
    expect(arena.tagAtom[node], Atoms.text);
    expect(arena.tagAtom[arena.parentIdx[node]], Atoms.em);
    expect(arena.tagAtom[map.nodeAt(markdown.indexOf('Title'))], Atoms.text);
    expect(arena.tagAtom[map.nodeAt(markdown.indexOf('code'))], Atoms.text);
  });

  test('a character of a text span maps to its offset', () {
    final em = find(Atoms.em);
    final text = arena.firstChildIdx[em];
    expect(map.sourceOffset(text, 2), markdown.indexOf('word') + 2);
  });
}
