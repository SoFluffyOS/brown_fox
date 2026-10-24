import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness page([Map<String, String> scripts = const {}]) => DomHarness(
  '<!DOCTYPE html><html lang="en"><head><title>T</title></head><body>'
  '<a id="a" href="x" class="c" data-k="v">link</a><img src="i.png"><form id="f" name="ff"></form>'
  '<svg id="s"><circle r="1"/></svg><div id="d"><p>1</p><p>2</p></div></body></html>',
  scripts: scripts,
  baseUrl: 'https://site.test/p/page.html',
);

void main() {
  group('document properties', () {
    test('doctype, compatMode, charset, domain and visibility', () {
      expect(
        page().show('''
          result = [document.doctype.name, document.doctype.nodeType, document.compatMode,
            document.characterSet, document.contentType, document.domain, document.visibilityState,
            document.hidden, document.referrer === ''].join();
        '''),
        "'html,10,CSS1Compat,UTF-8,text/html,site.test,visible,false,true'",
      );
    });

    test('quirks mode without a doctype', () {
      final dom = DomHarness('<html><body></body></html>');
      dom.load();
      expect(dom.show('result = document.compatMode'), "'BackCompat'");
    });

    test('collections of elements', () {
      expect(
        page().show('''
          result = [document.scripts.length, document.images.length, document.links.length,
            document.forms.length, document.getElementsByName('ff').length,
            document.anchors.length].join();
        '''),
        "'0,1,1,1,1,0'",
      );
    });

    test('importNode clones, adoptNode detaches', () {
      expect(
        page().show('''
          const d = document.getElementById('d');
          const copy = document.importNode(d, true);
          const adopted = document.adoptNode(d);
          result = [copy.children.length, copy.parentNode === null, adopted === d, document.getElementById('d')].join();
        '''),
        "'2,true,true,'",
      );
    });

    test('currentScript is the running script and null afterwards', () {
      final dom = DomHarness(
        '<html><body><script id="one">window.seen = document.currentScript.id;</script></body></html>',
      )..load();
      expect(
        dom.show('result = [window.seen, document.currentScript].join()'),
        "'one,'",
      );
    });

    test('external script elements fire load and error', () {
      final dom = DomHarness(
        '<html><head></head><body></body></html>',
        scripts: {'ok.js': 'window.okRan = 1;'},
      );
      dom.run('''
        globalThis.log = [];
        const good = document.createElement('script');
        good.src = 'ok.js';
        good.onload = () => log.push('good:' + window.okRan);
        good.onerror = () => log.push('good-error');
        document.head.appendChild(good);
        const bad = document.createElement('script');
        bad.src = 'nope.js';
        bad.addEventListener('error', () => log.push('bad-error'));
        bad.onload = () => log.push('bad-load');
        document.head.appendChild(bad);
        log.push('sync');
      ''');
      dom.advance(10);
      expect(dom.show('result = log.join()'), "'sync,good:1,bad-error'");
    });
  });

  group('node members', () {
    test('attributes behave like a NamedNodeMap of Attr', () {
      expect(
        page().show('''
          const a = document.getElementById('a');
          const names = [...a.attributes].map(x => x.name + '=' + x.value).join('&');
          const id = a.attributes.id;
          id.value = 'renamed';
          result = [a.attributes.length, names, a.attributes[0].name, a.attributes.getNamedItem('class').value,
            id.ownerElement === a, a.getAttribute('id'), a.attributes instanceof NamedNodeMap, id instanceof Attr].join('|');
        '''),
        "'4|id=a&href=x&class=c&data-k=v|id|c|true|renamed|true|true'",
      );
    });

    test('Attr nodes can be created, set and removed', () {
      expect(
        page().show('''
          const a = document.getElementById('a');
          const attr = document.createAttribute('title');
          attr.value = 'hello';
          a.setAttributeNode(attr);
          const got = a.getAttributeNode('title');
          const removed = a.removeAttributeNode(got);
          result = [a.hasAttribute('title'), removed.value, attr.ownerElement === a].join();
        '''),
        "'false,hello,true'",
      );
    });

    test('getRootNode, isEqualNode, baseURI', () {
      expect(
        page().show('''
          const p = document.querySelector('#d p');
          const detached = document.createElement('div');
          const inner = document.createElement('span'); detached.appendChild(inner);
          const x = document.createElement('p'); x.textContent = '1';
          result = [p.getRootNode() === document, inner.getRootNode() === detached,
            p.isEqualNode(x), p.isEqualNode(document.querySelectorAll('#d p')[1]), p.baseURI].join();
        '''),
        "'true,true,true,false,https://site.test/p/page.html'",
      );
    });

    test('svg elements keep lower case names and the svg namespace', () {
      expect(
        page().show('''
          const s = document.getElementById('s');
          result = [s.tagName, s.nodeName, s.namespaceURI, document.getElementById('d').tagName,
            document.getElementById('d').namespaceURI].join();
        '''),
        "'svg,svg,http://www.w3.org/2000/svg,DIV,http://www.w3.org/1999/xhtml'",
      );
    });

    test('ARIA and other reflected properties', () {
      expect(
        page().show('''
          const d = document.getElementById('d');
          d.ariaLabel = 'name'; d.ariaHidden = 'true'; d.inert = true; d.slot = 'x'; d.inputMode = 'numeric';
          result = [d.getAttribute('aria-label'), d.getAttribute('aria-hidden'), d.hasAttribute('inert'),
            d.getAttribute('slot'), d.inputMode, d.ariaExpanded, d.isContentEditable].join();
        '''),
        "'name,true,true,x,numeric,,false'",
      );
    });
  });
}
