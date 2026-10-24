import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  DomHarness page() => DomHarness('<input id="field">')
    ..run('''
const seen = [];
const field = document.getElementById('field');
for (const type of ['keydown', 'beforeinput', 'input', 'compositionupdate']) {
  field.addEventListener(type, e => seen.push(e));
}
''');

  test('a key event carries its code, modifiers and repeat', () {
    final dom = page();
    dom.runtime.dispatchEvent(
      DomEvent(
        Atoms.keydown,
        dom.byId('field'),
        key: 'z',
        code: 'KeyZ',
        modifiers: DomEvent.metaKey | DomEvent.shiftKey,
        repeat: true,
      ),
    );
    expect(
      dom.run('''
const e = seen[0];
result = [e instanceof KeyboardEvent, e.key, e.code, e.keyCode, e.metaKey,
  e.shiftKey, e.ctrlKey, e.repeat, e.isTrusted, e.getModifierState('Meta')].join();
'''),
      'true,z,KeyZ,90,true,true,false,true,true,true',
    );
  });

  test('a key on the numpad and a right modifier report their location', () {
    final dom = page();
    for (final (key, code) in [('1', 'Numpad1'), ('Shift', 'ShiftRight')]) {
      dom.runtime.dispatchEvent(
        DomEvent(Atoms.keydown, dom.byId('field'), key: key, code: code),
      );
    }
    expect(
      dom.run('result = seen.map(e => e.location + ":" + e.keyCode).join();'),
      '3:97,2:16',
    );
  });

  test('input events carry their type and data', () {
    final dom = page();
    final atoms = dom.arena.atoms;
    dom.runtime.dispatchEvent(
      DomEvent(
        atoms.intern('beforeinput'),
        dom.byId('field'),
        inputType: 'insertText',
        data: 'é',
      ),
    );
    dom.runtime.dispatchEvent(
      DomEvent(
        atoms.intern('input'),
        dom.byId('field'),
        inputType: 'deleteContentBackward',
        cancelable: false,
      ),
    );
    expect(
      dom.run('''
result = seen.map(e => [e instanceof InputEvent, e.inputType, e.data,
  e.cancelable].join(':')).join();
'''),
      'true:insertText:é:true,true:deleteContentBackward::false',
    );
  });

  test('a composition event carries the text being composed', () {
    final dom = page();
    dom.runtime.dispatchEvent(
      DomEvent(
        dom.arena.atoms.intern('compositionupdate'),
        dom.byId('field'),
        data: 'にほ',
      ),
    );
    expect(
      dom.run(
        'result = seen[0] instanceof CompositionEvent && seen[0].data;',
      ),
      'にほ',
    );
  });

  test('script and the user share a text control selection', () {
    final dom = page();
    final field = dom.byId('field');
    dom.arena.controls.setValue(field, 'hello');
    dom.arena.controls.setSelection(field, 1, 3);
    expect(
      dom.run('''
const f = document.getElementById('field');
const before = f.selectionStart + ':' + f.selectionEnd;
f.setSelectionRange(0, 5, 'backward');
result = before;
'''),
      '1:3',
    );
    expect(
      dom.arena.controls.selectionOf(field),
      const TextControlSelection(0, 5, backward: true),
    );
  });
}
