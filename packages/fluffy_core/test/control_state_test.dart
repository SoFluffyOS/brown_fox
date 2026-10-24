import 'package:fluffy_core/fluffy_core.dart';
import 'package:test/test.dart';

void main() {
  late DocumentArena arena;
  late int input;

  setUp(() {
    arena = DocumentArena(AtomTable());
    final root = arena.openNode(tag: Atoms.document);
    input = arena.createElement(Atoms.input);
    arena
      ..appendChild(root, input)
      ..setAttribute(input, Atoms.valueAttr, 'default')
      ..clearDirty();
  });

  test('a control reads its attributes until its state is set', () {
    expect(arena.controls.value(input), 'default');
    arena.setAttribute(input, Atoms.valueAttr, 'other');
    expect(arena.controls.value(input), 'other');
    arena.controls.setValue(input, 'typed');
    arena.setAttribute(input, Atoms.valueAttr, 'later');
    expect(arena.controls.value(input), 'typed');
    expect(arena.attribute(input, Atoms.valueAttr), 'later');
  });

  test('checkedness stands apart from the checked attribute once set', () {
    expect(arena.controls.isChecked(input), isFalse);
    arena.setAttribute(input, Atoms.checked, '');
    expect(arena.controls.isChecked(input), isTrue);
    arena.controls.setChecked(input, false);
    expect(arena.controls.isChecked(input), isFalse);
    expect(arena.hasAttribute(input, Atoms.checked), isTrue);
  });

  test('a change raises style on the control, reset restores defaults', () {
    arena.controls.setValue(input, 'typed');
    expect(arena.dirtyFlags[input] & DirtyFlags.style, isNot(0));
    arena
      ..clearDirty()
      ..controls.reset(input);
    expect(arena.controls.value(input), 'default');
    expect(arena.controls.hasDirtyValue(input), isFalse);
    expect(arena.dirtyFlags[input] & DirtyFlags.style, isNot(0));
  });
}
