import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const page = '''
<html><head><title>T</title></head><body>
<a id="link" href="/docs/page.html?x=1#top">link</a>
<a id="rel" href="other.html">rel</a>
<a id="abs" href="https://example.org:8080/a/b?q=2#h">abs</a>
<img id="img" src="pic.png">
<div id="d"></div>
<svg id="s" width="10" height="10"><circle id="c" r="3"></circle></svg>
<template id="t"><p class="in">inside</p></template>
</body></html>
''';

DomHarness dom() =>
    DomHarness(page, baseUrl: 'https://site.test/base/index.html');

void main() {
  group('element classes', () {
    test('each tag has its own prototype chain', () {
      final harness = dom();
      expect(
        harness.run('''
          const a = document.getElementById("link");
          result = [
            a instanceof HTMLAnchorElement, a instanceof HTMLElement,
            a instanceof Element, a instanceof Node,
            a instanceof HTMLDivElement,
            document.getElementById("d") instanceof HTMLDivElement,
            document.getElementById("img") instanceof HTMLImageElement,
            a.constructor === HTMLAnchorElement,
          ].join();
        '''),
        'true,true,true,true,false,true,true,true',
      );
    });

    test('svg elements are SVGElement and not HTMLElement', () {
      final harness = dom();
      expect(
        harness.run('''
          const s = document.getElementById("s"), c = document.getElementById("c");
          result = [
            s instanceof SVGElement, s instanceof SVGSVGElement,
            s instanceof HTMLElement, c instanceof SVGGraphicsElement,
            c instanceof SVGCircleElement, c instanceof Element,
          ].join();
        '''),
        'true,true,false,true,true,true',
      );
    });

    test('anchor href resolves and exposes its parts', () {
      final harness = dom();
      expect(
        harness.run('''
          const a = document.getElementById("link");
          result = [a.href, a.protocol, a.host, a.hostname, a.port,
            a.pathname, a.search, a.hash, a.origin].join(" ");
        '''),
        'https://site.test/docs/page.html?x=1#top https: site.test site.test  '
        '/docs/page.html ?x=1 #top https://site.test',
      );
      expect(
        harness.run('result = document.getElementById("rel").href'),
        'https://site.test/base/other.html',
      );
      expect(
        harness.run('''
          const a = document.getElementById("abs");
          result = [a.host, a.port, a.pathname, a.origin].join(" ");
        '''),
        'example.org:8080 8080 /a/b https://example.org:8080',
      );
      expect(
        harness.run('''
          const a = document.getElementById("rel");
          result = a.getAttribute("href");
        '''),
        'other.html',
      );
    });

    test('anchor parts can be assigned', () {
      final harness = dom();
      expect(
        harness.run('''
          const a = document.getElementById("link");
          a.pathname = "/new"; a.search = "?y=2"; a.hash = "#z"; a.protocol = "http:";
          result = a.href;
        '''),
        'http://site.test/new?y=2#z',
      );
      expect(
        harness.run('''
          const a = document.createElement("a");
          a.href = "https://x.test/p";
          a.port = "81";
          result = a.href + " " + String(a);
        '''),
        'https://x.test:81/p https://x.test:81/p',
      );
    });

    test('image src reads absolute and writes as given', () {
      final harness = dom();
      expect(
        harness.run('''
          const i = document.getElementById("img");
          const before = i.src;
          i.src = "x/y.png";
          result = [before, i.src, i.getAttribute("src")].join(" ");
        '''),
        'https://site.test/base/pic.png https://site.test/base/x/y.png x/y.png',
      );
    });

    test('Image constructor builds an HTMLImageElement', () {
      final harness = dom();
      expect(
        harness.run('''
          const i = new Image(3, 4);
          result = [i instanceof HTMLImageElement, i.tagName].join();
        '''),
        'true,IMG',
      );
    });

    test('template content holds the markup apart from the document', () {
      final harness = dom();
      expect(
        harness.run('''
          const t = document.getElementById("t");
          const c = t.content;
          const copy = c.cloneNode(true);
          document.getElementById("d").appendChild(copy);
          result = [t.children.length, c.children.length,
            document.querySelectorAll(".in").length].join();
        '''),
        '0,1,1',
      );
      expect(
        harness.run('''
          const t = document.createElement("template");
          t.innerHTML = "<span>a</span><span>b</span>";
          result = [t.content.childNodes.length, t.innerHTML].join("|");
        '''),
        '2|<span>a</span><span>b</span>',
      );
    });

    test('createHTMLDocument makes an independent document', () {
      final harness = dom();
      expect(
        harness.run('''
          const doc = document.implementation.createHTMLDocument("Hi");
          doc.body.innerHTML = '<p id="inner">x</p>';
          result = [doc.title, doc.body.children.length, !!doc.getElementById("inner"),
            document.getElementById("inner"), doc.documentElement.tagName,
            doc.nodeType].join();
        '''),
        'Hi,1,true,,HTML,9',
      );
    });

    test('ids in a detached document do not hide the page ids', () {
      final harness = dom();
      expect(
        harness.run('''
          const doc = document.implementation.createHTMLDocument("");
          doc.body.innerHTML = '<div id="d">other</div>';
          result = document.getElementById("d").textContent === "" ;
        '''),
        true,
      );
    });

    test('DOMParser parses html into a separate document', () {
      final harness = dom();
      expect(
        harness.run('''
          const doc = new DOMParser().parseFromString(
            "<!doctype html><html><head><title>P</title></head><body><b>bold</b></body></html>",
            "text/html");
          result = [doc.title, doc.body.textContent, doc.querySelectorAll("b").length,
            document.querySelectorAll("b").length].join();
        '''),
        'P,bold,1,0',
      );
    });

    test('DOMParser keeps the case of XML names', () {
      final harness = dom();
      expect(
        harness.run('''
          const d = new DOMParser().parseFromString(
            '<?xml version="1.0"?><Root><b X="1"/><c:d xmlns:c="u">&lt;t&#33;</c:d></Root>',
            'application/xml');
          const r = d.documentElement;
          result = [r.nodeName, r.tagName, r.firstChild.nodeName,
            r.firstChild.getAttribute('X'), r.firstChild.getAttribute('x'),
            r.firstChild.attributes[0].name, r.lastChild.nodeName,
            r.lastChild.textContent, d.querySelector('b') === r.firstChild,
            d.getElementsByTagName('Root').length].join();
        '''),
        'Root,Root,b,1,,X,c:d,<t!,true,1',
      );
    });

    test('createComment makes a comment, not text', () {
      final harness = dom();
      expect(
        harness.run('''
          const c = document.createComment("note");
          result = [c.nodeType, c.data].join();
        '''),
        '8,note',
      );
    });

    test('URL setters and statics', () {
      final harness = dom();
      expect(
        harness.run('''
          const u = new URL("https://a.test/x?y=1#h");
          u.pathname = "/z"; u.search = "?k=v"; u.hash = ""; u.port = "444";
          result = [u.href, URL.canParse("nope"), URL.canParse("http://q.test"),
            u.origin].join(" ");
        '''),
        'https://a.test:444/z?k=v false true https://a.test:444',
      );
    });
  });
}
