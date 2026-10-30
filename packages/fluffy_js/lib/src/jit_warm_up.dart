import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_js/src/builtins/realm.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/script_runtime.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';

/// Shows the interpreter loop, once per isolate, the kinds of values pages
/// hand it, before it runs a page.
///
/// A JIT (debug builds and the test runner the benchmarks use) compiles the
/// loop for the value types it has seen so far and recompiles it when a new
/// one arrives; after twelve such deoptimizations it stops inlining in the
/// loop, after sixteen it gives up optimizing it at all, and a long-lived
/// process that runs many pages gets there (a loop four to ten times
/// slower). Running this short script first, while the loop is still
/// unoptimized and collecting types, halves those recompilations. Ahead of
/// time compiled builds never deoptimize and skip it.
///
/// A page's script also hands the loop the objects of the document: nodes
/// of each kind, collections, rects, events and observers, each a class the
/// loop had not met, and each first met a recompilation. With the app's
/// workers the loop is compiled earlier in a load, before most of them have
/// come, and react.dev's reloads pushed it past sixteen: its scripts ran
/// four times slower in most processes with the workers (`timer` callbacks
/// of its analytics script 55 ms against 15). So the warm-up runs a small
/// document's script too, through the DOM a page uses.
abstract final class JitWarmUp {
  static var _done = false;

  /// Runs the warm-up the first time it is called in an isolate, and tells
  /// whether this call ran it to its end.
  static bool run() {
    if (_done || const bool.fromEnvironment('dart.vm.product')) return false;
    _done = true;
    try {
      runDocument();
      return true;
    } on Object {
      // Without a document, the values alone still teach the loop most of
      // what it meets; a warm-up that fails only leaves it as it was.
      final vm = Interpreter()..installBuiltins();
      // Bounded: the script loops over a fixed list of values.
      vm.fuel = 1000000;
      try {
        vm.runScript(_script);
        vm.runMicrotasks();
        return true;
      } on Object {
        return false;
      }
    }
  }

  /// Runs [domScript] in a small parsed document, with its timers, events
  /// and observers, then the value warm-up over the document's objects as
  /// well as the language's, and returns what it reported: nothing, unless
  /// a DOM interface they use has changed.
  static List<String> runDocument() {
    final arena = DocumentArena(AtomTable());
    final parsed = HtmlParser(arena).parse(const StringSourceText(_document));
    final styles = StyleEngine(arena);
    for (final node in parsed.styleNodes) {
      styles.addAuthorSheet(arena.textContent(node));
    }
    styles.resolveAll();
    var now = 0.0;
    final reports = <String>[];
    final runtime = ScriptRuntime(
      arena: arena,
      environment: HeadlessEnvironment(),
      styles: styles,
      clock: () => now,
      baseUrl: 'https://warm.up/page',
    )..onReport = ((message, {required isError}) => reports.add(message));
    try {
      runtime.runDocument(parsed);
      runtime
        ..runScript(domScript, name: 'warm-up')
        ..runScript(_script, name: 'warm-up values');
      for (var step = 1; step <= 4; step++) {
        now = step * 16.0;
        runtime.tick(Duration(milliseconds: now.round()));
      }
    } finally {
      runtime.dispose();
    }
    return reports;
  }

  static const String _document = '''
<!doctype html><html lang="en"><head><title>w</title>
<style>.a { color: red; } #m > li:first-child { margin: 1px; }</style></head>
<body><div id="app" class="a b" data-k="v"><p>text <b>bold</b> <a href="/x?q=1#h">link</a></p>
<ul id="m"><li>1</li><li class="c">2</li></ul>
<form id="f" action="/s"><input name="i" value="v"><input type="checkbox" name="c" checked>
<select name="s"><option value="1">1</option><option selected>2</option></select>
<textarea name="t">t</textarea><button type="submit">b</button></form>
<img src="/i.png" alt="i" width="4" height="4"><table><tr><td>1</td></tr></table>
<svg width="4" height="4"><rect width="2" height="2"></rect></svg>
<template id="tpl"><span>t</span></template><!-- c --></div></body></html>''';

  /// What the document warm-up's script does: the calls a framework makes
  /// while it builds and updates a page. Every call stands in a `try`, so a
  /// missing interface leaves the rest running; [runDocument] reports it.
  static const String domScript = r'''
(function () {
  var log = [];
  function t(f) { try { f(); } catch (e) { log.push(String(e && e.message)); console.error('warm-up: ' + (e && e.message)); } }
  var app = document.getElementById('app');
  t(function () { var all = document.querySelectorAll('div, p, li, a, input, svg, rect, td'); for (var i = 0; i < all.length; i++) { var n = all[i]; log.push(n.tagName, n.nodeType, n.nodeName, n.id, n.className, n.parentNode && n.parentNode.nodeType, n.firstChild, n.nextSibling, n.ownerDocument === document); } });
  t(function () { for (var n = app.firstChild; n; n = n.nextSibling) { log.push(n.nodeType, n.textContent && n.textContent.length, n.childNodes.length); } });
  t(function () { var el = document.createElement('section'); el.setAttribute('role', 'main'); el.id = 'n'; el.className = 'x y'; el.classList.add('z'); el.classList.toggle('y'); el.classList.contains('x'); el.dataset.key = 'v'; el.style.color = 'red'; el.style.setProperty('--v', '1px'); el.textContent = 'hi'; app.appendChild(el); app.insertBefore(document.createTextNode('t'), el); el.appendChild(document.createComment('c')); var f = document.createDocumentFragment(); f.appendChild(document.createElement('span')); el.appendChild(f); el.innerHTML = '<i>a</i><em>b</em>'; log.push(el.outerHTML.length, el.children.length, el.getAttribute('role'), el.hasAttribute('id')); el.cloneNode(true); el.remove(); });
  t(function () { var r = app.getBoundingClientRect(); log.push(r.width, r.top, app.offsetWidth, app.clientHeight, app.scrollTop, getComputedStyle(app).color, window.innerWidth, document.documentElement.scrollHeight); var rs = app.getClientRects(); log.push(rs.length); });
  t(function () { var form = document.getElementById('f'); var els = form.elements; for (var i = 0; i < els.length; i++) { var e = els[i]; log.push(e.name, e.value, e.type, e.checked, e.disabled); } form.querySelector('input').value = 'w'; form.querySelector('select').selectedIndex = 0; new FormData(form); log.push(document.forms.length, document.images.length, document.links.length); });
  t(function () { var seen = 0; function h(e) { seen++; log.push(e.type, e.target === app, e.currentTarget, e.bubbles); e.stopPropagation(); } app.addEventListener('click', h); app.addEventListener('custom', h, {passive: true}); app.dispatchEvent(new MouseEvent('click', {bubbles: true, clientX: 1})); app.dispatchEvent(new CustomEvent('custom', {detail: {a: 1}})); app.dispatchEvent(new Event('x')); app.dispatchEvent(new KeyboardEvent('keydown', {key: 'a'})); document.body.click(); app.removeEventListener('click', h); window.addEventListener('resize', h); log.push(seen); });
  t(function () { var mo = new MutationObserver(function (records) { log.push(records.length); }); mo.observe(app, {childList: true, subtree: true, attributes: true}); app.setAttribute('data-m', '1'); app.appendChild(document.createElement('b')); mo.takeRecords(); new IntersectionObserver(function (es) { log.push(es.length); }, {rootMargin: '10px', threshold: [0, 1]}).observe(app); new ResizeObserver(function (es) { log.push(es.length); }).observe(app); });
  t(function () { setTimeout(function (a) { log.push(a); }, 0, 1); var id = setInterval(function () { clearInterval(id); }, 10); requestAnimationFrame(function (ts) { log.push(ts); }); queueMicrotask(function () { log.push('m'); }); Promise.resolve(1).then(function (v) { return v + 1; }).then(function () {}); (async function () { await null; log.push('a'); })(); });
  t(function () { var u = new URL('/p?a=1&b=2', location.href); u.searchParams.set('c', '3'); log.push(u.href, location.pathname, new URLSearchParams('a=1').get('a'), document.cookie, navigator.userAgent.length, performance.now() >= 0, matchMedia('(min-width: 1px)').matches); localStorage.setItem('k', 'v'); localStorage.getItem('k'); history.replaceState({}, '', '/p'); });
  t(function () { var tpl = document.getElementById('tpl'); var c = document.importNode(tpl.content, true); app.appendChild(c); var ns = document.createElementNS('http://www.w3.org/2000/svg', 'circle'); ns.setAttribute('r', '1'); document.querySelector('svg').appendChild(ns); var list = document.getElementsByTagName('li'); var cls = document.getElementsByClassName('c'); log.push(list.length, cls.length, list[0].matches('li'), list[1].closest('ul').id); Array.prototype.slice.call(list).forEach(function (li) { li.textContent += '!'; }); });
  t(function () { var a = document.querySelector('a'); log.push(a.href, a.pathname, a.getAttribute('href')); var img = document.images[0]; log.push(img.width, img.complete, img.naturalWidth); var cell = document.querySelector('td'); log.push(cell.cellIndex); document.title = 'w'; document.body.style.overflow = 'hidden'; document.activeElement; window.scrollTo(0, 0); });
  t(function () { performance.mark('w'); performance.measure('m', 'w'); performance.getEntriesByType('mark'); new PerformanceObserver(function (l) { log.push(l.getEntries().length); }).observe({entryTypes: ['mark']}); });
  t(function () { new Request('/r'); new Headers({a: '1'}); new AbortController().signal; new TextEncoder().encode('a'); new Blob(['a']); });
  t(function () { var at = app.attributes; for (var i = 0; i < at.length; i++) { log.push(at[i].name, at[i].value); } });
  globalThis.warmExtras = function () {
    var out = [];
    function add(f) { try { out.push(f()); } catch (e) { log.push('x'); } }
    add(function () { return document.body; }); add(function () { return document; }); add(function () { return window; });
    add(function () { return document.querySelectorAll('li'); }); add(function () { return document.getElementsByTagName('li'); });
    add(function () { return document.createTextNode('t'); }); add(function () { return document.createDocumentFragment(); });
    add(function () { return document.forms[0]; }); add(function () { return document.querySelector('input'); }); add(function () { return document.querySelector('svg'); });
    add(function () { return new Event('x'); }); add(function () { return new MouseEvent('click'); }); add(function () { return app.getBoundingClientRect(); });
    add(function () { return app.attributes; }); add(function () { return app.attributes[0]; }); add(function () { return app.style; }); add(function () { return app.classList; }); add(function () { return app.dataset; });
    add(function () { return new URL('https://a.b/c'); }); add(function () { return location; }); add(function () { return localStorage; });
    add(function () { return Math.max; }); add(function () { return Math.max.bind(null); }); add(function () { return console.log; });
    add(function () { class C { constructor() { this.v = 1; } get g() { return this.v; } } return new C(); });
    add(function () { return new Proxy({}, {}); }); add(function () { return (function* () { yield 1; })(); }); add(function () { return Promise.resolve(1); });
    add(function () { return 3n; }); add(function () { return new Float64Array(new ArrayBuffer(16), 0, 2); }); add(function () { return new Int32Array(2); });
    add(function () { return new Set([1]); }); add(function () { return new WeakMap(); }); add(function () { return Symbol('s'); }); add(function () { return new Error('e'); });
    add(function () { return performance.getEntriesByType('mark')[0]; }); add(function () { return 0.1 + 0.2; }); add(function () { return 'a' + 1.5; });
    return out;
  };
  return log.length;
})();
''';

  static const String _script = r'''
var warmGlobal = 0;
(function () {
  var values = [0, 1, -1, 2147483648, 4294967296 * 4096, 1.5, -0, NaN, 'a', '', '10', 'é', '\u2014x', '\ud83d\ude00', true, false, null, undefined,
    {}, [], [1, 2], function () {}, Symbol.iterator, 2n, new Map(), /x/, new Date(0), new Uint8Array(2), Object.create(null)];
  (function () { values.push(arguments); })(1, 2);
  var s = ''; s += 'rope'; values.push(s);
  if (typeof warmExtras === 'function') values.push.apply(values, warmExtras());
  var sink = 0, text = '';
  function each(f) { for (var i = 0; i < values.length; i++) { try { f(values[i], values[(i * 7 + 3) % values.length]); } catch (e) { sink++; } } }
  each(function (a, b) { if (a == b) sink++; if (a === b) sink++; if (a < b) sink++; if (a >= 1) sink++; if (null !== a) sink++; if (typeof a === 'object') sink++; });
  each(function (a, b) { var x = a + b; x = a - 1; x = a * b; x = a / 2; x = a % 3; x = a & b; x = a | 0; x = a << 1; x = a >> 1; x = a >>> 0; x = -a; x = +a; x = !a; x = ~a; x = a ** 2; sink += typeof x === 'number'; });
  each(function (a, b) { var x = a; x++; x--; ++x; text += a; text = text + b; sink += x ? 1 : 0; });
  each(function (a, b) { var o = {p: a, q: b}; o.r = a; o[b] = a; sink += o.p === a; var t = a && a.length; t = a ? a[0] : 0; t = a ? a.x : 0; t = a ? a[1] = b : 0; });
  each(function (a) { if (a !== null && a !== undefined) { for (var k in a) sink++; } if (a && typeof a[Symbol.iterator] === 'function') { for (var v of a) sink++; } });
  each(function (a, b) { sink += a instanceof Object; sink += (typeof b === 'string' && b in {a: 1}); });
  each(function (a) { if (typeof a === 'function') { a(); a.call(null); a.apply(null, [1]); } });

  each(function (a, b) { var r = [a < b, a > b, a <= b, a >= b, a == b, a != b, a === b, a !== b]; sink += r.length; var t = `${a}-${b}`; sink += t.length; });
  each(function (a) { warmGlobal = a; sink += warmGlobal === a; warmGlobal += 1; });
  each(function (a) { if (a !== null && a !== undefined) { var m = a.toString; if (typeof m === 'function') sink += String(a.toString()).length; var l = a.length; sink += l ? 1 : 0; } });
  each(function (a) { var arr = [a, a]; for (var k in arr) sink++; for (var k2 in 'ab') sink++; var e = arr[0]; arr[5] = a; sink += arr.length; var i = 0; while (i < arr.length) { e = arr[i]; i++; } });
  each(function (a, b) { var o = {get x() { return a; }, set x(v) { b = v; }}; o.x = a; sink += o.x === a; var f = o.toString(); });
  class K { constructor(v) { this.v = v; } get g() { return this.v; } set g(x) { this.v = x; } m() { return this.v; } }
  each(function (a) { var k = new K(a); k.g = a; sink += k.g === a; sink += k.m() === a; var arr = [a]; arr.push(a); arr[0] = a; sink += arr.length; });
  each(function (a, b) { switch (a) { case 0: sink++; break; case 1: sink--; break; case 2: break; default: sink += 2; } switch (b) { case 'a': case 'b': case 'c': sink++; } });
  each(function (a, b) { a.w = b; a[0] = b; a['k' + 1] = b; sink += a.w === b; delete a.w; });
  each(function (a, b) { var v = b[a]; v = a[b]; v = a[0]; v = a['length']; sink += v === undefined; });
  each(function (a, b) { var x = a < 2.5; x = a > 0.5; x = a - 0.5; x = a * 1.5; x = a <= b; sink += x ? 1 : 0; });
  each(function (a) { if (typeof a === 'function') { [1].forEach(a); [1].map(a); try { new a(); } catch (e) { sink++; } } });
  [1, 2].forEach(function (x) { sink += x; }); [1, 'a', null].map(String); Object.keys({a: 1}).filter(Boolean);
  each(function (a, b) { var o = {m() { return super.toString === Object.prototype.toString; }, get g() { return a; }}; sink += o.g === a; sink += o.m(); Object.defineProperty(o, 'd', {get: function () { return b; }, configurable: true}); sink += o.d === b; });
  each(function (a) { var x = a <= 1; x = a <= 1.5; x = 1 <= a; x = a < 1; x = a >= 0.5; x = a == 1.5; sink += x ? 1 : 0; });
  class K2 extends K { static s() { return 1; } m() { return super.m(); } get h() { return this.v; } }
  each(function (a) { var k = new K2(a); sink += K2.s() + (k.m() === a) + (k.h === a) + (k.g === a); });
  var arr = [3, 1, 2, 1.5, 'a']; arr.sort(); arr.sort(function (x, y) { return String(x) < String(y) ? -1 : 1; }); arr.filter(Boolean); arr.reduce(function (p, c) { return p + c; }, 0);
  arr.find(function (x) { return x > 1; }); arr.findIndex(function (x) { return x === 2; }); arr.some(Boolean); arr.every(Boolean); arr.flatMap(function (x) { return [x, x]; }); Array.from(arr, String); arr.indexOf(2); arr.includes('a'); arr.slice(1).reverse().join(',');
  /(\d+)-(?:x|y)*[a-z]\b/gi.exec('12-xy a'); 'a,b'.split(/,/); 'aa'.replace(/a/g, function (m) { return m + 1; }); /(?<n>a)\1?/u.exec('aa'); 'x'.match(/[^\s\w]|x/); /^\s*$/.test(' ');
  new BigUint64Array(1); new Float32Array(2); new Uint8ClampedArray(2); new DataView(new ArrayBuffer(8)).getUint32(0); new Uint16Array(new ArrayBuffer(8), 2, 2)[0];
  [3].forEach(Math.abs); [1.5].map(Math.floor); ['a'].map(String.prototype.toUpperCase.call, String.prototype.toUpperCase); Promise.resolve(1).then(Number);
  Math.max.apply(null, [1, 2]); Object.prototype.hasOwnProperty.call({}, 'a'); JSON.parse(JSON.stringify({a: [1, 'b', null]}));
  return sink + text.length;
})();
''';
}
