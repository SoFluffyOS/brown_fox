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

  test('the host hears what script selects, not what the user did', () {
    final dom = DomHarness('<p id="p">one two</p>');
    final heard = <String>[];
    dom.runtime.listenForScriptSelection(
      (anchor, focus) => heard.add(
        '${anchor?.node}:${anchor?.offset}-${focus?.node}:${focus?.offset}',
      ),
    );
    final p = dom.byId('p');
    final text = dom.arena.firstChildIdx[p];
    dom.runtime.userSelected(text, 0, text, 3);
    expect(heard, isEmpty);
    dom.run("getSelection().selectAllChildren(document.getElementById('p'));");
    expect(heard, ['$p:0-$p:1']);
    dom.run('getSelection().removeAllRanges();');
    expect(heard.last, 'null:null-null:null');
  });

  test('a host that listens late hears what script selected before', () {
    final dom = DomHarness('<p id="p">one two</p>');
    dom.run("getSelection().selectAllChildren(document.getElementById('p'));");
    final heard = <String>[];
    dom.runtime.listenForScriptSelection(
      (anchor, focus) => heard.add('${anchor?.offset}-${focus?.offset}'),
    );
    expect(heard, ['0-1']);
  });
}
