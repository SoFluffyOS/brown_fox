import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
  test('isBlankText reads the source in place and decodes references', () {
    final arena = DocumentArena(AtomTable());
    const markup = ' \n\t |x y|&#32;&#x20;|&nbsp;|';
    final buffer = arena.registerSource(const StringSourceText(markup));
    int span(int start, int end) => arena.openNode(
      tag: Atoms.text,
      buffer: buffer,
      start: start,
      length: end - start,
    );
    final spaces = span(0, 4);
    final letters = span(5, 8);
    final references = span(9, 20);
    final nbsp = span(21, 27);
    expect(arena.isBlankText(spaces), isTrue);
    expect(arena.isBlankText(letters), isFalse);
    expect(arena.isBlankText(references), isTrue);
    expect(arena.isBlankText(nbsp), isFalse);
    expect(arena.isBlankText(arena.createTextNode('  ')), isTrue);
    expect(arena.isBlankText(arena.createTextNode(' a ')), isFalse);
    arena.setText(spaces, 'z');
    expect(arena.isBlankText(spaces), isFalse);
  });
}
