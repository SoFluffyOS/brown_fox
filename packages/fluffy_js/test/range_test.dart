import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness page() => DomHarness(
  '<html><body><div id="root"><p id="p1">Hello <b id="b">bold</b> world</p><p id="p2">Second paragraph</p><!--note--></div></body></html>',
);

void main() {
  group('live ranges', () {
    test('follow the edits of the tree and of text, as Chrome moves them', () {
      expect(
        page().show('''
          var root=document.getElementById('root');
          var t=document.getElementById('p1').firstChild;
          var out=[];
          var r=document.createRange();
          r.setStart(t,4);
          r.setEnd(t,6);
          t.insertData(0,'XX');
          out.push(r.startOffset, r.endOffset);
          r.setStart(t,2);
          r.setEnd(t,7);
          t.deleteData(1,4);
          out.push(r.startOffset, r.endOffset);
          t.replaceData(0,1,'abc');
          out.push(r.startOffset, r.endOffset);
          t.data='zz';
          out.push(r.startOffset, r.endOffset);
          var r2=document.createRange();
          r2.setStart(root,2);
          r2.setEnd(root,3);
          root.insertBefore(document.createElement('i'), root.firstChild);
          out.push(r2.startOffset, r2.endOffset);
          root.firstChild.remove();
          document.getElementById('p1').remove();
          out.push(r2.startOffset, r2.endOffset);
          var bt=document.getElementById('b');
          var r3=document.createRange();
          r3.selectNodeContents(document.getElementById('p2').firstChild);
          document.getElementById('p2').remove();
          out.push(r3.startContainer.id, r3.startOffset, r3.endOffset);
          var r4=document.createRange();
          r4.setStart(root,1);
          r4.setEnd(root.lastChild,2);
          root.innerHTML='<u>x</u>';
          out.push(r4.startContainer===root, r4.startOffset, r4.endContainer===root, r4.endOffset);
          var r5=document.createRange();
          r5.setStart(root,1);
          root.appendChild(document.createElement('s'));
          root.prepend('a','b');
          out.push(r5.startOffset);
          var c=r5.cloneRange();
          root.firstChild.remove();
          out.push(c.startOffset);
          result = out.join();
        '''),
        "'6,8,1,3,0,5,0,0,3,4,1,2,root,0,0,true,0,true,0,3,2'",
      );
    });
  });

  group('Selection.containsNode', () {
    test('reads the selection from its first and last text, as Chrome '
        'does', () {
      expect(
        page().show('''
          const root = document.getElementById('root');
          root.innerHTML = '<div id="box"><span id="s1">one</span><span id="s2">two</span>text</div>'
            + '<ul id="list"><li>a</li><li>b</li><li>c</li></ul>';
          const box = document.getElementById('box'), s1 = document.getElementById('s1');
          const s2 = document.getElementById('s2'), li = document.getElementById('list').children;
          const s = getSelection();
          s.selectAllChildren(box);
          const out = [s.containsNode(s1), s.containsNode(s2), s.containsNode(box.lastChild),
            s.containsNode(s1.firstChild), s.containsNode(box, true)];
          s.selectAllChildren(document.getElementById('list'));
          out.push(s.containsNode(li[0]), s.containsNode(li[1]), s.containsNode(li[2]),
            s.containsNode(li[0].firstChild), s.containsNode(document.getElementById('list')));
          result = out.join();
        '''),
        "'false,true,true,true,true,false,true,false,true,false'",
      );
    });
  });

  group('NodeFilter and TreeWalker', () {
    test('walks elements in document order with a filter', () {
      expect(
        page().show('''
          const w = document.createTreeWalker(document.getElementById('root'), NodeFilter.SHOW_ELEMENT,
            { acceptNode: n => n.tagName === 'B' ? NodeFilter.FILTER_SKIP : NodeFilter.FILTER_ACCEPT });
          const out = [];
          while (w.nextNode()) out.push(w.currentNode.id || w.currentNode.tagName);
          result = out.join();
        '''),
        "'p1,p2'",
      );
    });

    test('text nodes only, and backwards navigation', () {
      expect(
        page().show('''
          const w = document.createTreeWalker(document.getElementById('root'), NodeFilter.SHOW_TEXT);
          const fwd = []; while (w.nextNode()) fwd.push(w.currentNode.data);
          const back = []; while (w.previousNode()) back.push(w.currentNode.data);
          result = [fwd.join('|'), back.join('|')].join('#');
        '''),
        "'Hello |bold| world|Second paragraph# world|bold|Hello '",
      );
    });

    test('firstChild, lastChild, siblings and parentNode', () {
      expect(
        page().show('''
          const w = document.createTreeWalker(document.getElementById('root'), NodeFilter.SHOW_ELEMENT);
          const a = w.firstChild().id; const b = w.nextSibling().id; const c = w.previousSibling().id;
          const d = w.lastChild().id; const e = w.parentNode().id;
          result = [a, b, c, d, e].join();
        '''),
        "'p1,p2,p1,b,p1'",
      );
    });

    test('NodeIterator visits matching nodes', () {
      expect(
        page().show('''
          const it = document.createNodeIterator(document.getElementById('root'), NodeFilter.SHOW_COMMENT | NodeFilter.SHOW_ELEMENT);
          const out = []; let n;
          while ((n = it.nextNode())) out.push(n.nodeType === 8 ? '#' + n.data : n.id);
          result = out.join();
        '''),
        "'root,p1,b,p2,#note'",
      );
    });
  });

  group('Range', () {
    test('boundary points, collapse and toString', () {
      expect(
        page().show('''
          const r = document.createRange();
          const t = document.getElementById('p1').firstChild;
          r.setStart(t, 2); r.setEnd(document.getElementById('p2').firstChild, 6);
          const text = r.toString();
          const common = r.commonAncestorContainer.id;
          r.collapse(true);
          result = [text, common, r.collapsed, r.startOffset].join('|');
        '''),
        "'llo bold worldSecond|root|true|2'",
      );
    });

    test('selectNodeContents and selectNode', () {
      expect(
        page().show('''
          const r = new Range();
          r.selectNodeContents(document.getElementById('p2'));
          const a = [r.startOffset, r.endOffset, r.toString()].join();
          r.selectNode(document.getElementById('b'));
          result = [a, r.startContainer.id, r.startOffset, r.endOffset, r.toString()].join('|');
        '''),
        "'0,1,Second paragraph|p1|1|2|bold'",
      );
    });

    test('cloneContents copies partially selected elements', () {
      expect(
        page().show('''
          const r = document.createRange();
          r.setStart(document.getElementById('p1').firstChild, 3);
          r.setEnd(document.getElementById('p2').firstChild, 3);
          const frag = r.cloneContents();
          const wrap = document.createElement('div'); wrap.appendChild(frag);
          result = wrap.innerHTML + '|' + document.getElementById('root').children.length;
        '''),
        "'<p id=\"p1\">lo <b id=\"b\">bold</b> world</p><p id=\"p2\">Sec</p>|2'",
      );
    });

    test('extractContents removes the content and collapses', () {
      expect(
        page().show('''
          const r = document.createRange();
          r.setStart(document.getElementById('p1').firstChild, 3);
          r.setEnd(document.getElementById('p2').firstChild, 3);
          const frag = r.extractContents();
          const wrap = document.createElement('div'); wrap.appendChild(frag);
          result = [wrap.textContent, document.getElementById('p1').textContent,
            document.getElementById('p2').textContent, r.collapsed].join('|');
        '''),
        "'lo bold worldSec|Hel|ond paragraph|true'",
      );
    });

    test('deleteContents inside one text node', () {
      expect(
        page().show('''
          const r = document.createRange();
          const t = document.getElementById('p2').firstChild;
          r.setStart(t, 0); r.setEnd(t, 7);
          r.deleteContents();
          result = document.getElementById('p2').textContent;
        '''),
        "'paragraph'",
      );
    });

    test('insertNode splits text and surroundContents wraps', () {
      expect(
        page().show('''
          const r = document.createRange();
          const t = document.getElementById('p2').firstChild;
          r.setStart(t, 6); r.setEnd(t, 6);
          const mark = document.createElement('i'); mark.textContent = '*';
          r.insertNode(mark);
          const r2 = document.createRange();
          r2.selectNodeContents(document.getElementById('p1').firstChild);
          const strong = document.createElement('strong');
          r2.surroundContents(strong);
          result = [document.getElementById('p2').innerHTML, document.getElementById('p1').innerHTML].join('|');
        '''),
        "'Second<i>*</i> paragraph|<strong>Hello </strong><b id=\"b\">bold</b> world'",
      );
    });

    test('compareBoundaryPoints and comparePoint', () {
      expect(
        page().show('''
          const a = document.createRange(); a.selectNodeContents(document.getElementById('p1'));
          const b = document.createRange(); b.selectNodeContents(document.getElementById('p2'));
          result = [a.compareBoundaryPoints(Range.START_TO_START, b), b.compareBoundaryPoints(Range.START_TO_START, a),
            a.compareBoundaryPoints(Range.END_TO_END, a), a.comparePoint(document.getElementById('b'), 0),
            a.comparePoint(document.getElementById('p2'), 0), a.isPointInRange(document.getElementById('b'), 0),
            a.intersectsNode(document.getElementById('b')), a.intersectsNode(document.getElementById('p2'))].join();
        '''),
        "'-1,1,0,0,1,true,true,false'",
      );
    });

    test('createContextualFragment parses markup', () {
      expect(
        page().show('''
          const r = document.createRange();
          const f = r.createContextualFragment('<span>a</span><em>b</em>');
          result = [f.childNodes.length, f.firstChild.tagName, f.nodeType].join();
        '''),
        "'2,SPAN,11'",
      );
    });

    test('invalid boundaries throw DOMExceptions', () {
      expect(
        page().show('''
          const r = document.createRange(); const out = [];
          try { r.setStart(document.getElementById('p1'), 99) } catch (e) { out.push(e.name) }
          try { r.setStartBefore(document.createElement('x')) } catch (e) { out.push(e.name) }
          result = out.join();
        '''),
        "'IndexSizeError,InvalidNodeTypeError'",
      );
    });
  });

  group('Selection', () {
    test('selecting content and reading it back', () {
      expect(
        page().show('''
          const sel = getSelection();
          const before = [sel.rangeCount, sel.type, sel.toString()].join();
          sel.selectAllChildren(document.getElementById('p2'));
          const during = [sel.rangeCount, sel.type, sel.toString(), sel.anchorNode.id, sel.focusOffset].join();
          sel.removeAllRanges();
          result = [before, during, sel.rangeCount, sel === document.getSelection()].join('|');
        '''),
        "'0,None,|1,Range,Second paragraph,p2,1|0|true'",
      );
    });

    test('collapse, extend and setBaseAndExtent set direction', () {
      expect(
        page().show('''
          const sel = getSelection(); const t = document.getElementById('p1').firstChild;
          sel.collapse(t, 2);
          const caret = [sel.type, sel.isCollapsed, sel.anchorOffset].join();
          sel.extend(t, 5);
          const forward = [sel.type, sel.direction, sel.toString()].join();
          sel.setBaseAndExtent(t, 5, t, 1);
          const backward = [sel.direction, sel.anchorOffset, sel.focusOffset, sel.getRangeAt(0).toString()].join();
          result = [caret, forward, backward].join('|');
        '''),
        "'Caret,true,2|Range,forward,llo|backward,5,1,ello'",
      );
    });

    test('addRange and selectionchange', () {
      final dom = page();
      dom.run('''
        globalThis.fired = 0;
        document.addEventListener('selectionchange', () => fired++);
        const r = document.createRange(); r.selectNodeContents(document.getElementById('b'));
        getSelection().addRange(r);
      ''');
      dom.advance(10);
      expect(
        dom.show(
          'result = [fired, getSelection().toString(), getSelection().getRangeAt(0) === r].join()',
        ),
        "'1,bold,true'",
      );
    });
  });

  group('character data', () {
    test('splitText and the data methods', () {
      expect(
        page().show('''
          const t = document.getElementById('p2').firstChild;
          const tail = t.splitText(6);
          tail.appendData('!'); tail.insertData(0, '>'); tail.deleteData(1, 1); tail.replaceData(0, 1, '<');
          result = [t.data, tail.data, tail.substringData(0, 3), document.getElementById('p2').childNodes.length,
            t instanceof CharacterData, document.querySelector('#root').lastChild instanceof Comment].join('|');
        '''),
        "'Second|<paragraph!|<pa|2|true|true'",
      );
    });

    test('Text, Comment and DocumentFragment constructors', () {
      expect(
        page().show('''
          const t = new Text('hi'); const c = new Comment('c'); const f = new DocumentFragment();
          f.append(t, c);
          result = [t.data, c.data, c.nodeType, f.childNodes.length, f.nodeType, new Option('a', 'b', false, true).selected,
            new Audio('x.mp3').tagName].join();
        '''),
        "'hi,c,8,2,11,true,AUDIO'",
      );
    });
  });
}
