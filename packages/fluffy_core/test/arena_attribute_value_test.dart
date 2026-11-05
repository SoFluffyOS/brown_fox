import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
  test('an attribute given as a value reads that value and indexes it', () {
    final arena = DocumentArena(AtomTable(), capacity: 4);
    final root = arena.openNode(tag: Atoms.document);
    final code = arena.openNode(tag: Atoms.code, parent: root);
    arena
      ..addAttributeValue(
        code,
        name: Atoms.classAttr,
        value: 'language-dart x',
      )
      ..addAttributeValue(code, name: Atoms.idAttr, value: 'fn-1');
    expect(arena.attribute(code, Atoms.classAttr), 'language-dart x');
    expect(arena.hasClass(code, arena.atoms.intern('language-dart')), isTrue);
    expect(arena.hasClass(code, arena.atoms.intern('x')), isTrue);
    expect(arena.elementById(arena.atoms.intern('fn-1')), code);
  });
}
