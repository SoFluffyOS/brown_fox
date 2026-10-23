import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

Object? value(String source) => JsHarness().run(source);

void main() {
  group('Proxy', () {
    test('get and set traps see keys and receivers', () {
      expect(
        value(
          'const log = []; const p = new Proxy({ a: 1 }, { '
          'get(t, k, r) { log.push("get " + String(k)); return Reflect.get(t, k, r); }, '
          'set(t, k, v, r) { log.push("set " + k + "=" + v); t[k] = v; return true; } }); '
          'p.a; p.b = 2; result = log.join("|") + "|" + p.b;',
        ),
        'get a|set b=2|2',
      );
    });

    test('without traps everything reaches the target', () {
      expect(
        value(
          'const t = { n: 1 }; const p = new Proxy(t, {}); p.n = 5; p.m = 6; '
          'result = t.n + "," + t.m + "," + p.n + "," + ("m" in p) + "," + Object.keys(p).join();',
        ),
        '5,6,5,true,n,m',
      );
    });

    test('has, deleteProperty and ownKeys traps', () {
      expect(
        value(
          'const p = new Proxy({ a: 1, b: 2 }, { has: (t, k) => k === "ghost" || k in t, '
          'deleteProperty(t, k) { delete t[k]; return true; }, ownKeys: t => ["b", "z"] }); '
          'delete p.a; result = ("ghost" in p) + "," + ("a" in p) + "," + Object.keys(p).join();',
        ),
        'true,false,b,z',
      );
    });

    test('default values through a get trap', () {
      expect(
        value(
          'const p = new Proxy({}, { get: (t, k) => k in t ? t[k] : "missing:" + k }); p.x = 1; result = p.x + "," + p.y;',
        ),
        '1,missing:y',
      );
    });

    test('validation by throwing from set', () {
      expect(
        value(
          'const p = new Proxy({}, { set(t, k, v) { if (typeof v !== "number") throw new TypeError("num"); t[k] = v; return true; } }); '
          'p.a = 1; try { p.b = "x"; result = "no"; } catch (e) { result = e.message + p.a; }',
        ),
        'num1',
      );
    });

    test('a set trap returning false throws', () {
      expect(
        value(
          'const p = new Proxy({}, { set: () => false }); try { p.a = 1; result = "no"; } catch (e) { result = e.name; }',
        ),
        'TypeError',
      );
    });

    test('proxies of arrays keep working as arrays', () {
      expect(
        value(
          'const p = new Proxy([1, 2, 3], {}); result = Array.isArray(p) + "," + p.length + "," + p.map(x => x * 2).join();',
        ),
        'true,3,2,4,6',
      );
      expect(
        value(
          'const p = new Proxy([1, 2], {}); p.push(3); result = p.length + "," + [...p].join();',
        ),
        '3,1,2,3',
      );
      expect(
        value(
          'const p = new Proxy([1, 2], {}); let s = 0; for (const v of p) s += v; result = s;',
        ),
        3,
      );
      expect(
        value('const p = new Proxy([1, 2], {}); result = JSON.stringify(p);'),
        '[1,2]',
      );
    });

    test('function proxies intercept calls and construction', () {
      expect(
        value(
          'const f = new Proxy(function (a, b) { return a + b; }, { apply: (t, th, args) => t(...args) * 10 }); '
          'result = f(1, 2) + "," + typeof f;',
        ),
        '30,function',
      );
      expect(
        value(
          'class A { constructor(x) { this.x = x } } '
          'const P = new Proxy(A, { construct: (t, args) => new t(args[0] + 1) }); '
          'result = new P(1).x;',
        ),
        2,
      );
      expect(
        value(
          'class A { constructor() { this.k = 1 } } const P = new Proxy(A, {}); result = new P().k;',
        ),
        1,
      );
    });

    test('revocable proxies stop working', () {
      expect(
        value(
          'const { proxy, revoke } = Proxy.revocable({ a: 1 }, {}); const before = proxy.a; revoke(); '
          'try { proxy.a; result = "no"; } catch (e) { result = before + e.name; }',
        ),
        '1TypeError',
      );
    });

    test('a reactive wrapper in the style of Vue', () {
      expect(
        value(
          'const deps = []; function reactive(o) { return new Proxy(o, { '
          'get(t, k, r) { const v = Reflect.get(t, k, r); deps.push("get:" + String(k)); return typeof v === "object" && v !== null ? reactive(v) : v; }, '
          'set(t, k, v, r) { const ok = Reflect.set(t, k, v, r); deps.push("set:" + String(k)); return ok; } }); } '
          'const s = reactive({ a: { b: 1 } }); s.a.b = 2; result = s.a.b + "," + deps.join();',
        ),
        '2,get:a,set:b,get:a,get:b',
      );
    });

    test('symbol keys reach traps as symbols', () {
      expect(
        value(
          'let seen; const p = new Proxy({}, { get(t, k) { seen = typeof k; return undefined; } }); p[Symbol.iterator]; result = seen;',
        ),
        'symbol',
      );
    });

    test('console shows the target', () {
      expect(JsHarness().show('result = new Proxy({ a: 1 }, {});'), '{ a: 1 }');
    });
  });

  group('Reflect', () {
    test('property operations', () {
      expect(
        value(
          'const o = { a: 1 }; Reflect.set(o, "b", 2); result = Reflect.get(o, "b") + "," + Reflect.has(o, "a") + "," + Reflect.deleteProperty(o, "a") + "," + Reflect.has(o, "a");',
        ),
        '2,true,true,false',
      );
      expect(
        value('result = Reflect.ownKeys({ a: 1, [Symbol("s")]: 2 }).length;'),
        2,
      );
      expect(
        value(
          'const s = Symbol("s"); result = Reflect.ownKeys({ [s]: 1 })[0] === s;',
        ),
        true,
      );
      expect(
        value(
          'class A {} class B extends A {} result = Reflect.getPrototypeOf(B.prototype) === A.prototype;',
        ),
        true,
      );
      expect(
        value(
          'const o = {}; Reflect.setPrototypeOf(o, Array.prototype); result = o instanceof Array;',
        ),
        true,
      );
    });

    test('getters and setters run with the receiver', () {
      expect(
        value(
          'const t = { get v() { return this.n }, n: 1 }; result = Reflect.get(t, "v", { n: 7 });',
        ),
        7,
      );
      expect(
        value(
          'const t = { set v(x) { this.n = x } }; const r = {}; Reflect.set(t, "v", 4, r); result = r.n;',
        ),
        4,
      );
    });

    test('apply, construct and defineProperty', () {
      expect(value('result = Reflect.apply(Math.max, null, [1, 5, 3]);'), 5);
      expect(
        value(
          'class A { constructor(x) { this.x = x } } result = Reflect.construct(A, [3]).x;',
        ),
        3,
      );
      expect(
        value(
          'const o = {}; const ok = Reflect.defineProperty(o, "x", { value: 1 }); result = ok + "," + o.x;',
        ),
        'true,1',
      );
      expect(
        value(
          'result = Reflect.getOwnPropertyDescriptor({ a: 1 }, "a").value;',
        ),
        1,
      );
      expect(
        value(
          'try { Reflect.get(1, "a"); result = "no"; } catch (e) { result = e.name; }',
        ),
        'TypeError',
      );
    });
  });
}
