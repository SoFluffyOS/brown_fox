import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
  test('a text control keeps the selection the user or script placed', () {
    final arena = DocumentArena(AtomTable());
    final input = arena.createElement(Atoms.input);
    final controls = arena.controls;
    arena.clearDirty();
    expect(controls.selectionOf(input), isNull);
    controls.setSelection(input, 1, 4, backward: true);
    final selection = controls.selectionOf(input);
    expect(selection, const TextControlSelection(1, 4, backward: true));
    expect(selection?.extent, 1);
    expect(selection?.base, 4);
    expect(arena.dirtyFlags[input] & DirtyFlags.paint, isNot(0));
    controls.reset(input);
    expect(controls.selectionOf(input), isNull);
  });

  test('events carry the modifiers held', () {
    final event = DomEvent(
      Atoms.keydown,
      0,
      key: 'a',
      modifiers: DomEvent.shiftKey | DomEvent.metaKey,
    );
    expect(event.shift, isTrue);
    expect(event.meta, isTrue);
    expect(event.ctrl, isFalse);
    expect(event.cancelable, isTrue);
  });
}
