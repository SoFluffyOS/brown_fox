import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness page() => DomHarness('''
<html><body>
<div id="root"><ul id="list"><li class="a">one</li><li class="b"><span>two</span></li><li>three</li></ul>
<p id="p1">text</p><p id="p2" class="note"><em>x</em></p><section id="s"></section></div>
<input id="i1" required placeholder="p"><input id="i2" value="v" readonly><input id="i3" type="text">
<a id="lnk" href="/x">l</a>
</body></html>
''');

String eval(String source) => page().show(source);

void main() {
  group('scoped selectors', () {
    test(':scope in querySelectorAll, matches and closest', () {
      expect(
        eval('''
          const list = document.getElementById('list');
          result = [list.querySelectorAll(':scope > li').length, list.querySelectorAll(':scope li span').length, list.querySelectorAll(':scope > span').length,
            list.matches(':scope'), list.matches(':scope > li'), document.querySelectorAll(':scope li').length,
            list.querySelector('li.b').closest(':scope') === list.querySelector('li.b')].join();
        '''),
        "'3,1,0,true,false,3,true'",
      );
    });

    test('queries work inside detached trees', () {
      expect(
        eval('''
          const ul = document.createElement('ul'); ul.innerHTML = '<li>a</li><li class="x">b</li>';
          const frag = document.createDocumentFragment(); frag.appendChild(ul);
          result = [ul.querySelectorAll('li').length, ul.querySelectorAll(':scope > li').length, frag.querySelectorAll('li.x').length, ul.querySelector('.x').matches('ul > li')].join();
        '''),
        "'2,2,1,true'",
      );
    });
  });

  group(':has and friends', () {
    test(':has with descendants and children', () {
      expect(
        eval('''
          const q = s => [...document.querySelectorAll(s)].map(e => e.id || e.tagName).join(',');
          result = [q('li:has(span)'), q('ul:has(> li.a)'), q('p:has(em)'), q('div:has(section, aside)'), q('li:has(.nope)'), q(':is(p, li):has(> em, > span)')].join('|');
        '''),
        "'LI|list|p2|root||LI,p2'",
      );
    });

    test(':has with sibling combinators and :not', () {
      expect(
        eval('''
          const q = s => [...document.querySelectorAll(s)].map(e => e.id || e.tagName).join(',');
          result = [q('p:has(+ p)'), q('p:has(~ section)'), q('li:not(:has(span))'), q('li:has(+ li.b)')].join('|');
        '''),
        "'p1|p1,p2|LI,LI|LI'",
      );
    });

    test('form and misc pseudo-classes', () {
      expect(
        eval('''
          const q = s => [...document.querySelectorAll(s)].map(e => e.id || e.tagName).join(',');
          result = [q('input:required'), q('input:optional'), q('input:read-only'), q('input:read-write'), q('input:placeholder-shown'),
            q(':any-link'), q('a:visited'), q('li:defined'), q('p:where(.note)')].join('|');
        '''),
        "'i1|i2,i3|i2|i1,i3|i1|lnk||LI,LI,LI|p2'",
      );
    });
  });

  group('style rules with :has', () {
    test('computed style follows :has and updates after mutations', () {
      final dom = DomHarness(
        '''
<html><head><style>.card { color: black } .card:has(img) { color: red } .card:has(> b.flag) { color: blue }</style></head>
<body><div class="card" id="a"><p>x</p></div><div class="card" id="b"><img></div></body></html>''',
      );
      expect(
        dom.show('''
          const c = id => getComputedStyle(document.getElementById(id)).color;
          result = [c('a'), c('b')].join('|');
        '''),
        "'rgb(0, 0, 0)|rgb(255, 0, 0)'",
      );
      dom.run(
        "document.getElementById('a').innerHTML = '<b class=\"flag\">y</b>';",
      );
      dom.styles.resolveDirty();
      expect(
        dom.show(
          "result = getComputedStyle(document.getElementById('a')).color",
        ),
        "'rgb(0, 0, 255)'",
      );
    });
  });
}
