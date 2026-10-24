import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

const _form = '''
<form>
  <input name="q" value="default">
  <input name="q" value="second">
  <input type="password" name="secret">
  <input type="checkbox" id="news" checked>
  <input type="radio" name="size" value="s">
  <input type="radio" name="size" value="l">
  <textarea name="note">markup</textarea>
  <select name="pick"><option>a</option><option>b</option></select>
  <input name="untouched" value="same">
</form>''';

DocumentArena _load() {
  final arena = DocumentArena(AtomTable());
  HtmlParser(arena).parse(const StringSourceText(_form));
  return arena;
}

List<int> _all(DocumentArena arena, int tag) => [
  for (final node in arena.descendants(0))
    if (arena.isElement(node) && arena.tagAtom[node] == tag) node,
];

void main() {
  test('what the user changed comes back in the page loaded again', () {
    final first = _load();
    final inputs = _all(first, Atoms.input);
    final controls = first.controls
      ..setValue(inputs[1], 'typed')
      ..setValue(inputs[2], 'hunter2')
      ..setChecked(inputs[3], false)
      ..setChecked(inputs[5], true)
      ..setValue(_all(first, Atoms.textarea).single, 'my note')
      ..setSelected(_all(first, Atoms.option)[1], true);
    expect(controls.value(inputs[1]), 'typed');

    final saved = FormState.fromJson(FormState.capture(first).toJson());
    expect(saved.values.keys.any((key) => key.contains('secret')), isFalse);

    final second = _load();
    expect(saved.applyTo(second), 5);
    final again = _all(second, Atoms.input);
    expect(second.controls.value(again[0]), 'default');
    expect(second.controls.value(again[1]), 'typed');
    expect(second.controls.value(again[2]), '');
    expect(second.controls.isChecked(again[3]), isFalse);
    expect(second.controls.isChecked(again[5]), isTrue);
    expect(
      second.controls.value(_all(second, Atoms.textarea).single),
      'my note',
    );
    expect(second.controls.isSelected(_all(second, Atoms.option)[1]), isTrue);
    expect(second.controls.hasDirtyValue(again.last), isFalse);
  });

  test('a page nobody typed in has nothing to keep', () {
    expect(FormState.capture(_load()).isEmpty, isTrue);
  });
}
