import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_html/testing/testing.dart';
import 'package:test/test.dart';

void main() {
  sourceEndTests();
  group('skeleton', () {
    test('wraps loose content in html, head and body', () {
      final (arena, result) = parseHtml('<div>hi</div>');
      expect(
        dump(arena, result.root),
        '#document(html(head()body(div("hi"))))',
      );
    });

    test('keeps an explicit document and moves head content to head', () {
      final (arena, result) = parseHtml(
        '<!DOCTYPE html><html><head><title>T</title><style>p{}</style></head>'
        '<body class="x"><p>a</p></body></html>',
      );
      expect(
        dump(arena, result.root),
        '#document(<!doctype>html(head(title("T")style("p{}"))body.x(p("a"))))',
      );
      expect(result.styleNodes.length, 1);
    });

    test('puts text-only input in the body', () {
      expect(dumpBody('hello'), 'body("hello")');
    });

    test('head tags without html still land in head', () {
      final (arena, result) = parseHtml('<title>x</title><p>y');
      expect(
        dump(arena, result.root),
        '#document(html(head(title("x"))body(p("y"))))',
      );
    });

    test('a duplicate body merges instead of nesting', () {
      expect(
        dumpBody('<body><p>a</p><body class="late"><p>b</p>'),
        'body.late(p("a")p("b"))',
      );
    });

    test('content after </body> stays in the body', () {
      expect(dumpBody('<body><p>a</p></body><p>b</p>'), 'body(p("a")p("b"))');
    });
  });

  group('elements and attributes', () {
    test('parses quoted, unquoted and bare attributes', () {
      final (arena, _) = parseHtml(
        '<input id=a class="b c" disabled data-x=\'1\' value=x>',
      );
      final input = arena
          .descendants(0)
          .firstWhere(
            (node) => arena.tagAtom[node] == Atoms.input,
          );
      expect(arena.attribute(input, Atoms.idAttr), 'a');
      expect(arena.attribute(input, Atoms.classAttr), 'b c');
      expect(arena.hasAttribute(input, Atoms.disabled), isTrue);
      expect(arena.attribute(input, Atoms.disabled), '');
      expect(arena.attribute(input, arena.atoms.intern('data-x')), '1');
      expect(arena.attribute(input, Atoms.valueAttr), 'x');
    });

    test('lowercases tag and attribute names', () {
      expect(
        dumpBody('<DIV ID="A"><SPAN>x</SPAN></DIV>'),
        'body(div#A(span("x")))',
      );
    });

    test('void elements do not swallow siblings', () {
      expect(
        dumpBody('<p>a<br>b<img src=x>c</p>'),
        'body(p("a"br()"b"img()"c"))',
      );
    });

    test('self-closing syntax closes non-void elements', () {
      expect(dumpBody('<div/><span>x</span>'), 'body(div()span("x"))');
    });

    test('decodes entities lazily in text and attributes', () {
      expect(
        dumpBody('<p title="a&amp;b">1 &lt; 2 &amp; 3</p>'),
        'body(p("1 < 2 & 3"))',
      );
      final (arena, _) = parseHtml('<p title="a&amp;b">x</p>');
      final p = arena
          .descendants(0)
          .firstWhere((n) => arena.tagAtom[n] == Atoms.p);
      expect(arena.attribute(p, arena.atoms.intern('title')), 'a&b');
    });

    test('an attribute value may contain > inside quotes', () {
      expect(dumpBody('<div title="a>b">x</div>'), 'body(div("x"))');
    });
  });

  group('implied end tags', () {
    test('p is closed by block elements', () {
      expect(dumpBody('<p>a<div>b</div>'), 'body(p("a")div("b"))');
      expect(dumpBody('<p>a<p>b'), 'body(p("a")p("b"))');
    });

    test('an end p with no p open makes an empty p, as the tree builder '
        'does', () {
      expect(dumpBody('<p>a<div>b</div></p>'), 'body(p("a")div("b")p())');
      expect(dumpBody('<div>a</p>b</div>'), 'body(div("a"p()"b"))');
      expect(dumpBody('a</p>b'), 'body("a"p()"b")');
    });

    test('li closes the previous li, even through inline elements, whose '
        'formatting goes on in the next', () {
      expect(dumpBody('<ul><li>a<li>b</ul>'), 'body(ul(li("a")li("b")))');
      expect(
        dumpBody('<ul><li><b>a<li>b</ul>'),
        'body(ul(li(b("a"))li(b("b"))))',
      );
    });

    test('an li closes no li past a template or another special element', () {
      expect(
        dumpBody('<ul><li>a<template><li>b</template></ul>'),
        dumpBody('<ul><li>a<template><li>b</li></template></li></ul>'),
      );
      expect(
        dumpBody('<ul><li><section><li>b</section></ul>'),
        'body(ul(li(section(li("b")))))',
      );
      expect(
        dumpBody('<ul><li><div><li>b</div></ul>'),
        'body(ul(li(div())li("b")))',
      );
    });

    test('nested lists keep their own items', () {
      expect(
        dumpBody('<ul><li>a<ul><li>b</ul><li>c</ul>'),
        'body(ul(li("a"ul(li("b")))li("c")))',
      );
    });

    test('table cells and rows close each other', () {
      expect(
        dumpBody('<table><tr><td>a<td>b<tr><td>c</table>'),
        'body(table(tbody(tr(td("a")td("b"))tr(td("c")))))',
      );
    });

    test(
      'rows and cells straight in a table get the body and row they imply',
      () {
        expect(
          dumpBody('<table><td>a</table><p>b'),
          'body(table(tbody(tr(td("a"))))p("b"))',
        );
        expect(
          dumpBody('<table><tbody><td>a</table>'),
          'body(table(tbody(tr(td("a")))))',
        );
        expect(
          dumpBody('<table><thead><tr><th>h<tbody><tr><td>a</table>'),
          'body(table(thead(tr(th("h")))tbody(tr(td("a")))))',
        );
        expect(
          dumpBody('<table><tr><td>a</tr><tbody><tr><td>b</table>'),
          'body(table(tbody(tr(td("a")))tbody(tr(td("b")))))',
        );
        expect(
          dumpBody('<table><caption>c</caption><tr><td>a</td></tr></table>'),
          'body(table(caption("c")tbody(tr(td("a")))))',
        );
      },
    );

    test('content not allowed in a table is fostered out before it', () {
      expect(
        dumpBody('<table><tr><td>a</td></tr><div>x<b>y</b></div></table>'),
        'body(div("x"b("y"))table(tbody(tr(td("a")))))',
      );
      expect(
        dumpBody('<p>q</p><table>t<tr><td>a</table>'),
        'body(p("q")"t"table(tbody(tr(td("a")))))',
      );
      expect(
        dumpBody('<table><tr><td><div>in</div></td></tr></table>'),
        'body(table(tbody(tr(td(div("in"))))))',
      );
    });

    test('a link opened in an open link closes it, a block between them '
        'moving out with a copy of the link, as the adoption agency does', () {
      expect(
        dumpBody('<a>one<a>two</a>three'),
        'body(a("one")a("two")"three")',
      );
      expect(
        dumpBody('<nav><a><img><div><a><p>t</p></a></div></nav>'),
        'body(nav(a(img())div(a()a(p("t")))))',
      );
      expect(
        dumpBody('<a><span>s<div>b<p>p<a>in</a></p></div></span></a>e'),
        'body(a(span("s"))div(a("b")p(a("p")a("in")))"e")',
      );
      expect(
        dumpBody('<ul><li><a>1<li><a>2</ul>'),
        'body(ul(li(a("1"))li(a("2"))))',
      );
    });

    test('a table started outside a cell closes the open table', () {
      expect(
        dumpBody('<table><tr><table><tr><td>a</td></tr></table></tr></table>b'),
        'body(table(tbody(tr()))table(tbody(tr(td("a"))))"b")',
      );
      expect(
        dumpBody('<table><tr><td><table><tr><td>a</table></table>'),
        'body(table(tbody(tr(td(table(tbody(tr(td("a")))))))))',
      );
    });

    test('optgroups keep their options and close each other', () {
      expect(
        dumpBody(
          '<select><option>a<optgroup label=g><option>b<option>c'
          '<optgroup><option>d</optgroup><option>e</select>',
        ),
        'body(select(option("a")optgroup(option("b")option("c"))'
        'optgroup(option("d"))option("e")))',
      );
    });

    test('stray end tags are ignored', () {
      expect(dumpBody('<div>a</span></div>b'), 'body(div("a")"b")');
    });

    test('an end tag closes intermediate open elements, and the formatting '
        'among them opens again for the text after it', () {
      expect(dumpBody('<div><b><i>x</div>y'), 'body(div(b(i("x")))b(i("y")))');
      expect(dumpBody('<div><span>x</div>y'), 'body(div(span("x"))"y")');
    });

    test('an end tag does not cross a table cell', () {
      expect(
        dumpBody('<div><table><tr><td>x</div>y</td></tr></table></div>'),
        'body(div(table(tbody(tr(td("x""y"))))))',
      );
    });
  });

  group('raw text, comments and markup', () {
    test('script and style content is not parsed as tags', () {
      final (arena, result) = parseHtml(
        '<script>if (a < b && c > d) { x = "</p>" }</script><style>a > b {}</style>',
      );
      expect(result.scriptNodes.length, 1);
      expect(result.styleNodes.length, 1);
      final script = result.scriptNodes.first;
      expect(arena.textContent(script), 'if (a < b && c > d) { x = "</p>" }');
      expect(arena.textContent(result.styleNodes.first), 'a > b {}');
    });

    test('script end tag matches case-insensitively', () {
      final (arena, result) = parseHtml(
        '<SCRIPT>var a = 1;</ScRiPt><p>after</p>',
      );
      expect(arena.textContent(result.scriptNodes.first), 'var a = 1;');
      expect(
        dumpBody('<p>x</p><SCRIPT>1</SCRIPT><p>after</p>'),
        'body(p("x")script("1")p("after"))',
      );
    });

    test('textarea and title keep entities but not tags', () {
      expect(
        dumpBody('<textarea><b>&amp;</b></textarea>'),
        'body(textarea("<b>&</b>"))',
      );
    });

    test('noscript is raw text, as scripts run: its style is no sheet', () {
      final (arena, result) = parseHtml(
        '<noscript><style>#a{display:none}</style><img src="x.png">'
        '</noscript><div id="a">x</div>',
      );
      expect(
        dump(arena, result.root),
        '#document(html(head()body(noscript("<style>#a{display:none}</style>'
        '<img src="x.png">")div#a("x"))))',
      );
      expect(result.styleNodes, isEmpty);
    });

    test('comments are kept and doctype is recorded', () {
      expect(dumpBody('<div><!-- hi -->x</div>'), 'body(div(<!-- hi -->"x"))');
    });

    test('bogus comments keep their data', () {
      expect(
        dumpBody('<p><?lit\$1\$>x<?lit\$1\$></p>'),
        'body(p(<!--?lit\$1\$-->"x"<!--?lit\$1\$-->))',
      );
      expect(dumpBody('a<!>b'), 'body("a"<!---->"b")');
      expect(dumpBody('a<!x y>b'), 'body("a"<!--x y-->"b")');
      expect(
        dumpBody('<p><![CDATA[x]]>y</p>'),
        'body(p(<!--[CDATA[x]]-->"y"))',
      );
    });

    test('abrupt and bang-ended comments', () {
      expect(dumpBody('a<!-->b'), 'body("a"<!---->"b")');
      expect(dumpBody('a<!--->b'), 'body("a"<!---->"b")');
      expect(dumpBody('a<!-- x --!>b'), 'body("a"<!-- x -->"b")');
      expect(dumpBody('a<!-- x -- y -->b'), 'body("a"<!-- x -- y -->"b")');
    });

    test('a lone < is text', () {
      expect(dumpBody('<p>1 < 2 and 3 <4</p>'), 'body(p("1 < 2 and 3 <4"))');
    });

    test('unterminated input does not throw', () {
      for (final html in [
        '<div',
        '<div class="x',
        '<!-- never closed',
        '<script>never closed',
        '</',
        '<',
        '<!',
        '<div attr=',
      ]) {
        expect(() => parseHtml(html), returnsNormally, reason: html);
      }
    });

    test('link and script elements are reported in order', () {
      final (arena, result) = parseHtml(
        '<link rel="stylesheet" href="a.css"><script src="a.js"></script><script>1</script>',
      );
      expect(result.linkNodes.length, 1);
      expect(result.scriptNodes.length, 2);
      expect(arena.attribute(result.linkNodes.first, Atoms.hrefAttr), 'a.css');
      expect(arena.attribute(result.scriptNodes.first, Atoms.srcAttr), 'a.js');
    });
  });

  group('arena invariants', () {
    test('subtree sizes and source spans are consistent', () {
      const html =
          '<!DOCTYPE html><html><head><title>t</title></head><body>'
          '<div id="a"><p>one</p><p>two <b>x</b></p></div><ul><li>a<li>b</ul>'
          '</body></html>';
      final (arena, result) = parseHtml(html, capacity: 4);
      expect(arena.isLinear, isTrue);
      expect(arena.subtreeSize[result.root], arena.length);
      for (var node = 0; node < arena.length; node++) {
        var counted = 1;
        for (
          var child = arena.firstChildIdx[node];
          child != -1;
          child = arena.nextSiblingIdx[child]
        ) {
          counted += arena.subtreeSize[child];
        }
        expect(arena.subtreeSize[node], counted, reason: 'node $node');
        final parent = arena.parentIdx[node];
        if (parent != -1) expect(parent < node, isTrue);
      }
      final bodyText = arena
          .descendants(result.root)
          .where(
            (node) => arena.tagAtom[node] == Atoms.text,
          );
      for (final text in bodyText) {
        final start = arena.sourceStart[text];
        expect(
          html.substring(start, start + arena.sourceLength[text]),
          arena.rawText(text),
        );
      }
    });

    test('text nodes point at their source without copying', () {
      const html = '<p>hello</p>';
      final (arena, _) = parseHtml(html);
      final text = arena
          .descendants(0)
          .firstWhere((n) => arena.tagAtom[n] == Atoms.text);
      expect(arena.sourceStart[text], 3);
      expect(arena.sourceLength[text], 5);
      expect(arena.textOverrides, isEmpty);
    });

    test('reparsing after reset reuses the arena', () {
      final arena = DocumentArena(AtomTable());
      final parser = HtmlParser(arena);
      parser.parse(const StringSourceText('<p>a</p>'));
      final first = arena.length;
      arena.reset();
      parser.parse(const StringSourceText('<p>a</p>'));
      expect(arena.length, first);
    });
  });
}

void sourceEndTests() {
  group('source ends', () {
    test('elements end after their closing tag', () {
      const html = '<div id="a"><p>one</p><span>two</span></div>tail';
      final (arena, result) = parseHtml(html);
      final div = arena
          .descendants(result.root)
          .firstWhere((n) => arena.tagAtom[n] == Atoms.div);
      expect(
        html.substring(arena.sourceStart[div], arena.sourceEnd[div]),
        '<div id="a"><p>one</p><span>two</span></div>',
      );
      final p = arena
          .descendants(result.root)
          .firstWhere((n) => arena.tagAtom[n] == Atoms.p);
      expect(
        html.substring(arena.sourceStart[p], arena.sourceEnd[p]),
        '<p>one</p>',
      );
    });

    test(
      'void elements end after the tag and implied ends stop at the next tag',
      () {
        const html = '<ul><li>a<li>b</ul><br>';
        final (arena, result) = parseHtml(html);
        final items = arena
            .descendants(result.root)
            .where((n) => arena.tagAtom[n] == Atoms.li)
            .toList();
        expect(
          html.substring(
            arena.sourceStart[items[0]],
            arena.sourceEnd[items[0]],
          ),
          '<li>a',
        );
        expect(
          html.substring(
            arena.sourceStart[items[1]],
            arena.sourceEnd[items[1]],
          ),
          '<li>b',
        );
        final br = arena
            .descendants(result.root)
            .firstWhere((n) => arena.tagAtom[n] == Atoms.br);
        expect(
          html.substring(arena.sourceStart[br], arena.sourceEnd[br]),
          '<br>',
        );
      },
    );
  });
}
