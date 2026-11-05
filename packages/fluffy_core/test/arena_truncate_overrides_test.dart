import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'truncate forgets the overridden values of the attributes it drops only',
    () {
      final arena = DocumentArena(AtomTable(), capacity: 4);
      final root = arena.openNode(tag: Atoms.document);
      final kept = arena.openNode(tag: Atoms.div, parent: root);
      // Enough attributes that slot numbers pass the node numbers.
      for (var index = 0; index < 4; index++) {
        final slot = arena.addAttribute(
          kept,
          name: arena.atoms.intern('data-$index'),
          buffer: DocumentArena.noBuffer,
          start: 0,
          length: 0,
        );
        arena.attrOverrides[slot] = 'kept $index';
      }
      arena.closeNode(kept);
      final dropped = arena.openNode(tag: Atoms.span, parent: root);
      final slot = arena.addAttribute(
        dropped,
        name: arena.atoms.intern('title'),
        buffer: DocumentArena.noBuffer,
        start: 0,
        length: 0,
      );
      arena.attrOverrides[slot] = 'gone';
      arena
        ..closeNode(dropped)
        ..closeNode(root)
        ..truncate(dropped);
      for (var index = 0; index < 4; index++) {
        expect(
          arena.attribute(kept, arena.atoms.intern('data-$index')),
          'kept $index',
        );
      }
      final again = arena.openNode(tag: Atoms.span, parent: root);
      final buffer = arena.registerSource(const StringSourceText('new'));
      arena.addAttribute(
        again,
        name: Atoms.classAttr,
        buffer: buffer,
        start: 0,
        length: 3,
      );
      expect(arena.attribute(again, Atoms.classAttr), 'new');
    },
  );
}
