import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const _page =
    '<html><body><ul id="list"><li>a</li><!-- c --><li>b</li></ul></body></html>';

void main() {
  test('childNodes and children are one live list per node', () {
    final dom = DomHarness(_page);
    expect(
      dom.run('''
        const ul = document.getElementById('list');
        const nodes = ul.childNodes, kids = ul.children;
        const same = nodes === ul.childNodes && kids === ul.children;
        const before = [nodes.length, kids.length, ul.childElementCount].join();
        ul.appendChild(document.createElement('li'));
        ul.insertBefore(document.createTextNode('t'), ul.firstChild);
        ul.removeChild(ul.children[0]);
        result = [same, before, nodes.length, kids.length, ul.childElementCount,
          kids[kids.length - 1].tagName, nodes[0].nodeType].join('|');'''),
      'true|3,2,2|4|2|2|LI|3',
    );
  });

  test('a loop over children.length with index reads is linear', () {
    final dom = DomHarness(_page);
    dom.vm.fuel = 1 << 60;
    final watch = Stopwatch()..start();
    final total = dom.run('''
      const ul = document.getElementById('list');
      for (let i = 0; i < 6000; i++) ul.appendChild(document.createElement('li'));
      let n = 0;
      for (let k = 0; k < 5; k++) {
        for (let i = 0; i < ul.children.length; i++) { if (ul.children[i].tagName === 'LI') n++; }
        for (let i = 0; i < ul.childNodes.length; i++) { if (ul.childNodes[i].nodeType === 1) n++; }
      }
      result = n;''');
    watch.stop();
    expect(total, 60020);
    expect(watch.elapsedMilliseconds, lessThan(1500));
  });
}
