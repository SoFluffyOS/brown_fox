import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

void main() {
  group('reads of a property of a local or this', () {
    test('give what a plain read gives, for every kind of receiver and site', () {
      final dom = DomHarness('<html><body></body></html>');
      expect(
        dom.run('''
var out = [];
function readLocal(o) { return o.a; }
function readTwo(o, p) { return o.a + p.b; }
function readArgAfter(x, o) { return [x, o.a].join(); }
var plain = { a: 1 }, other = { b: 2, a: 5 }, shaped = { a: 7, z: 0 };
out.push(readLocal(plain), readLocal(plain), readLocal(other), readLocal(shaped), readLocal({}), readLocal([]));
out.push(readTwo(plain, other), readTwo(other, other), readArgAfter('x', plain));
// length of arrays, strings, array-likes and objects that define it
function len(v) { return v.length; }
out.push(len([1, 2, 3]), len('hello'), len({ length: 9 }), len(function (a, b) {}), len(new Uint8Array(4)), len(''), len([]));
// null and undefined receivers
function tryRead(v) { try { return readLocal(v); } catch (e) { return e.constructor.name + ': ' + e.message; } }
out.push(tryRead(null), tryRead(undefined));
function tryMethod(v) { try { return v.go(); } catch (e) { return e.constructor.name + ': ' + e.message; } }
out.push(tryMethod(null), tryMethod({}), tryMethod({ go() { return 'went'; } }));
// getters, inherited values, prototype changes
class A { constructor() { this.v = 3; } get twice() { return this.v * 2; } static s() { return 's'; } }
var a1 = new A();
function twice(o) { return o.twice; }
function inherited(o) { return o.kind; }
var proto = { kind: 'first' };
var child = Object.create(proto);
out.push(twice(a1), twice(a1), twice({ twice: 'own' }), inherited(child), inherited(child));
proto.kind = 'second';
out.push(inherited(child));
child.kind = 'own';
out.push(inherited(child), inherited(Object.create(proto)));
delete child.kind; delete proto.kind;
out.push(inherited(child));
// methods on locals and this, on primitives and with a changed prototype
class B {
  constructor() { this.n = 1; this.items = [1, 2, 3]; }
  inc() { this.n++; return this; }
  size() { return this.items.length; }
  chain() { return this.inc().inc().n; }
  readThis() { return this.n; }
  viaArrow() { return [1].map(() => this.n)[0]; }
  missing() { try { return this.nope(); } catch (e) { return e.message; } }
}
var b = new B();
out.push(b.chain(), b.size(), b.readThis(), b.viaArrow(), b.missing());
function callOn(o) { return o.m(); }
out.push(callOn({ m() { return 'one'; } }), callOn({ m() { return 'two'; } }), callOn(new (class { m() { return 'three'; } })));
function upper(s) { return s.toUpperCase() + s.length; }
out.push(upper('ab'), upper('cde'), (function (n) { return n.toFixed(1); })(2), (function (f) { return f.call; })(function () {}) === Function.prototype.call);
String.prototype.shout = function () { return this + '!'; };
out.push((function (s) { return s.shout(); })('hey'));
// many shapes at one site
function mega(o) { return o.k; }
var shapesSeen = 0;
for (var i = 0; i < 30; i++) { var o = {}; o['p' + i] = i; o.k = i; shapesSeen += mega(o); }
out.push(shapesSeen);
// proxies and exotic receivers
var px = new Proxy({}, { get(t, k) { return 'proxied ' + String(k); } });
out.push(readLocal(px), len(px));
out.push(readLocal(document.createElement('div').attributes ? { a: 'dom' } : { a: 'none' }));
// this at the top level and in sloppy functions
function sloppy() { return typeof this.Array; }
out.push(sloppy(), (function () { 'use strict'; try { return this.x; } catch (e) { return e.constructor.name; } })());
// a property read used as a call argument and in conditions
function cond(o) { if (o.flag) return 'on'; return o.flag === undefined ? 'unset' : 'off'; }
out.push(cond({ flag: 1 }), cond({}), cond({ flag: 0 }));
result = out.join('|');
'''),
        "1|1|5|7|||3|7|x,1|3|5|9|2|4|0|0|TypeError: Cannot read properties of null (reading 'a')|TypeError: Cannot read properties of undefined (reading 'a')|TypeError: Cannot read properties of null (reading 'go')|TypeError: v.go is not a function|went|6|6|own|first|first|second|own|second||3|3|3|3|this.nope is not a function|one|two|three|AB2|CDE3|2.0|true|hey!|435|proxied a|proxied length|dom|function|TypeError|on|unset|off",
      );
    });

    test(
      'a local that holds a different shape each time still reads right',
      () {
        final dom = DomHarness('<html><body></body></html>');
        expect(
          dom.run('''
          function read(o) { return o.x; }
          var shapes = [{ x: 1 }, { y: 0, x: 2 }, { z: 0, y: 0, x: 3 }, { get x() { return 4; } }, Object.create({ x: 5 }), [], 'str', 6];
          var out = [];
          for (var round = 0; round < 3; round++) {
            for (var i = 0; i < shapes.length; i++) out.push(read(shapes[i]));
          }
          result = out.join();'''),
          '1,2,3,4,5,,,,1,2,3,4,5,,,,1,2,3,4,5,,,',
        );
      },
    );

    test('reads of a captured variable or an upvalue give the same', () {
      final dom = DomHarness('<html><body></body></html>');
      expect(
        dom.run('''
        var out = [];
        function outer(start) {
          var held = start;
          function read() { return held.x; }
          function call() { return held.m(); }
          function swap(next) { held = next; }
          var readHere = function () { return held.x; };
          return { read: read, call: call, swap: swap, here: readHere };
        }
        var box = outer({ x: 1, m() { return 'm' + this.x; } });
        out.push(box.read(), box.call(), box.here());
        box.swap({ x: 2, m() { return 'n' + this.x; } });
        out.push(box.read(), box.call());
        box.swap({ get x() { return 'getter'; }, m: function () { return typeof this; } });
        out.push(box.read(), box.call());
        box.swap('text');
        out.push(box.read(), typeof box.call);
        box.swap(Object.create({ x: 'inherited' }));
        out.push(box.read());
        box.swap(null);
        try { box.read(); } catch (e) { out.push(e.constructor.name + ': ' + e.message); }
        try { box.call(); } catch (e) { out.push(e.constructor.name); }
        box.swap({});
        try { box.call(); } catch (e) { out.push(e.constructor.name); }
        // A variable captured by a closure, read where it is declared.
        function local() { var o = { x: 'cell' }; var f = function () { return o; }; return o.x + f().x; }
        out.push(local());
        result = out.join('|');'''),
        '1|m1|1|2|n2|getter|object||function|inherited|'
        "TypeError: Cannot read properties of null (reading 'x')|"
        'TypeError|TypeError|cellcell',
      );
    });

    test('run quickly in a loop', () {
      final ms = speed.best('''
        var o = {a: 1, b: 2, c: 3, d: 4};
        function sum(o) { var s = 0; for (var i = 0; i < 400000; i++) s += o.a + o.b + o.c + o.d; return s; }
        result = sum(o);''');
      speed.report('1.6M property reads of a local', ms);
      expect(ms, lessThan(1500));
    });
  });
}
