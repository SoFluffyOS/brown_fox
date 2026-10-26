import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('super calls', () {
    test(
      'run the parent constructor with its result, fields and new.target',
      () {
        expect(
          run('''
function Old(v) { this.v = v; this.kind = new.target.name; }
class A extends Old { a = this.v * 2; constructor(v) { super(v + 1); this.after = this.a + 1; } }
class B extends A { b = this.a + this.v; constructor() { super(10); } }
class R { constructor() { return {made: 'returned'}; } }
class S extends R { s = 1; constructor() { super(); } }
class T { constructor(fail) { if (fail) throw new Error('parent failed'); this.ok = true; } }
class U extends T { constructor(fail) { super(fail); this.u = 'set'; } }
var b = new B();
var out = [b.v, b.kind, b.a, b.after, b.b, b instanceof Old];
var s = new S();
out.push(s.made, s.s, s instanceof S);
try { new U(true); } catch (e) { out.push(e.message); }
var u = new U(false);
out.push(u.ok, u.u);
result = out.join();
'''),
          '11,B,22,23,33,true,returned,1,false,parent failed,true,set',
        );
      },
    );
  });

  group('new on script constructors', () {
    test('plain functions and prototypes', () {
      expect(
        run('''
function P(x, y) { this.x = x; this.y = y; }
P.prototype.sum = function () { return this.x + this.y; };
function Q() { this.a = 1; return { b: 2 }; }
function R() { this.a = 1; return 5; }
function S() { return new.target === S; }
function T() { this.n = arguments.length; this.rest = Array.prototype.slice.call(arguments).join('+'); }
function U(...rest) { this.count = rest.length; }
var out = [];
var p = new P(1, 2);
out.push(p.sum(), p instanceof P, Object.keys(p).join());
out.push(JSON.stringify(new Q()), JSON.stringify(new R()), typeof new S(), new T(1, 2, 3).rest, new U(1, 2).count, new P(1).y);
out.push(new P().x, (new P).x, new P, typeof new P);
var ns = { inner: { C: P } };
out.push(new ns.inner.C(3, 4).sum());
function getP() { return P; }
out.push(new (getP())(5, 6).sum());
for (var i = 0; i < 1000; i++) new P(i, i);
result = out.join('|');
'''),
        '3|true|x,y|{"b":2}|{"a":1}|object|1+2+3|2||||[object Object]|object|7|11',
      );
    });

    test('classes, derived classes, fields and new.target', () {
      expect(
        run('''
class A { constructor(x) { this.x = x; } get double() { return this.x * 2; } static make(x) { return new A(x); } }
class B extends A { constructor(x) { super(x + 1); this.y = 10; } sum() { return this.x + this.y; } }
class C extends B { z = 5; #secret = 7; constructor() { super(0); this.w = this.z + this.#secret; } reveal() { return this.#secret; } }
class D { field = 1; other = this.field + 1; static count = 0; constructor() { D.count++; } }
class E1 extends A { constructor() { return { custom: true }; } }
class F extends A { constructor() { } }
class I extends Array { constructor() { super(); this.extra = 'e'; } }
class J { constructor() { this.name = new.target.name; } }
class K extends J {}
var out = [];
var b = new B(1);
out.push(b.x, b.y, b.sum(), b.double, b instanceof A, A.make(4).double);
var c = new C();
out.push(c.w, c.z, c.reveal(), c.x);
var d1 = new D(), d2 = new D();
out.push(d2.other, D.count);
out.push(JSON.stringify(new E1()));
try { new F(); out.push('no'); } catch (e) { out.push(e.constructor.name); }
var arr = new I(); arr.push(1, 2);
out.push(arr.length, arr.extra, Array.isArray(arr));
out.push(new K().name, new J().name);
try { A(1); } catch (e) { out.push(e.constructor.name); }
result = out.join('|');
'''),
        '2|10|12|4|true|8|12|5|7|1|2|2|{"custom":true}|ReferenceError|2|e|true|K|J|TypeError',
      );
    });

    test('built-ins, bound functions, proxies, errors and limits', () {
      expect(
        run('''
var out = [];
function F(x) { this.x = x; }
var BF = F.bind(null, 9);
out.push(new BF().x, new BF() instanceof F);
out.push(typeof new Date(0).getTime(), new Map([[1, 2]]).size, new Set([1, 1]).size, new Error('e').message, new Array(3).length);
var arrow = () => 1;
function* gen() {}
async function asy() {}
var obj = { method() {} };
for (var bad of [arrow, gen, asy, obj.method, 5, 'str', null, {}, undefined, Math.max]) {
  try { new bad(); out.push('constructed'); } catch (e) { out.push(e.constructor.name); }
}
function Thrower() { throw new RangeError('in ctor'); }
for (var i = 0; i < 3; i++) { try { new Thrower(); } catch (e) { out.push(e.message); } }
function Deep() { this.child = new Deep(); }
try { new Deep(); } catch (e) { out.push(e.constructor.name); }
var made = [];
for (var i = 0; i < 20000; i++) made.push(new F(i));
out.push(made.length, made[19999].x);
function WithSetter() { this.v = 1; }
Object.defineProperty(WithSetter.prototype, 'v', { set(x) { this._v = x * 2; }, get() { return this._v; } });
out.push(new WithSetter().v);
var r = Reflect.construct(F, [3], function Other() {});
out.push(r.x, Object.getPrototypeOf(r).constructor.name);
function Fin() { try { this.a = 1; return { fin: 1 }; } finally { this.b = 2; } }
out.push(JSON.stringify(new Fin()));
var proxied = new Proxy(F, { construct(target, args) { return { viaProxy: args[0] }; } });
out.push(JSON.stringify(new proxied(8)));
function ProtoLess() { this.k = 1; }
ProtoLess.prototype = null;
out.push(Object.getPrototypeOf(new ProtoLess()) === Object.prototype);
function Counter() { Counter.n = (Counter.n || 0) + 1; }
new Counter(); new Counter();
out.push(Counter.n);
result = out.join('|');
'''),
        '9|true|number|1|1|e|3|TypeError|TypeError|TypeError|TypeError|TypeError|TypeError|TypeError|TypeError|TypeError|TypeError|in ctor|in ctor|in ctor|RangeError|20000|19999|2|3|Other|{"fin":1}|{"viaProxy":8}|true|2',
      );
    });

    test('an endless constructor stops at the fuel budget', () {
      final js = JsHarness()..vm.fuel = 20000;
      expect(
        () => js.run('function F() { while (true) {} } new F();'),
        throwsA(isA<FuelExhausted>()),
      );
    });

    test('run quickly in a loop', () {
      final ms = speed.best('''
        class Pt { constructor(x, y) { this.x = x; this.y = y; } len() { return this.x + this.y; } }
        var s = 0;
        for (var i = 0; i < 300000; i++) { var p = new Pt(i, 2); s += p.len(); }
        result = s;''');
      speed.report('300k new + method call', ms);
      expect(ms, lessThan(2000));
    });
  });
}
