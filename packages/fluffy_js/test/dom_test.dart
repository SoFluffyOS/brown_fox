import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const page = '''
<html><head><title>T</title></head><body>
<div id="app" class="a b" data-user-id="7" style="color: red">hello <b id="bold">world</b></div>
<ul id="list"><li>one</li><li class="x">two</li><li>three</li></ul>
<input id="name" value="v"><input id="chk" type="checkbox" checked>
<select id="sel"><option value="a">A</option><option value="b" selected>B</option></select>
<textarea id="ta">text</textarea>
<button id="btn">go</button>
</body></html>
''';

void main() {
  group('queries and properties', () {
    test('getElementById and basic properties', () {
      final dom = DomHarness(page);
      expect(
        dom.run(
          'const e = document.getElementById("app"); result = [e.tagName, e.id, e.className, e.textContent, e.children.length].join("|");',
        ),
        'DIV|app|a b|hello world|1',
      );
      expect(dom.run('result = document.getElementById("missing");'), isNull);
      expect(
        dom.run(
          'result = document.getElementById("app") === document.getElementById("app");',
        ),
        true,
      );
    });

    test('querySelector and querySelectorAll with combinators', () {
      final dom = DomHarness(page);
      expect(
        dom.run('result = document.querySelectorAll("#list li").length;'),
        3,
      );
      expect(
        dom.run('result = document.querySelector("li.x").textContent;'),
        'two',
      );
      expect(
        dom.run(
          'result = document.querySelector("ul > li:last-child").textContent;',
        ),
        'three',
      );
      expect(
        dom.run(
          'result = document.getElementById("list").querySelector("li:nth-child(2)").className;',
        ),
        'x',
      );
      expect(
        dom.run(
          'result = document.querySelector("li").closest("ul").id + document.querySelector("li").matches("ul li");',
        ),
        'listtrue',
      );
      expect(
        dom.run(
          'try { document.querySelector("li["); } catch (e) { result = e.name; }',
        ),
        'SyntaxError',
      );
    });

    test('attributes, classList, dataset and style', () {
      final dom = DomHarness(page);
      expect(
        dom.run(
          'const e = document.getElementById("app"); e.setAttribute("title", "t"); result = e.getAttribute("title") + e.hasAttribute("nope") + e.getAttribute("nope");',
        ),
        'tfalsenull',
      );
      expect(
        dom.run(
          'const e = document.getElementById("app"); e.classList.add("c", "d"); e.classList.remove("a"); e.classList.toggle("b"); e.classList.toggle("z", true); result = e.className + e.classList.contains("c") + e.classList.length;',
        ),
        'c d ztrue3',
      );
      expect(
        dom.run(
          'const e = document.getElementById("app"); e.dataset.fooBar = "1"; result = e.dataset.userId + e.getAttribute("data-foo-bar");',
        ),
        '71',
      );
      expect(
        dom.run(
          'const e = document.getElementById("app"); e.style.backgroundColor = "blue"; e.style.width = "10px"; result = e.getAttribute("style") + "|" + e.style.color;',
        ),
        'color: red; background-color: blue; width: 10px;|red',
      );
      expect(
        dom.run(
          'const e = document.getElementById("app"); e.style.removeProperty("width"); e.style.setProperty("margin-top", "4px"); result = e.style.cssText;',
        ),
        'color: red; background-color: blue; margin-top: 4px;',
      );
    });

    test('form controls', () {
      final dom = DomHarness(page);
      expect(
        dom.run(
          'const i = document.getElementById("name"); i.value = "new"; result = i.value + i.getAttribute("value");',
        ),
        'newv',
      );
      expect(
        dom.run(
          'const c = document.getElementById("chk"); const was = c.checked; c.checked = false; result = was + "" + c.checked + c.hasAttribute("checked");',
        ),
        'truefalsetrue',
      );
      expect(
        dom.run(
          'const s = document.getElementById("sel"); const was = s.value; s.value = "a"; result = was + s.value + s.selectedIndex + s.options.length;',
        ),
        'ba02',
      );
      expect(
        dom.run(
          'const t = document.getElementById("ta"); t.value = "changed"; result = t.value + t.textContent;',
        ),
        'changedtext',
      );
    });
  });

  group('mutation', () {
    test('createElement, appendChild, insertBefore, removeChild', () {
      final dom = DomHarness(page);
      expect(
        dom.run('''
        const list = document.getElementById("list");
        const li = document.createElement("li"); li.textContent = "four"; list.appendChild(li);
        const first = document.createElement("li"); first.textContent = "zero"; list.insertBefore(first, list.firstChild);
        list.removeChild(list.children[2]);
        result = Array.from(list.children).map(e => e.textContent).join();
      '''),
        'zero,one,three,four',
      );
      expect(dom.mutations, greaterThan(0));
    });

    test('innerHTML parses markup and replaces children', () {
      final dom = DomHarness(page);
      expect(
        dom.run(
          'const l = document.getElementById("list"); l.innerHTML = "<li id=n1>a</li><li><b>b</b> c</li>"; result = l.children.length + l.children[1].innerHTML + document.getElementById("n1").textContent;',
        ),
        '2<b>b</b> ca',
      );
      expect(
        dom.run(
          'const d = document.getElementById("app"); result = d.innerHTML;',
        ),
        'hello <b id="bold">world</b>',
      );
      expect(
        dom.run(
          'result = document.getElementById("app").outerHTML.startsWith("<div id=\\"app\\"");',
        ),
        true,
      );
    });

    test('textContent and moving nodes', () {
      final dom = DomHarness(page);
      expect(
        dom.run(
          'const e = document.getElementById("app"); e.textContent = "<x>"; result = e.innerHTML + e.children.length;',
        ),
        '&lt;x&gt;0',
      );
      final other = DomHarness(page);
      expect(
        other.run(
          'const b = document.getElementById("bold"); document.getElementById("list").appendChild(b); result = document.getElementById("app").children.length + "" + document.getElementById("list").lastElementChild.id;',
        ),
        '0bold',
      );
    });

    test('cloneNode copies attributes as parsed and as set by script, and '
        'tells no observer about the copy', () {
      final dom = DomHarness(
        '<div id="src" class="a b" data-x="1" style="color: red">'
        '<span title="t">s</span></div>',
      );
      expect(
        dom.show('''
          const seen = [];
          new MutationObserver((list) => seen.push(list.length))
            .observe(document.body, { attributes: true, subtree: true });
          const source = document.getElementById('src');
          source.setAttribute('data-y', 'set');
          source.className = 'a c';
          const copy = source.cloneNode(true);
          document.body.append(copy);
          copy.id = 'copy';
          result = [
            copy.getAttributeNames().join(' '),
            copy.className, copy.classList.contains('c'),
            copy.dataset.x + copy.dataset.y, copy.style.color,
            copy.firstElementChild.title,
            document.getElementById('copy') === copy,
            document.getElementById('src') === source,
          ].join();
        '''),
        "'id class data-x style data-y,a c,true,1set,red,t,true,true'",
      );
    });

    test('cloneNode, replaceWith, remove, append, prepend, before, after', () {
      final dom = DomHarness(page);
      expect(
        dom.run('''
        const list = document.getElementById("list");
        const clone = list.firstElementChild.cloneNode(true); clone.textContent = "c"; list.append(clone, "txt");
        list.prepend("p"); list.children[0].after(document.createElement("hr")); list.lastElementChild.before("x");
        list.children[1].remove();
        result = list.childNodes.length + ":" + list.children.length;
      '''),
        isA<String>(),
      );
      expect(
        dom.run(
          'const e = document.getElementById("btn"); const n = document.createElement("a"); e.replaceWith(n); result = document.getElementById("btn");',
        ),
        isNull,
      );
    });

    test('insertAdjacentHTML', () {
      final dom = DomHarness(page);
      expect(
        dom.run(
          'const l = document.getElementById("list"); l.insertAdjacentHTML("beforeend", "<li>z</li>"); l.insertAdjacentHTML("afterbegin", "<li>a</li>"); result = Array.from(l.children).map(e => e.textContent).join("");',
        ),
        'aonetwothreez',
      );
    });

    test('a node cannot be inserted into its own descendant', () {
      final dom = DomHarness(page);
      expect(
        dom.run(
          'try { const a = document.getElementById("app"); a.appendChild(document.getElementById("bold").parentNode.parentNode); result = "no"; } catch (e) { result = e.name; }',
        ),
        'HierarchyRequestError',
      );
    });

    test('the document has element children as a parent node', () {
      final dom = DomHarness('<!doctype html>$page');
      expect(
        dom.run(
          'document.firstElementChild.setAttribute("data-theme", "light"); '
          'result = [document.firstElementChild === document.documentElement, '
          'document.lastElementChild.tagName, document.childElementCount, '
          'document.children.length, document.children[0].tagName, '
          'document.documentElement.getAttribute("data-theme")].join("|");',
        ),
        'true|HTML|1|1|HTML|light',
      );
      expect(
        dom.run('result = typeof document.replaceChildren;'),
        'function',
      );
    });

    test('document title, body and fragments', () {
      final dom = DomHarness(page);
      expect(
        dom.run(
          'document.title = "New"; result = document.title + document.body.tagName + document.head.tagName + document.documentElement.tagName;',
        ),
        'NewBODYHEADHTML',
      );
      expect(
        dom.run(
          'const f = document.createDocumentFragment(); f.appendChild(document.createElement("i")); f.appendChild(document.createElement("u")); document.body.appendChild(f); result = document.body.lastElementChild.tagName;',
        ),
        'U',
      );
    });
  });

  group('events', () {
    test('addEventListener, bubbling, stopPropagation and once', () {
      final dom = DomHarness(page);
      dom.run('''
        var log = [];
        document.getElementById("bold").addEventListener("click", e => log.push("b:" + e.target.id));
        document.getElementById("app").addEventListener("click", e => log.push("app"), {once: true});
        document.body.addEventListener("click", e => log.push("body"));
        window.addEventListener("click", e => log.push("win"));
      ''');
      dom.dispatch('click', dom.byId('bold'));
      dom.dispatch('click', dom.byId('bold'));
      expect(
        dom.show('result = log;'),
        "[ 'b:bold', 'app', 'body', 'win', 'b:bold', 'body', 'win' ]",
      );
    });

    test('preventDefault and stopPropagation flags', () {
      final dom = DomHarness(page);
      dom.run(
        'var n = 0; document.getElementById("bold").addEventListener("click", e => { e.stopPropagation(); e.preventDefault(); }); document.body.addEventListener("click", () => n++);',
      );
      dom.dispatch('click', dom.byId('bold'));
      expect(dom.run('result = n;'), 0);
    });

    test('removeEventListener and on* properties', () {
      final dom = DomHarness(page);
      dom.run(
        'var n = 0; const f = () => n++; const b = document.getElementById("btn"); b.addEventListener("click", f); b.removeEventListener("click", f); b.onclick = () => n += 10;',
      );
      dom.dispatch('click', dom.byId('btn'));
      expect(dom.run('result = n;'), 10);
      dom.run('document.getElementById("btn").onclick = null;');
      dom.dispatch('click', dom.byId('btn'));
      expect(dom.run('result = n;'), 10);
    });

    test('dispatchEvent with custom events and details', () {
      final dom = DomHarness(page);
      expect(
        dom.run('''
        var got = null;
        document.getElementById("app").addEventListener("ping", e => got = e.detail.n);
        const r = document.getElementById("app").dispatchEvent(new CustomEvent("ping", {detail: {n: 5}, bubbles: true}));
        result = got + "" + r;
      '''),
        '5true',
      );
    });

    test('inline onclick attributes run with this and event', () {
      final dom = DomHarness(
        '<button id="b" onclick="window.hit = this.id + event.type">x</button>',
      ).load();
      dom.dispatch('click', dom.byId('b'));
      expect(dom.run('result = window.hit;'), 'bclick');
    });

    test('keyboard events carry the key', () {
      final dom = DomHarness(page);
      dom.run(
        'var keys = []; document.addEventListener("keydown", e => keys.push(e.key + e.keyCode));',
      );
      dom.dispatch('keydown', dom.byId('app'), key: 'a');
      dom.dispatch('keydown', dom.byId('app'), key: 'Enter');
      expect(dom.show('result = keys;'), "[ 'a65', 'Enter13' ]");
    });

    test('exceptions in listeners are reported and do not stop others', () {
      final dom = DomHarness(page);
      dom.run(
        'var ok = 0; const b = document.getElementById("btn"); b.addEventListener("click", () => { throw new Error("bad"); }); b.addEventListener("click", () => ok++);',
      );
      dom.dispatch('click', dom.byId('btn'));
      expect(dom.run('result = ok;'), 1);
      expect(dom.reports.single, contains('bad'));
    });
  });

  group('document lifecycle', () {
    test('scripts run in order, then DOMContentLoaded and load', () {
      final dom = DomHarness(
        '<html><body><p id="p">x</p><script>var order = ["a"]; document.addEventListener("DOMContentLoaded", () => order.push("dcl")); window.addEventListener("load", () => order.push("load")); window.onload = () => order.push("onload");</script><script src="b.js"></script><script>order.push("c");</script></body></html>',
        scripts: {'b.js': 'order.push("b");'},
      )..load();
      expect(
        dom.show('result = order;'),
        "[ 'a', 'b', 'c', 'dcl', 'load', 'onload' ]",
      );
    });

    test('script errors are reported and later scripts still run', () {
      final dom = DomHarness(
        '<script>throw new Error("first");</script><script>window.ran = true;</script>',
      )..load();
      expect(dom.reports.first, contains('first'));
      expect(dom.run('result = window.ran;'), true);
    });

    test('dynamically inserted scripts run', () {
      final dom = DomHarness('<html><body></body></html>').load();
      expect(
        dom.run(
          'const s = document.createElement("script"); s.textContent = "window.dyn = 5;"; document.body.appendChild(s); result = window.dyn;',
        ),
        5,
      );
    });

    test('readyState', () {
      final dom = DomHarness(
        '<script>window.during = document.readyState;</script>',
      )..load();
      expect(
        dom.run('result = window.during + document.readyState;'),
        'loadingcomplete',
      );
    });
  });

  group('timers and promises', () {
    test('setTimeout orders by due time and passes arguments', () {
      final dom = DomHarness(page);
      dom.run(
        'var log = []; setTimeout((a, b) => log.push("t100" + a + b), 100, 1, 2); setTimeout(() => log.push("t10"), 10); setTimeout(() => log.push("t0"), 0);',
      );
      expect(dom.runtime.needsFrame, isTrue);
      dom.advance(5);
      dom.advance(200);
      expect(
        dom.show('result = log;'),
        "[ 't0', 't10', 't100' + '12' ]".replaceAll(
          "'t100' + '12'",
          "'t10012'",
        ),
      );
      expect(dom.runtime.needsFrame, isFalse);
    });

    test('setInterval repeats until cleared', () {
      final dom = DomHarness(page);
      dom.run(
        'var n = 0; var id = setInterval(() => { n++; if (n == 3) clearInterval(id); }, 10);',
      );
      for (var i = 0; i < 6; i++) {
        dom.advance(10);
      }
      expect(dom.run('result = n;'), 3);
      expect(dom.runtime.needsFrame, isFalse);
    });

    test('clearTimeout cancels', () {
      final dom = DomHarness(page);
      dom.run(
        'var hit = false; const t = setTimeout(() => hit = true, 10); clearTimeout(t);',
      );
      dom.advance(50);
      expect(dom.run('result = hit;'), false);
    });

    test('requestAnimationFrame runs once per frame with a timestamp', () {
      final dom = DomHarness(page);
      dom.run(
        'var frames = []; function step(t) { frames.push(typeof t); if (frames.length < 3) requestAnimationFrame(step); } requestAnimationFrame(step);',
      );
      dom.advance(16);
      dom.advance(16);
      dom.advance(16);
      expect(dom.show('result = frames;'), "[ 'number', 'number', 'number' ]");
    });

    test('async code with timers resumes on the clock', () {
      final dom = DomHarness(page);
      dom.run('''
        const sleep = ms => new Promise(r => setTimeout(r, ms));
        async function main() { window.step = 1; await sleep(50); window.step = 2; await sleep(50); window.step = 3; }
        main();
      ''');
      expect(dom.run('result = window.step;'), 1);
      dom.advance(60);
      expect(dom.run('result = window.step;'), 2);
      dom.advance(60);
      expect(dom.run('result = window.step;'), 3);
    });

    test('a runaway timer callback is stopped, not hung', () {
      final dom = DomHarness(page);
      dom.run('setTimeout(() => { while (true) {} }, 1);');
      dom.advance(5);
      expect(dom.reports.single, contains('ran too long'));
    });
  });

  group('browser globals', () {
    test('window, navigator, location, storage', () {
      final dom = DomHarness(page);
      expect(
        dom.run(
          'result = [window === globalThis, typeof navigator.userAgent, innerWidth, window.innerHeight, location.protocol].join();',
        ),
        'true,string,800,600,about:',
      );
      expect(
        dom.run(
          'localStorage.setItem("k", "v"); localStorage.n = 5; result = localStorage.getItem("k") + localStorage.n + localStorage.length + localStorage.getItem("zzz");',
        ),
        'v52null',
      );
    });

    test('getComputedStyle and matchMedia', () {
      final dom = DomHarness(
        '<div id="d" style="color: red; display: flex; margin-top: 4px"></div>',
      );
      expect(
        dom.run(
          'const s = getComputedStyle(document.getElementById("d")); result = [s.color, s.display, s.marginTop, s.getPropertyValue("display")].join("|");',
        ),
        'rgb(255, 0, 0)|flex|4px|flex',
      );
      expect(
        dom.run(
          'result = matchMedia("(min-width: 700px)").matches + "" + matchMedia("(min-width: 900px)").matches;',
        ),
        'truefalse',
      );
    });

    test('URL, URLSearchParams, btoa and atob', () {
      final dom = DomHarness(page);
      expect(
        dom.run(
          'const u = new URL("https://a.com:8080/p/q?x=1&y=2#h"); result = [u.hostname, u.port, u.pathname, u.search, u.hash, u.searchParams.get("y")].join("|");',
        ),
        'a.com|8080|/p/q|?x=1&y=2|#h|2',
      );
      expect(
        dom.run(
          'const p = new URLSearchParams({a: "1 2"}); p.append("b", "x"); result = p.toString();',
        ),
        'a=1+2&b=x',
      );
      expect(dom.run('result = atob(btoa("hello"));'), 'hello');
    });

    test('alert, confirm and prompt use the host', () {
      final dom = DomHarness(page);
      dom.run('alert("hi"); result = confirm("ok?") + prompt("name", "d");');
      expect(dom.environment.alerts, ['hi']);
      expect(dom.run('result = confirm("x") + prompt("n", "d");'), 'trued');
    });

    test('fetch rejects without a handler and resolves with one', () async {
      final dom = DomHarness(page);
      dom.run('fetch("x").catch(e => window.err = e.name);');
      expect(dom.run('result = window.err;'), 'TypeError');
      dom.runtime.window.fetchHandler = (url, method, body, headers) async =>
          FetchResponse(status: 200, body: '{"a": 1}', url: url);
      dom.run(
        'window.got = null; fetch("data.json").then(r => r.json()).then(d => window.got = d.a);',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(dom.run('result = window.got;'), 1);
    });

    test('console.log of DOM nodes', () {
      final dom = DomHarness(page);
      dom.run(
        'console.log(document.getElementById("app"), document.body.firstChild);',
      );
      expect(dom.logs.single, startsWith('<div id="app" class="a b">'));
    });

    test('layout reads call the host', () {
      final dom = DomHarness(page);
      expect(
        dom.run(
          'result = document.getElementById("app").getBoundingClientRect().width + document.getElementById("app").offsetHeight;',
        ),
        0,
      );
    });
  });
}
