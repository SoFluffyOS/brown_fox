import 'package:fluffy_html/testing/testing.dart';
import 'package:test/test.dart';

/// Misnested markup in the style of html5lib's tree-construction tests,
/// each with the body Chrome's parser builds from it. Adjacent text nodes
/// are compared joined, as Chrome joins them.
const _cases = <(String, String)>[
  ('<a><p></a></p>', 'body(a()p(a()))'),
  ('<a>1<p>2</a>3</p>', 'body(a("1")p(a("2")"3"))'),
  ('<a>1<button>2</a>3</button>', 'body(a("1")button(a("2")"3"))'),
  ('<a>1<b>2</a>3</b>', 'body(a("1"b("2"))b("3"))'),
  (
    '<a>1<div>2<div>3</a>4</div>5</div>',
    'body(a("1")div(a("2")div(a("3")"4")"5"))',
  ),
  ('<table><a>1<p>2</a>3</p>', 'body(a("1")p(a("2")"3")table())'),
  ('<b><b><a><p></a>', 'body(b(b(a()p(a()))))'),
  ('<b><a><b><p></a>', 'body(b(a(b())b(p(a()))))'),
  ('<a><b><b><p></a>', 'body(a(b(b()))b(b(p(a()))))'),
  (
    '<p>1<s id="A">2<b id="B">3</p>4</s>5</b>',
    'body(p("1"s#A("2"b#B("3")))s#A(b#B("4"))b#B("5"))',
  ),
  (
    '<table><a>1<td>2</td>3</table>',
    'body(a("1")a("3")table(tbody(tr(td("2")))))',
  ),
  ('<table>A<td>B</td>C</table>', 'body("AC"table(tbody(tr(td("B")))))'),
  (
    '<div><a><b><div><div><div><div><div><div><div><div><div><div></a>',
    'body(div(a(b())b(div(a()div(a()div(a()div(a()div(a()div(a()div(a()div(a(div(div())))))))))))))',
  ),
  (
    '<div><a><b><u><i><code><div></a>',
    'body(div(a(b(u(i(code()))))u(i(code(div(a()))))))',
  ),
  ('<b><b><b><b>x</b></b></b></b>y', 'body(b(b(b(b("x"))))"y")'),
  ('<p><b><b><b><b><p>x', 'body(p(b(b(b(b()))))p(b(b(b("x")))))'),
  ('<p><b><i><u></p> <p>X', 'body(p(b(i(u())))b(i(u(" "p("X")))))'),
  (
    '<b><p>Bold </b> Not bold</p> Also not bold.',
    'body(b()p(b("Bold ")" Not bold")" Also not bold.")',
  ),
  (
    '<a href="blah">aba<table><a href="foo">br<tr><td></td></tr>x</table>aoe',
    'body(a("aba"a("br")a("x")table(tbody(tr(td()))))a("aoe"))',
  ),
  (
    '<a href="blah">aba<table><tr><td><a href="foo">br</td></tr>x</table>aoe',
    'body(a("abax"table(tbody(tr(td(a("br")))))"aoe"))',
  ),
  (
    '<table><a href="blah">aba<tr><td><a href="foo">br</td></tr>x</table>aoe',
    'body(a("aba")a("x")table(tbody(tr(td(a("br")))))a("aoe"))',
  ),
  (
    '<a href=a>aa<marquee>aa<a href=b>bb</marquee>aa',
    'body(a("aa"marquee("aa"a("bb"))"aa"))',
  ),
  ('<b>1<i>2<p>3</b>4', 'body(b("1"i("2"))i(p(b("3")"4")))'),
  ('<a>1<b>2<a>3</a>4</b>5', 'body(a("1"b("2"))b(a("3")"4")"5")'),
  ('<a href=1><em>x<a href=2>y</a>z</em></a>', 'body(a(em("x"))em(a("y")"z"))'),
  (
    '<a><strong><em>t<a>u</a></em></strong></a>',
    'body(a(strong(em("t")))strong(em(a("u"))))',
  ),
  (
    '<font><p>hello<b>cruel</font>world',
    'body(font()p(font("hello"b("cruel"))b("world")))',
  ),
  ('<b>Test</i>Test', 'body(b("TestTest"))'),
  ('<b>A<cite>B<div>C', 'body(b("A"cite("B"div("C"))))'),
  ('<i>A<b>B<p></i>C</b>D', 'body(i("A"b("B"))b()p(b(i()"C")"D"))'),
  ('<div><b><i>x</div>y', 'body(div(b(i("x")))b(i("y")))'),
  ('<b><table><td><i></table>', 'body(b(table(tbody(tr(td(i()))))))'),
  ('<b><table><td></b><i></table>X', 'body(b(table(tbody(tr(td(i()))))"X"))'),
  ('<p><b>x</p>y', 'body(p(b("x"))b("y"))'),
  ('<nobr>a<nobr>b', 'body(nobr("a")nobr("b"))'),
  (
    '<p><b class=x><b class=x><b class=x><b class=x></p>x',
    'body(p(b.x(b.x(b.x(b.x()))))b.x(b.x(b.x("x"))))',
  ),
  (
    '<p><b class=x><b class=y><b class=x><b class=x><b class=x></p>x',
    'body(p(b.x(b.y(b.x(b.x(b.x())))))b.y(b.x(b.x(b.x("x")))))',
  ),
  (
    '<a><div><style></style><address><a>',
    'body(a()div(a(style())address(a()a())))',
  ),
  ('<ul><li><b>a<li>b</ul>', 'body(ul(li(b("a"))li(b("b"))))'),
  (
    '<table><tr><td><a>x</td><td>y</table>z',
    'body(table(tbody(tr(td(a("x"))td("y"))))"z")',
  ),
  ('<a>one<a>two</a>three', 'body(a("one")a("two")"three")'),
  (
    '<nav><a><img><div><a><p>t</p></a></div></nav>',
    'body(nav(a(img())div(a()a(p("t")))))',
  ),
  (
    '<a><span>s<div>b<p>p<a>in</a></p></div></span></a>e',
    'body(a(span("s"))div(a("b")p(a("p")a("in")))"e")',
  ),
  ('<ul><li><a>1<li><a>2</ul>', 'body(ul(li(a("1"))li(a("2"))))'),
  (
    '<a id=x><i>i<a id=y>j</a>k</i>l</a>m',
    'body(a#x(i("i"))i(a#y("j")"k")"lm")',
  ),
  ('<b>x<p>y</b>z</p>w', 'body(b("x")p(b("y")"z")"w")'),
  ('<em><div>a</em>b</div>c', 'body(em()div(em("a")"b")"c")'),
  ('<span><b>a</span>b</b>c', 'body(span(b("a"))b("b")"c")'),
  ('<b><span>a</b>b</span>c', 'body(b(span("a"))"bc")'),
  (
    '<i><table><tr><td>x</td></tr></table>y</i>',
    'body(i(table(tbody(tr(td("x"))))"y"))',
  ),
  (
    '<a><table><tr><td>x</td></tr></table><a>y',
    'body(a(table(tbody(tr(td("x")))))a("y"))',
  ),
  ('<b>a<h1>b</b>c</h1>d', 'body(b("a")h1(b("b")"c")"d")'),
  ('<u><li>a<li>b</u>c', 'body(u(li("a"))li(u("b")"c"))'),
  ('<a><a><a>x', 'body(a()a()a("x"))'),
  ('<s><s><s><s>x</s>y', 'body(s(s(s(s("x")"y"))))'),
  ('<a href=a><b><a href=b>c</a></b></a>d', 'body(a(b())b(a("c"))"d")'),
  ('<b><object><i>x</object>y</b>z', 'body(b(object(i("x"))"y")"z")'),
  ('<i><marquee>a</i>b</marquee>c', 'body(i(marquee("ab")"c"))'),
  (
    '<table><tr><td><b>x</td><td>y</table>z',
    'body(table(tbody(tr(td(b("x"))td("y"))))"z")',
  ),
  (
    '<b><table><tr><td>x</b>y</td></tr></table>z',
    'body(b(table(tbody(tr(td("xy"))))"z"))',
  ),
  (
    '<b>a<table><tr><td>b</td></tr></table>c</b>d',
    'body(b("a"table(tbody(tr(td("b"))))"c")"d")',
  ),
  ('<b><select><option>a</b>b</select>c', 'body(b(select(option("ab"))"c"))'),
  ('<b><template><i>x</template>y</b>', 'body(b(template(i("x"))"y"))'),
  (
    '<em>a<svg><text>t</text></svg>b</em>c',
    'body(em("a"svg(text("t"))"b")"c")',
  ),
  ('<p><em>a</p><svg><circle/></svg>', 'body(p(em("a"))em(svg(circle())))'),
  ('<b>a</p>b', 'body(b("a"p()"b"))'),
  ('<a href=x><div><a href=y>t</a></div></a>', 'body(a()div(a()a("t")))'),
  ('<a><p>a<a>b</p>c</a>', 'body(a()p(a("a")a("b"))a("c"))'),
  ('<b><button>a</b>b</button>c', 'body(b()button(b("a")"b")"c")'),
  ('<b>1<p>2<i>3</b>4</i>5</p>6', 'body(b("1")p(b("2"i("3"))i("4")"5")"6")'),
  ('<code><pre>a</code>b</pre>c', 'body(code()pre(code("a")"b")"c")'),
  ('<font color=red><div>a</font>b</div>c', 'body(font()div(font("a")"b")"c")'),
  ('<b><ol><li>a</b><li>b</ol>c', 'body(b()ol(b()li(b("a"))li("b"))"c")'),
  (
    '<strong>a<br>b<div>c</strong>d</div>',
    'body(strong("a"br()"b")div(strong("c")"d"))',
  ),
  ('<u>  <div>x</u>  </div>  y', 'body(u("  ")div(u("x")"  ")"  y")'),
  ('<i>a<h2>b</i></h2>c', 'body(i("a")h2(i("b"))"c")'),
  (
    '<b>a<div>b<div>c</b>d</div>e</div>f',
    'body(b("a")div(b("b")div(b("c")"d")"e")"f")',
  ),
  ('<span><a>x<p>y</span>z</a>w', 'body(span(a("x")p(a("yz")"w")))'),
  (
    '<s>a<table><tr><td>b</s>c</td></tr></table>d',
    'body(s("a"table(tbody(tr(td("bc"))))"d"))',
  ),
  ('<tt><dl><dt>a</tt><dd>b</dl>c', 'body(tt()dl(tt()dt(tt("a"))dd("b"))"c")'),
  (
    '<big><blockquote>a</big>b</blockquote>c',
    'body(big()blockquote(big("a")"b")"c")',
  ),
  (
    '<b>x<table>y<tr><td>z</table>w',
    'body(b("xy"table(tbody(tr(td("z"))))"w"))',
  ),
  (
    '<i>A<table><caption>B</i>C</caption></table>D',
    'body(i("A"table(caption("BC"))"D"))',
  ),
  (
    '<b id=1><b id=2><b id=3><b id=4><div>x</b></b></b></b>y',
    'body(b#1(b#2(b#3(b#4())))div(b#1(b#2(b#3(b#4("x"))))"y"))',
  ),
  ('<a>x<form><a>y</form>z', 'body(a("x")form(a()a("yz")))'),
  (
    '<nobr>a<div><nobr>b</div>c',
    'body(nobr("a")div(nobr()nobr("b"))nobr("c"))',
  ),
  ('<p><a>a<p>b<a>c', 'body(p(a("a"))p(a("b")a("c")))'),
  ('<span><div>x</span>y</div>z', 'body(span(div("xy")"z"))'),
  ('<div><form></div>x</form>y', 'body(div(form())"xy")'),
  ('<label><p>a</label>b</p>c', 'body(label(p("ab")"c"))'),
  (
    '<select><option><b>x</option>y</select>',
    'body(select(option(b("x"))b("y")))',
  ),
  ('<my-el><div>a</my-el>b</div>c', 'body(my-el(div("ab")"c"))'),
  ('<svg><g><text>t</g>u</svg>v', 'body(svg(g(text("t"))"u")"v")'),
  ('<form><div>a</form>b</div>c', 'body(form(div("ab"))"c")'),
  ('<p><span>a</p>b</span>c', 'body(p(span("a"))"bc")'),
  ('<ul><li><span>a</ul>b</span>', 'body(ul(li(span("a")))"b")'),
  ('<dl><dt><em>a<dd>b</em>c</dl>', 'body(dl(dt(em("a"))dd(em("b")"c")))'),
  ('<h1><a>a<h2>b</a>c</h2>', 'body(h1(a("a")h2(a("b")"c")))'),
  ('<b><p><i>a</b>b</i>c</p>d', 'body(b()p(b(i("a"))i("b")"c")"d")'),
  (
    '<a><table><tr><td><a>x</table>y',
    'body(a(table(tbody(tr(td(a("x")))))"y"))',
  ),
  ('<i>a<p>b<i>c<p>d', 'body(i("a"p("b"i("c"))p(i("d"))))'),
  (
    '<table><colgroup><col span=2><col></colgroup><tr><td>a</table>',
    'body(table(colgroup(col()col())tbody(tr(td("a")))))',
  ),
  (
    '<table><colgroup><col><tr><td>a</table>',
    'body(table(colgroup(col())tbody(tr(td("a")))))',
  ),
  (
    '<table><col><col><tr><td>a</table>',
    'body(table(colgroup(col()col())tbody(tr(td("a")))))',
  ),
];

void main() {
  group('tree construction as Chrome builds it', () {
    for (final (markup, body) in _cases) {
      test(markup, () {
        expect(dumpBody(markup).replaceAll('""', ''), body);
      });
    }
  });
}
