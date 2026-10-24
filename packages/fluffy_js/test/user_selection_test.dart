import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('getSelection reads what the user selected, either way round', () {
    final dom = DomHarness('<p id="p">one two</p>');
    final text = dom.arena.firstChildIdx[dom.byId('p')];
    dom.runtime.userSelected(text, 7, text, 4);
    expect(
      dom.run('''
const s = getSelection();
result = [s.toString(), s.anchorOffset, s.focusOffset, s.rangeCount,
  s.isCollapsed].join();
'''),
      'two,7,4,1,false',
    );
    dom.runtime.userClearedSelection();
    expect(dom.run('result = getSelection().rangeCount;'), 0);
  });

  test('a user selection fires selectionchange', () {
    final dom = DomHarness('<p id="p">one</p>');
    dom.run('''
globalThis.changes = 0;
document.addEventListener('selectionchange', () => changes++);
''');
    final text = dom.arena.firstChildIdx[dom.byId('p')];
    dom.runtime.userSelected(text, 0, text, 2);
    dom.advance(1);
    expect(dom.run('result = changes;'), 1);
  });
}
