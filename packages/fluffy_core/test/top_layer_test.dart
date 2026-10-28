import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
  test('elements are kept in the order they were added, the last on top', () {
    final layer = TopLayer()
      ..add(4, TopLayerKind.popover)
      ..add(2, TopLayerKind.modal)
      ..add(7, TopLayerKind.popover);
    expect([for (var i = 0; i < layer.length; i++) layer.nodeAt(i)], [4, 2, 7]);
    expect(layer.kindOf(2), TopLayerKind.modal);
    expect(layer.kindOf(9), TopLayerKind.none);
    expect(layer.topModal, 2);
  });

  test('adding an element again moves it to the top', () {
    final layer = TopLayer()
      ..add(1, TopLayerKind.popover)
      ..add(2, TopLayerKind.popover)
      ..add(1, TopLayerKind.popover);
    expect([for (var i = 0; i < layer.length; i++) layer.nodeAt(i)], [2, 1]);
  });

  test('an arena drops the elements a removal takes out of the document', () {
    final arena = DocumentArena(AtomTable());
    final root = arena.createElement(arena.atoms.intern('html'));
    final box = arena.createElement(arena.atoms.intern('div'));
    final inner = arena.createElement(arena.atoms.intern('p'));
    final other = arena.createElement(arena.atoms.intern('span'));
    arena.appendChild(box, inner);
    arena.appendChild(root, box);
    arena.appendChild(root, other);
    expect(root, 0);
    arena.topLayer
      ..add(inner, TopLayerKind.popover)
      ..add(other, TopLayerKind.modal);
    arena.stateFlags[inner] |= StateFlags.topLayer;
    arena.detach(box);
    expect(arena.topLayer.contains(inner), isFalse);
    expect(arena.stateFlags[inner] & StateFlags.topLayer, 0);
    expect(arena.topLayer.contains(other), isTrue);
  });
}
