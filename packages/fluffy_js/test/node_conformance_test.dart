import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const _page =
    '<div id="box" title="t"><span id="s1">one</span><span id="s2">two</span>'
    'text</div><p id="p">Hello <b id="bold">bold</b> world</p>';

String _run(String source) {
  final dom = DomHarness(_page);
  final shown = dom.show(source);
  if (dom.reports.isNotEmpty) return dom.reports.first;
  return shown;
}

void main() {
  test('compareDocumentPosition tells preceding from following', () {
    expect(
      _run('''
        const s1 = document.getElementById('s1'), s2 = document.getElementById('s2');
        const bold = document.getElementById('bold'), box = document.getElementById('box');
        const loose = document.createElement('i');
        const apart = s1.compareDocumentPosition(loose);
        result = [s1.compareDocumentPosition(s2), s2.compareDocumentPosition(s1),
          box.compareDocumentPosition(s1), s1.compareDocumentPosition(box),
          bold.compareDocumentPosition(s1), s1.compareDocumentPosition(bold),
          apart & 1, apart & 32, (apart & 6) !== 0,
          loose.compareDocumentPosition(s1) === (apart ^ 6)].join();
      '''),
      "'4,2,20,10,2,4,1,32,true,true'",
    );
  });

  test('normalize joins adjacent text and drops empty text', () {
    expect(
      _run('''
        const box = document.getElementById('box');
        box.appendChild(document.createTextNode('a'));
        box.appendChild(document.createTextNode(''));
        box.appendChild(document.createTextNode('b'));
        const inner = document.getElementById('s1');
        inner.appendChild(document.createTextNode('!'));
        document.body.normalize();
        result = [box.childNodes.length, box.lastChild.data, inner.childNodes.length,
          inner.textContent].join();
      '''),
      "'3,textab,1,one!'",
    );
  });

  test('replaceWith keeps a node that is among its replacements', () {
    expect(
      _run('''
        const box = document.getElementById('box');
        const s1 = document.getElementById('s1');
        s1.replaceWith('a', s1, 'b');
        const kept = box.innerHTML;
        document.getElementById('s2').replaceWith(document.createElement('em'));
        result = [kept, box.innerHTML].join(' | ');
      '''),
      "'a<span id=\"s1\">one</span>b<span id=\"s2\">two</span>text | "
      "a<span id=\"s1\">one</span>b<em></em>text'",
    );
  });

  test('namespaced attributes are found by local name', () {
    expect(
      _run('''
        const xlink = 'http://www.w3.org/1999/xlink';
        const box = document.getElementById('box');
        box.setAttributeNS(xlink, 'xlink:href', 'u');
        const found = [box.getAttributeNS(xlink, 'href'), box.hasAttributeNS(xlink, 'href'),
          box.getAttributeNS(null, 'title')];
        box.removeAttributeNS(xlink, 'href');
        result = found.concat(box.hasAttribute('xlink:href')).join();
      '''),
      "'u,true,t,false'",
    );
  });

  test('document and element odds and ends', () {
    expect(
      _run('''
        let bad, space;
        try { document.createElement('a b'); } catch (e) { bad = e.name; }
        try { document.body.classList.add('x y'); } catch (e) { space = e.name; }
        result = [document.ownerDocument, document.body.ownerDocument === document,
          document.getElementById('s1').webkitMatchesSelector('#box > span'),
          document.getElementsByTagNameNS('http://www.w3.org/1999/xhtml', 'span').length,
          document.getElementsByTagNameNS('*', 'b').length,
          document.documentURI === document.URL, bad, space].join();
      '''),
      "',true,true,2,1,true,InvalidCharacterError,InvalidCharacterError'",
    );
  });
}
