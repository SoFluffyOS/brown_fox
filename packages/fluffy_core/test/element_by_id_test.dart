import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
  late DocumentArena arena;
  late int root;
  late int id;

  int element(String value) {
    final node = arena.createElement(arena.atoms.intern('i'));
    arena.setAttribute(node, Atoms.idAttr, value);
    return node;
  }

  setUp(() {
    arena = DocumentArena(AtomTable());
    root = arena.openNode(tag: Atoms.document);
    arena.closeNode(root);
    id = arena.atoms.intern('a');
  });

  test('the first element with an id in tree order, as Chrome finds it', () {
    final first = element('a');
    final second = element('a');
    arena
      ..appendChild(root, first)
      ..appendChild(root, second);
    expect(arena.elementById(id), first);
  });

  test('an element put before another with the same id is found', () {
    final later = element('a');
    arena.appendChild(root, later);
    final earlier = element('a');
    arena.insertBefore(root, earlier, later);
    expect(arena.elementById(id), earlier);
  });

  test('the next one is found once the first gives up the id', () {
    final first = element('a');
    final second = element('a');
    arena
      ..appendChild(root, first)
      ..appendChild(root, second);
    arena.removeAttribute(first, Atoms.idAttr);
    expect(arena.elementById(id), second);
    arena.setAttribute(second, Atoms.idAttr, 'b');
    expect(arena.elementById(id), DocumentArena.noNode);
  });

  test('a unique id is found without walking the tree', () {
    final only = element('a');
    arena.appendChild(root, only);
    expect(arena.elementById(id), only);
  });
}
