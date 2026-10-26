import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

/// Runs [source] and returns the global `result` as text.
String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('reads at one site', () {
    test('follow the receiver through shape changes', () {
      expect(
        run('''
          function get(o) { return o.x; }
          const out = [];
          out.push(get({x: 1}), get({x: 2}), get({y: 0, x: 3}));
          const d = {x: 4}; get(d); delete d.x; out.push(get(d));
          d.x = 5; out.push(get(d));
          out.push(get({}), get(Object.create({x: 6})));
          result = out.join();'''),
        '1,2,3,,5,,6',
      );
    });

    test('see a method replaced on the prototype in place', () {
      expect(
        run('''
          class A { m() { return 'a'; } }
          const a = new A();
          function call(o) { return o.m(); }
          const out = [call(a), call(a)];
          A.prototype.m = function () { return 'b'; };
          out.push(call(a));
          a.m = function () { return 'own'; };
          out.push(call(a));
          delete a.m;
          out.push(call(a));
          result = out.join();'''),
        'a,a,b,own,b',
      );
    });

    test('notice a property added on a closer prototype', () {
      expect(
        run('''
          const base = {v: 'base'};
          const mid = Object.create(base);
          const leaf = Object.create(mid);
          function read(o) { return o.v; }
          const out = [read(leaf), read(leaf)];
          mid.v = 'mid';
          out.push(read(leaf));
          delete mid.v;
          out.push(read(leaf));
          Object.setPrototypeOf(leaf, {v: 'swapped'});
          out.push(read(leaf));
          result = out.join();'''),
        'base,base,mid,base,swapped',
      );
    });

    test('run a getter installed over a cached data property', () {
      expect(
        run('''
          const proto = {n: 1};
          const o = Object.create(proto);
          function read(x) { return x.n; }
          const out = [read(o), read(o)];
          Object.defineProperty(proto, 'n', {get() { return 'got'; }, configurable: true});
          out.push(read(o));
          result = out.join();'''),
        '1,1,got',
      );
    });

    test('keep this for getters found on prototypes', () {
      expect(
        run('''
          class T { get twice() { return this.v * 2; } constructor(v) { this.v = v; } }
          function read(t) { return t.twice; }
          result = [read(new T(1)), read(new T(2)), read(new T(3))].join();'''),
        '2,4,6',
      );
    });

    test('answer length for arrays, strings and look-alikes', () {
      expect(
        run('''
          function len(x) { return x.length; }
          const out = [len([1, 2, 3]), len('abcd'), len({length: 9}), len(new Uint8Array(5))];
          out.push(len(function (a, b) {}), len([]), len(Object.create({length: 7})));
          const a = [1]; a.length = 4; out.push(len(a));
          result = out.join();'''),
        '3,4,9,5,2,0,7,4',
      );
    });

    test('function name, length and prototype stay special', () {
      expect(
        run('''
          function f(a, b) {}
          function get(o, k) { return o.name + ':' + o.length + ':' + typeof o.prototype; }
          const out = [get(f), get(f), get({name: 'n', length: 1, prototype: {}})];
          class B {}
          out.push(get(B));
          result = out.join('|');'''),
        'f:2:object|f:2:object|n:1:object|B:0:object',
      );
    });

    test('static members through a class chain', () {
      expect(
        run('''
          class A { static who() { return 'A'; } static get tag() { return 't' + this.name; } }
          class B extends A {}
          class C extends B { static who() { return 'C'; } }
          function w(k) { return k.who() + k.tag; }
          const out = [w(B), w(C), w(B), w(A)];
          A.who = function () { return 'A2'; };
          out.push(w(B), w(C));
          result = out.join();'''),
        'AtB,CtC,AtB,AtA,A2tB,CtC',
      );
    });

    test('polymorphic sites stay correct', () {
      expect(
        run('''
          function read(o) { return o.k; }
          const shapes = [{k: 1}, {a: 0, k: 2}, {a: 0, b: 0, k: 3}, Object.create({k: 4}), [], 'str', 5];
          let sum = '';
          for (let round = 0; round < 40; round++)
            for (const s of shapes) sum = read(s) === undefined ? sum : read(s);
          result = shapes.map(read).join();'''),
        '1,2,3,4,,,',
      );
    });

    test('dom accessors follow elements of different tags', () {
      expect(
        run('''
          function mk(tag) { return {tag, get label() { return this.tag + '!'; }}; }
          function read(o) { return o.label; }
          result = [mk('a'), mk('b'), mk('c'), mk('a')].map(read).join();'''),
        'a!,b!,c!,a!',
      );
    });
  });

  group('writes at one site', () {
    test('add, overwrite and redefine', () {
      expect(
        run('''
          function put(o, v) { o.x = v; return o; }
          const a = put({}, 1), b = put({}, 2), c = put({}, 3);
          put(a, 10);
          const f = Object.freeze({x: 5});
          put(f, 6);
          const out = [a.x, b.x, c.x, f.x, Object.keys(put({y: 1}, 2)).join('')];
          result = out.join();'''),
        '10,2,3,5,yx',
      );
    });

    test('respect a setter added to the prototype after caching', () {
      expect(
        run('''
          function Foo() {}
          function init(o, v) { o.val = v; }
          const seen = [];
          init(new Foo(), 1); init(new Foo(), 2);
          Object.defineProperty(Foo.prototype, 'val', {set(v) { seen.push('set' + v); }, configurable: true});
          const x = new Foo();
          init(x, 3);
          result = [seen.join(), Object.keys(x).length].join('|');'''),
        'set3|0',
      );
    });

    test('respect a read-only property on the prototype', () {
      expect(
        run('''
          'use strict';
          const proto = {};
          function Foo() {}
          Foo.prototype = proto;
          function init(o, v) { o.q = v; }
          init(new Foo(), 1);
          Object.defineProperty(proto, 'q', {value: 'ro', writable: false});
          let threw = false;
          const x = new Foo();
          try { init(x, 2); } catch (e) { threw = true; }
          globalThis.result = [threw, x.q].join();'''),
        'true,ro',
      );
    });

    test('respect preventExtensions and freeze after caching', () {
      expect(
        run('''
          function put(o) { o.z = 1; return Object.keys(o).length; }
          const out = [put({}), put({})];
          const closed = Object.preventExtensions({});
          out.push(put(closed));
          const frozen = Object.freeze({});
          out.push(put(frozen));
          const o = {z: 0};
          put(o);
          Object.defineProperty(o, 'z', {writable: false});
          o.z = 9;
          out.push(o.z);
          result = out.join();'''),
        '1,1,0,0,1',
      );
    });

    test('writes to arrays keep indices and length special', () {
      expect(
        run('''
          function set(o, k, v) { o.length = v; }
          const a = [1, 2, 3];
          set(a, 'length', 1);
          const plain = {};
          set(plain, 'length', 5);
          result = [a.length, plain.length, a.join()].join('|');'''),
        '1|5|1',
      );
    });

    test('object literal definitions with duplicates and accessors', () {
      expect(
        run(
          '''
          const mk = (i) => ({a: i, b: 2, a2: 3, get g() { return this.a; }, ['c' + i]: 5, a: i + 1});
          const x = mk(1), y = mk(2);
          result = [x.a, x.g, y.a, y.g, x.c1, y.c2, Object.keys(x).join()].join('|');''',
        ),
        '2|2|3|3|5|5|a,b,a2,g,c1',
      );
    });

    test('a write that grows the slot list keeps earlier values', () {
      expect(
        run('''
          function build(n) { const o = {}; for (let i = 0; i < n; i++) o['p' + i] = i; return o; }
          function fill(o) { o.a = 1; o.b = 2; o.c = 3; o.d = 4; o.e = 5; o.f = 6; o.g = 7; o.h = 8; o.i = 9; return o; }
          const out = [];
          for (let r = 0; r < 3; r++) { const o = fill({}); out.push(Object.values(o).join('')); }
          result = out.join(',') + ':' + Object.keys(build(40)).length;'''),
        '123456789,123456789,123456789:40',
      );
    });
  });

  group('compound updates', () {
    test('increments and appends through caches', () {
      expect(
        run('''
          const o = {n: 0, s: ''};
          function bump(x) { x.n++; x.n += 2; x.s += 'ab'; }
          for (let i = 0; i < 5; i++) bump(o);
          result = [o.n, o.s].join();'''),
        '15,ababababab',
      );
    });
  });

  group('reads of absent properties', () {
    test('see the property once the object or a prototype gets it', () {
      expect(
        run('''
          class A {}
          const a = new A();
          function read(o) { return o.flag; }
          const out = [read(a), read(a)];
          a.flag = 'own';
          out.push(read(a));
          delete a.flag;
          out.push(read(a));
          A.prototype.flag = 'proto';
          out.push(read(a));
          delete A.prototype.flag;
          out.push(read(a));
          Object.prototype.flag = 'root';
          out.push(read(a));
          delete Object.prototype.flag;
          out.push(read(a));
          result = out.map(String).join();'''),
        'undefined,undefined,own,undefined,proto,undefined,root,undefined',
      );
    });

    test('run a getter installed where nothing was', () {
      expect(
        run('''
          const proto = {};
          const o = Object.create(proto);
          function read(x) { return x.n; }
          const out = [read(o), read(o)];
          Object.defineProperty(proto, 'n', {get() { return 'got'; }, configurable: true});
          out.push(read(o));
          result = out.map(String).join();'''),
        'undefined,undefined,got',
      );
    });

    test('follow a prototype swapped in and objects without one', () {
      expect(
        run('''
          const bare = Object.create(null);
          const o = {};
          function read(x) { return x.v; }
          const out = [read(bare), read(bare), read(o), read(o)];
          Object.setPrototypeOf(o, {v: 'swapped'});
          out.push(read(o));
          bare.v = 'bare';
          out.push(read(bare));
          result = out.map(String).join();'''),
        'undefined,undefined,undefined,undefined,swapped,bare',
      );
    });

    test('a dictionary prototype that gains the property is seen', () {
      expect(
        run('''
          const proto = {};
          for (let i = 0; i < 200; i++) proto['k' + i] = i;
          delete proto.k3;
          const o = Object.create(proto);
          function read(x) { return x.late; }
          const out = [read(o), read(o)];
          proto.late = 'late';
          out.push(read(o));
          result = out.map(String).join();'''),
        'undefined,undefined,late',
      );
    });

    test('strings and arrays read absent methods through their prototypes', () {
      expect(
        run('''
          function read(x) { return x.extra; }
          const out = [read('s'), read('s'), read([1]), read([1])];
          String.prototype.extra = 'string';
          Array.prototype.extra = 'array';
          out.push(read('s'), read([1]));
          delete String.prototype.extra;
          delete Array.prototype.extra;
          result = out.map(String).join();'''),
        'undefined,undefined,undefined,undefined,string,array',
      );
    });

    test('a site that keeps reading an absent property takes no slow path', () {
      final js = JsHarness();
      js.run('''
        function enabled(options) { return options.debug === true; }
        var opts = {verbose: 1};
        enabled(opts);''');
      final before = js.vm.propertyMisses;
      js.run('for (var i = 0; i < 50; i++) enabled(opts);');
      expect(js.vm.propertyMisses - before, lessThan(5));
    });
  });

  group('sites that meet many kinds of receiver', () {
    test('read own, inherited, absent and accessor properties correctly', () {
      expect(
        run(
          '''
          const proto = {inherited: 'p'};
          const objects = [];
          for (let i = 0; i < 24; i++) {
            const o = Object.create(proto);
            o['k' + i] = i;
            o.own = i;
            if (i % 3 === 0) Object.defineProperty(o, 'got', {get() { return 'g' + i; }});
            objects.push(o);
          }
          function read(o) { return [o.own, o.inherited, o.absent, o.got].join(); }
          const first = objects.map(read).join(';');
          proto.inherited = 'changed';
          proto.absent = 'now';
          const second = objects.map(read).join(';');
          delete proto.absent;
          objects[5].own = 'five';
          const third = read(objects[5]) + ';' + read(objects[6]);
          result = [first.split(';')[3], first.split(';')[4], second.split(';')[3], third].join('|');''',
        ),
        '3,p,,g3|4,p,,|3,changed,now,g3|five,changed,,;6,changed,,g6',
      );
    });
  });
}
