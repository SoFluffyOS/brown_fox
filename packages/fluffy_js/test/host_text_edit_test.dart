import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('text the host types is seen by script and its observers', () {
    final dom = DomHarness('<div id="d" contenteditable>ab</div>');
    dom.run('''
globalThis.records = [];
new MutationObserver(list => {
  for (const r of list) records.push(r.type + ':' + r.oldValue + '>' + r.target.data);
}).observe(document.getElementById('d'), {characterData: true, subtree: true, characterDataOldValue: true});
''');
    final text = dom.arena.firstChildIdx[dom.byId('d')];
    dom.arena.setText(text, 'abc');
    dom.advance(1);
    expect(
      dom.run("result = document.getElementById('d').textContent;"),
      'abc',
    );
    expect(dom.run('result = records.join();'), 'characterData:ab>abc');
  });
}
