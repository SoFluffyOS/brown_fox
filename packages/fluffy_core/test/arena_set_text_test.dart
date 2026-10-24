import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
  test('setText changes the data and reports the old one', () {
    final arena = DocumentArena(AtomTable());
    final box = arena.createElement(Atoms.div);
    final text = arena.createTextNode('ab');
    arena.appendChild(box, text);
    arena.clearDirty();
    final seen = <(int, int, String?)>[];
    arena.onMutation = (kind, target, related, name, old) =>
        seen.add((kind, target, old));
    arena.setText(text, 'abc');
    arena.setText(text, 'abc');
    expect(arena.textOf(text), 'abc');
    expect(seen, [(DocumentArena.mutationCharacterData, text, 'ab')]);
    expect(arena.dirtyFlags[box] & DirtyFlags.layout, isNot(0));
  });
}
