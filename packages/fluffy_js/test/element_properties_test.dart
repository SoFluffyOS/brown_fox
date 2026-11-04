import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String _run(String source) {
  final dom = DomHarness(
    '<title> A   title\n here </title><div id="ce" contenteditable>edit</div>'
    '<div id="box"></div><a id="lnk" href="#">l</a><a id="bare">b</a>'
    '<input id="in"><input id="hid" type="hidden"><button id="btn"></button>',
  );
  final shown = dom.show(source);
  if (dom.reports.isNotEmpty) return dom.reports.first;
  return shown;
}

void main() {
  test('contentEditable is a keyword and spellcheck a boolean', () {
    expect(
      _run('''
        const ce = document.getElementById('ce'), box = document.getElementById('box');
        const before = [ce.contentEditable, box.contentEditable, ce.isContentEditable,
          box.isContentEditable, box.spellcheck];
        box.contentEditable = 'true';
        const on = [box.contentEditable, box.isContentEditable, box.getAttribute('contenteditable')];
        box.contentEditable = 'inherit';
        let bad;
        try { box.contentEditable = 'maybe'; } catch (e) { bad = e.name; }
        box.spellcheck = false;
        result = before.concat(on, box.hasAttribute('contenteditable'), bad,
          box.spellcheck, box.getAttribute('spellcheck')).join();
      '''),
      "'true,inherit,true,false,true,true,true,true,false,SyntaxError,false,false'",
    );
  });

  test('tabIndex defaults to 0 for what takes focus by itself', () {
    expect(
      _run('''
        const ids = ['box', 'lnk', 'bare', 'in', 'hid', 'btn', 'ce'];
        result = ids.map(id => document.getElementById(id).tabIndex).join();
      '''),
      "'-1,0,-1,0,-1,0,0'",
    );
  });

  test('innerText and a selection read text as it is rendered', () {
    expect(
      _run('''
        const box = document.getElementById('box');
        box.innerHTML = '<ul><li>x</li><li>y</li></ul><p>a</p><p>b</p>'
          + '<div style="display:flex"><span>c</span><span>d</span></div>'
          + '<table><tr><td>e</td><td>f</td></tr><tr><td>g</td></tr></table>'
          + 'h<br>i<span style="display:none">z</span>';
        const s = getSelection();
        s.selectAllChildren(box);
        const shown = (text) => text.replace(/\\n/g, '|').replace(/\\t/g, '>');
        result = [shown(box.innerText), shown(s.toString())].join(' ');
      '''),
      "'x|y||a||b||c|d|e>f|g|h|i x|y||a||b||c|d|e>f|g|h|i'",
    );
  });

  test('innerText turns line breaks into br elements', () {
    expect(
      _run('''
        const box = document.getElementById('box');
        box.innerText = 'a\\nb\\n\\nc';
        const html = box.innerHTML;
        box.innerText = 'plain';
        result = [html, box.innerHTML].join(' ');
      '''),
      "'a<br>b<br><br>c plain'",
    );
  });

  test('document.title collapses whitespace', () {
    expect(_run('result = document.title'), "'A title here'");
  });

  test('getHTML and setHTMLUnsafe', () {
    expect(
      _run('''
        const box = document.getElementById('box');
        box.setHTMLUnsafe('<i>q</i>');
        result = [box.getHTML(), box.innerHTML].join(' ');
      '''),
      "'<i>q</i> <i>q</i>'",
    );
  });
}
