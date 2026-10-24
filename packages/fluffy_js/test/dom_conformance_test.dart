import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  group('Node constants', () {
    test('exist on the constructor and on every node', () {
      final dom = DomHarness('<div id="a"></div>');
      expect(
        dom.run(
          'const d = document.getElementById("a");'
          'result = [Node.ELEMENT_NODE, Node.ATTRIBUTE_NODE, Node.TEXT_NODE,'
          'Node.CDATA_SECTION_NODE, Node.PROCESSING_INSTRUCTION_NODE,'
          'Node.COMMENT_NODE, Node.DOCUMENT_NODE, Node.DOCUMENT_TYPE_NODE,'
          'Node.DOCUMENT_FRAGMENT_NODE, d.ELEMENT_NODE, document.DOCUMENT_NODE,'
          'd.firstChild, Node.DOCUMENT_POSITION_DISCONNECTED,'
          'Node.DOCUMENT_POSITION_PRECEDING, Node.DOCUMENT_POSITION_FOLLOWING,'
          'Node.DOCUMENT_POSITION_CONTAINS, Node.DOCUMENT_POSITION_CONTAINED_BY,'
          'Node.DOCUMENT_POSITION_IMPLEMENTATION_SPECIFIC,'
          'document.createTextNode("x").TEXT_NODE,'
          'Element.ELEMENT_NODE, Text.TEXT_NODE, Document.DOCUMENT_NODE].join();',
        ),
        '1,2,3,4,7,8,9,10,11,1,9,,1,2,4,8,16,32,3,1,3,9',
      );
    });
  });

  group('element.click()', () {
    const html = '''
<div id="outer"><button id="b">go</button><button id="off" disabled>no</button>
<form id="f"><input id="c" type="checkbox"><input id="r1" type="radio" name="g">
<input id="r2" type="radio" name="g" checked>
<label id="l" for="c">tick</label><button id="s" type="submit">s</button>
<button id="rs" type="reset">r</button></form>
<details id="d"><summary id="sum">t</summary>x</details></div>
''';

    test('dispatches a bubbling MouseEvent', () {
      final dom = DomHarness(html);
      expect(
        dom.run('''
const log = [];
document.getElementById('outer').addEventListener('click', e =>
  log.push([e.type, e.target.id, e.currentTarget.id, e instanceof MouseEvent, e.bubbles, e.cancelable, e.detail, e.isTrusted].join(':')));
document.getElementById('b').click();
result = log.join('|');
'''),
        'click:b:outer:true:true:true:1:false',
      );
    });

    test('a disabled control gets no click', () {
      final dom = DomHarness(html);
      expect(
        dom.run('''
let n = 0;
document.addEventListener('click', () => n++);
document.getElementById('off').click();
document.getElementById('b').click();
result = n;
'''),
        1,
      );
    });

    test('checkbox: new state visible in the listener, change fires', () {
      final dom = DomHarness(html);
      expect(
        dom.run('''
const log = [];
const c = document.getElementById('c');
c.addEventListener('click', () => log.push('click:' + c.checked));
c.addEventListener('input', () => log.push('input:' + c.checked));
c.addEventListener('change', () => log.push('change:' + c.checked));
c.click();
c.click();
c.addEventListener('click', e => e.preventDefault());
c.click();
log.push('final:' + c.checked);
result = log.join(' ');
'''),
        'click:true input:true change:true click:false input:false change:false '
        'click:true final:false',
      );
    });

    test('radios are exclusive and a cancelled click restores the group', () {
      final dom = DomHarness(html);
      expect(
        dom.run('''
const r1 = document.getElementById('r1'), r2 = document.getElementById('r2');
r1.click();
const a = [r1.checked, r2.checked].join();
r2.addEventListener('click', e => e.preventDefault());
r2.click();
result = a + '|' + [r1.checked, r2.checked].join();
'''),
        'true,false|true,false',
      );
    });

    test('a label forwards to its control', () {
      final dom = DomHarness(html);
      expect(
        dom.run('''
const log = [];
document.addEventListener('click', e => log.push(e.target.id));
document.getElementById('l').click();
result = log.join() + '|' + document.getElementById('c').checked;
'''),
        'l,c|true',
      );
    });

    test('a submit button fires submit and a cancelled one stops', () {
      final dom = DomHarness(html);
      var submitted = 0;
      dom.runtime.onSubmitRequest = (form) => submitted++;
      expect(
        dom.run('''
const log = [];
const f = document.getElementById('f');
f.addEventListener('submit', e => log.push(e.type + ':' + e.submitter.id));
document.getElementById('s').click();
f.addEventListener('submit', e => e.preventDefault());
document.getElementById('s').click();
result = log.join();
'''),
        'submit:s,submit:s',
      );
      expect(submitted, 1);
    });

    test('a reset button resets the form', () {
      final dom = DomHarness(html);
      expect(
        dom.run('''
const f = document.getElementById('f');
let resets = 0;
f.addEventListener('reset', () => resets++);
document.getElementById('rs').click();
result = resets;
'''),
        1,
      );
    });

    test('a summary toggles its details', () {
      final dom = DomHarness(html);
      expect(
        dom.run('''
const d = document.getElementById('d');
document.getElementById('sum').click();
const a = d.open;
document.getElementById('sum').click();
result = a + ',' + d.open;
'''),
        'true,false',
      );
    });

    test('a host that handles the click is the only one to run it', () {
      final dom = DomHarness(html);
      final clicked = <int>[];
      dom.runtime.onClickRequest = (node) {
        clicked.add(node);
        return true;
      };
      expect(
        dom.run('''
let n = 0;
document.addEventListener('click', () => n++);
document.getElementById('b').click();
result = n;
'''),
        0,
      );
      expect(clicked, [dom.byId('b')]);
    });
  });
}
