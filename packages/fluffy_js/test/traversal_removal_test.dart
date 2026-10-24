import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String _run(String source) {
  final dom = DomHarness(
    '<ul id="list"><li id="a">a</li><li id="b">b<i id="bi">i</i></li>'
    '<li id="c">c</li></ul><p id="p">Hello</p>',
  );
  final shown = dom.show(source);
  if (dom.reports.isNotEmpty) return dom.reports.first;
  return shown;
}

void main() {
  test('a NodeIterator moves off a node that is removed', () {
    expect(
      _run('''
        const list = document.getElementById('list');
        const it = document.createNodeIterator(list, NodeFilter.SHOW_ELEMENT);
        it.nextNode(); it.nextNode();
        document.getElementById('a').remove();
        const afterFirst = [it.referenceNode.id, it.nextNode().id];
        it.nextNode();
        document.getElementById('b').remove();
        result = afterFirst.concat(it.referenceNode.id, it.pointerBeforeReferenceNode,
          it.nextNode().id, it.nextNode()).join();
      '''),
      "'list,b,list,false,c,'",
    );
  });

  test('StaticRange keeps the boundary points it was given', () {
    expect(
      _run('''
        const p = document.getElementById('p');
        const range = new StaticRange({ startContainer: p, startOffset: 0,
          endContainer: p.firstChild, endOffset: 2 });
        const empty = new StaticRange({ startContainer: p, startOffset: 1,
          endContainer: p, endOffset: 1 });
        let missing;
        try { new StaticRange(); } catch (e) { missing = e.name; }
        result = [range.startContainer === p, range.endOffset, range.collapsed,
          empty.collapsed, missing].join();
      '''),
      "'true,2,false,true,TypeError'",
    );
  });
}
