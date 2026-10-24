// Micro and macro benchmarks of the VM and the DOM bridge.
// Usage: dart run tool/vm_bench.dart [substring-filter] [--rounds=N]
import 'dart:io';

import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_js/testing/js_harness.dart';

const _page =
    '<html><body><div id="root"><ul id="list"></ul></div></body></html>';

final _cases = <(String, String, bool)>[
  // name, source, needsDom
  (
    'global.prop.get',
    '''
    var o = {a: 1, b: 2, c: 3, d: 4};
    var s = 0;
    for (var i = 0; i < 1000000; i++) { s += o.a + o.b + o.c + o.d; }
    result = s;''',
    false,
  ),
  (
    'prop.get',
    '''
    var o = {a: 1, b: 2, c: 3, d: 4};
    var s = 0;
    for (var i = 0; i < 1000000; i++) { s += o.a + o.b + o.c + o.d; }
    result = s;''',
    false,
  ),
  (
    'prop.set',
    '''
    var o = {a: 1, b: 2, c: 3, d: 4};
    for (var i = 0; i < 1000000; i++) { o.a = i; o.b = i; o.c = i; o.d = i; }
    result = o.d;''',
    false,
  ),
  (
    'prop.proto',
    '''
    function P() { this.x = 1; }
    P.prototype.get = function () { return this.x; };
    var p = new P(), s = 0;
    for (var i = 0; i < 1000000; i++) { s += p.get(); }
    result = s;''',
    false,
  ),
  (
    'call.fn',
    '''
    function add(a, b) { return a + b; }
    var s = 0;
    for (var i = 0; i < 1000000; i++) { s = add(s, i); }
    result = s;''',
    false,
  ),
  (
    'call.method.this',
    '''
    var o = { n: 0, inc() { this.n++; return this; } };
    for (var i = 0; i < 1000000; i++) { o.inc(); }
    result = o.n;''',
    false,
  ),
  (
    'call.closure',
    '''
    function counter() { var c = 0; return () => ++c; }
    var f = counter(), s = 0;
    for (var i = 0; i < 1000000; i++) { s = f(); }
    result = s;''',
    false,
  ),
  (
    'closure.make',
    '''
    var s = 0;
    for (var i = 0; i < 300000; i++) { var f = () => i; s += f(); }
    result = s;''',
    false,
  ),
  (
    'fib(27)',
    '''
    function fib(n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }
    result = fib(27);''',
    false,
  ),
  (
    'array.push/index',
    '''
    var a = [];
    for (var i = 0; i < 500000; i++) a.push(i);
    var s = 0;
    for (var i = 0; i < a.length; i++) s += a[i];
    result = s;''',
    false,
  ),
  (
    'array.for-of',
    '''
    var a = []; for (var i = 0; i < 300000; i++) a.push(i);
    var s = 0;
    for (var k = 0; k < 3; k++) for (const v of a) s += v;
    result = s;''',
    false,
  ),
  (
    'array.forEach',
    '''
    var a = []; for (var i = 0; i < 300000; i++) a.push(i);
    var s = 0;
    for (var k = 0; k < 3; k++) a.forEach(v => { s += v; });
    result = s;''',
    false,
  ),
  (
    'array.map/filter/reduce',
    '''
    var a = []; for (var i = 0; i < 200000; i++) a.push(i);
    var s = 0;
    for (var k = 0; k < 3; k++)
      s += a.map(v => v * 2).filter(v => v % 3 == 0).reduce((x, y) => x + y, 0);
    result = s;''',
    false,
  ),
  (
    'string.ops',
    '''
    var s = 0, text = 'the quick brown fox jumps over the lazy dog';
    for (var i = 0; i < 100000; i++) {
      var parts = text.split(' ');
      s += parts.join('-').length + text.slice(4, 9).length + text.indexOf('lazy');
      s += text.replace('fox', 'cat').length;
    }
    result = s;''',
    false,
  ),
  (
    'string.template',
    '''
    var s = 0;
    for (var i = 0; i < 300000; i++) { s += `item-\${i}-\${i * 2}`.length; }
    result = s;''',
    false,
  ),
  (
    'string.concat',
    '''
    var out = '';
    for (var i = 0; i < 200000; i++) { out += 'x' + i; }
    result = out.length;''',
    false,
  ),
  (
    'alloc.literal',
    '''
    var s = 0;
    for (var i = 0; i < 300000; i++) { var o = {x: i, y: i + 1, z: 3}; s += o.x + o.z; }
    result = s;''',
    false,
  ),
  (
    'alloc.array',
    '''
    var s = 0;
    for (var i = 0; i < 300000; i++) { var a = [i, i + 1, 3]; s += a[0] + a[2]; }
    result = s;''',
    false,
  ),
  (
    'alloc.class',
    '''
    class Pt { constructor(x, y) { this.x = x; this.y = y; } len() { return this.x + this.y; } }
    var s = 0;
    for (var i = 0; i < 300000; i++) { var p = new Pt(i, 2); s += p.len(); }
    result = s;''',
    false,
  ),
  (
    'class.extends',
    '''
    class A { constructor(x) { this.x = x; } get() { return this.x; } }
    class B extends A { constructor(x) { super(x); this.y = 1; } get() { return super.get() + this.y; } }
    var s = 0;
    for (var i = 0; i < 150000; i++) { s += new B(i).get(); }
    result = s;''',
    false,
  ),
  (
    'try/catch',
    '''
    var s = 0;
    for (var i = 0; i < 300000; i++) {
      try { s += i; } catch (e) { s = 0; }
    }
    for (var i = 0; i < 30000; i++) {
      try { throw new Error('x'); } catch (e) { s += 1; }
    }
    result = s;''',
    false,
  ),
  (
    'spread/destructure',
    '''
    var s = 0;
    function sum(a, b, c) { return a + b + c; }
    for (var i = 0; i < 150000; i++) {
      var arr = [i, 2, 3];
      var [a, b, c] = arr;
      var {x, y} = {x: a, y: b};
      var more = [...arr, 4];
      var obj = {...{p: 1, q: 2}, r: 3};
      s += sum(...arr) + x + y + more.length + obj.r;
    }
    result = s;''',
    false,
  ),
  (
    'map/set',
    '''
    var m = new Map(), st = new Set();
    for (var i = 0; i < 200000; i++) { m.set('k' + i, i); st.add(i); }
    var s = 0;
    for (var i = 0; i < 200000; i++) { s += m.get('k' + i); if (st.has(i)) s++; }
    for (const [k, v] of m) s += v;
    result = s;''',
    false,
  ),
  (
    'json',
    '''
    var big = [];
    for (var i = 0; i < 12000; i++) big.push({id: i, name: 'item' + i, tags: ['a', 'b'], nested: {v: i * 1.5, ok: true}});
    var text = JSON.stringify(big);
    var back = JSON.parse(text);
    result = text.length + back.length;''',
    false,
  ),
  (
    'regex.exec',
    '''
    var re = /(\\d+)-(\\w+)/g, text = 'abc 123-foo def 456-bar ghi 789-baz '.repeat(2000), s = 0, m;
    while ((m = re.exec(text)) !== null) { s += m[1].length + m[2].length; }
    result = s;''',
    false,
  ),
  (
    'math',
    '''
    var s = 0;
    for (var i = 1; i < 500000; i++) { s += Math.sqrt(i) + Math.floor(i / 3) + Math.max(i, 5) + Math.abs(-i) % 7; }
    result = s;''',
    false,
  ),
  (
    'float.math',
    '''
    var s = 0.5;
    for (var i = 1; i < 1000000; i++) { s = s * 1.0000001 + i / 3 - 0.25; }
    result = s;''',
    false,
  ),
  (
    'object.keys/entries',
    '''
    var o = {}; for (var i = 0; i < 50; i++) o['k' + i] = i;
    var s = 0;
    for (var i = 0; i < 6000; i++) { s += Object.keys(o).length; for (const [k, v] of Object.entries(o)) s += v; }
    result = s;''',
    false,
  ),
  (
    'for-in',
    '''
    var o = {}; for (var i = 0; i < 50; i++) o['k' + i] = i;
    var s = 0;
    for (var i = 0; i < 6000; i++) { for (var k in o) s += o[k]; }
    result = s;''',
    false,
  ),
  (
    'dom.create/append 10k',
    '''
    var list = document.getElementById('list');
    for (var i = 0; i < 10000; i++) {
      var li = document.createElement('li');
      li.className = 'row';
      li.textContent = 'row ' + i;
      list.appendChild(li);
    }
    result = list.children.length;''',
    true,
  ),
  (
    'dom.innerHTML 10k',
    '''
    var list = document.getElementById('list');
    var html = '';
    for (var i = 0; i < 10000; i++) html += '<li class="row" data-i="' + i + '">row ' + i + '</li>';
    list.innerHTML = html;
    result = list.children.length;''',
    true,
  ),
  (
    'dom.qsa',
    '''
    var list = document.getElementById('list');
    var html = '';
    for (var i = 0; i < 5000; i++) html += '<li class="row r' + (i % 10) + '" data-i="' + i + '">row</li>';
    list.innerHTML = html;
    var s = 0;
    for (var k = 0; k < 40; k++) {
      s += document.querySelectorAll('li.r3').length + document.querySelectorAll('#list > li[data-i="42"]').length;
      s += document.getElementsByClassName('r4').length + document.getElementsByTagName('li').length;
    }
    result = s;''',
    true,
  ),
  (
    'dom.classList',
    '''
    var el = document.getElementById('root'), s = 0;
    for (var i = 0; i < 100000; i++) {
      el.classList.toggle('active'); el.classList.add('x'); s += el.classList.contains('x') ? 1 : 0; el.classList.remove('x');
    }
    result = s;''',
    true,
  ),
  (
    'dom.attrs',
    '''
    var el = document.getElementById('root'), s = 0;
    for (var i = 0; i < 150000; i++) {
      el.setAttribute('data-n', i); s += el.getAttribute('data-n').length; el.id = 'root';
    }
    result = s;''',
    true,
  ),
  (
    'dom.style',
    '''
    var el = document.getElementById('root');
    for (var i = 0; i < 100000; i++) { el.style.width = (i % 100) + 'px'; el.style.color = i % 2 ? 'red' : 'blue'; el.style.display = 'block'; }
    result = el.style.width;''',
    true,
  ),
  (
    'dom.events 1000',
    '''
    var el = document.getElementById('root'), n = 0;
    for (var i = 0; i < 1000; i++) el.addEventListener('click', function () { n++; });
    for (var k = 0; k < 100; k++) el.dispatchEvent(new Event('click'));
    result = n;''',
    true,
  ),
  (
    'dom.rect',
    '''
    var list = document.getElementById('list'), s = 0;
    for (var i = 0; i < 2000; i++) {
      var li = document.createElement('li'); li.textContent = 'r' + i; list.appendChild(li);
      s += li.getBoundingClientRect().height + li.offsetWidth;
    }
    result = s;''',
    true,
  ),
  (
    'dom.walk',
    '''
    var list = document.getElementById('list');
    var html = ''; for (var i = 0; i < 5000; i++) html += '<li><b>x</b><i>y</i></li>';
    list.innerHTML = html;
    var s = 0;
    for (var k = 0; k < 10; k++) {
      for (var n = list.firstElementChild; n; n = n.nextElementSibling) { s += n.children.length + n.tagName.length; }
      for (const ch of list.children) s += ch.childNodes.length;
    }
    result = s;''',
    true,
  ),
];

void main(List<String> args) {
  final filters = [
    for (final arg in args)
      if (!arg.startsWith('--')) arg,
  ];
  var rounds = 3;
  for (final arg in args) {
    if (arg.startsWith('--rounds=')) rounds = int.parse(arg.substring(9));
  }
  for (final arg in args) {
    if (!arg.startsWith('--emit=')) continue;
    final dir = Directory(arg.substring(7))..createSync(recursive: true);
    for (final (name, source, needsDom) in _cases) {
      final file = name.replaceAll(RegExp('[^a-zA-Z0-9]+'), '_');
      File(
        '${dir.path}/${needsDom ? 'dom_' : ''}$file.js',
      ).writeAsStringSync(source);
    }
    return;
  }
  final memory = args.contains('--memory');
  if (memory) {
    _memory();
    return;
  }
  for (final (name, source, needsDom) in _cases) {
    if (filters.isNotEmpty && !filters.any(name.contains)) continue;
    var best = double.infinity;
    Object? value;
    for (var round = 0; round < rounds + 1; round++) {
      final stop = Stopwatch();
      if (needsDom) {
        final dom = DomHarness(_page);
        dom.vm.fuel = 1 << 60;
        stop.start();
        value = dom.run(source);
      } else {
        final js = JsHarness();
        js.vm.fuel = 1 << 60;
        // Library code keeps its variables in functions, not as globals.
        final wrapped = switch (name.startsWith('global.')) {
          true => source,
          false => '(function () {\n$source\n})();',
        };
        stop.start();
        value = js.run(wrapped);
      }
      stop.stop();
      final ms = stop.elapsedMicroseconds / 1000;
      if (round > 0 && ms < best) best = ms;
    }
    stdout.writeln(
      '${name.padRight(26)} ${best.toStringAsFixed(1).padLeft(9)} ms   ($value)',
    );
  }
}

void _memory() {
  final js = JsHarness();
  js.vm.fuel = 1 << 60;
  Object? measure(String label, String factory) {
    js.run('''
      globalThis.keep = [];
      globalThis.mk = function () { return $factory; };
    ''');
    return label;
  }

  stdout.writeln(
    'see tool/vm_bench.dart --memory (uses ProcessInfo.currentRss)',
  );
  for (final (label, factory) in [
    ('plain object {a,b,c}', '{a: 1, b: 2, c: 3}'),
    ('empty object', '{}'),
    ('array [1,2,3]', '[1, 2, 3]'),
    ('closure', '() => 1'),
    (
      'class instance',
      'new (class P { constructor() { this.x = 1; this.y = 2; } })()',
    ),
  ]) {
    measure(label, factory);
    js.run('globalThis.keep.length = 0;');
    final before = _heap();
    js.run('for (var i = 0; i < 200000; i++) keep.push(mk());');
    final after = _heap();
    stdout.writeln(
      '${label.padRight(24)} ${((after - before) / 200000).toStringAsFixed(0)} bytes',
    );
  }
}

int _heap() {
  // Two full-ish collections settle the numbers before reading the RSS.
  final junk = List<List<int>>.generate(200, (_) => List<int>.filled(50000, 0));
  junk.clear();
  return ProcessInfo.currentRss;
}
