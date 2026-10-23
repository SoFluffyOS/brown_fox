import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String show(String source) => JsHarness().show(source);

Object? value(String source) => JsHarness().run(source);

void main() {
  test('a hoisted function sees a let declared after it in the same block', () {
    expect(
      value(
        'function run() { { function get() { return later; } let later = 7; '
        'return get(); } } result = run();',
      ),
      7,
    );
    expect(
      value(
        '(() => { function a() { return b + 1; } const b = 1; '
        'result = a(); })();',
      ),
      2,
    );
  });

  group('variables and scope', () {
    test('let and const are block scoped, var is function scoped', () {
      expect(
        value(
          'var r = []; { let a = 1; var b = 2; } r.push(typeof a, b); result = r.join();',
        ),
        'undefined,2',
      );
      expect(
        value(
          'function f() { if (true) { var x = 5; } return x; } result = f();',
        ),
        5,
      );
    });

    test('closures capture per-iteration bindings', () {
      expect(
        show(
          'var fns = []; for (let i = 0; i < 3; i++) fns.push(() => i); result = fns.map(f => f());',
        ),
        '[ 0, 1, 2 ]',
      );
      expect(
        show(
          'var fns = []; for (var i = 0; i < 3; i++) fns.push(() => i); result = fns.map(f => f());',
        ),
        '[ 3, 3, 3 ]',
      );
    });

    test('const assignment throws', () {
      expect(
        value(
          'try { const a = 1; a = 2; result = "no"; } catch (e) { result = e.name; }',
        ),
        'TypeError',
      );
    });

    test('hoisting of functions and vars', () {
      expect(
        value('result = f(); function f() { return typeof v; } var v = 1;'),
        'undefined',
      );
      expect(value('result = typeof g; var g = function() {};'), 'undefined');
    });

    test('globals are shared across scripts', () {
      final js = JsHarness();
      js.vm.runScript(
        'var shared = 41; let counter = 0; function inc() { counter++; return shared + counter; }',
      );
      js.vm.runScript('result = inc();');
      expect(js.vm.globalObject.lookup('result'), 42);
    });

    test('undeclared reads throw ReferenceError, typeof does not', () {
      expect(
        value(
          'try { nope; } catch (e) { result = e.name + ": " + e.message; }',
        ),
        'ReferenceError: nope is not defined',
      );
      expect(value('result = typeof nope;'), 'undefined');
    });

    test('this at top level is the global object', () {
      expect(value('result = this === globalThis;'), true);
    });
  });

  group('functions', () {
    test('default, rest and spread parameters', () {
      expect(
        value(
          'function f(a, b = a + 1, ...r) { return [a, b, r.length].join(); } result = f(1) + "|" + f(1, 5, 7, 8);',
        ),
        '1,2,0|1,5,2',
      );
      expect(
        value(
          'function s(...n) { return n.reduce((a, b) => a + b, 0); } result = s(...[1, 2, 3], 4);',
        ),
        10,
      );
    });

    test('destructured parameters', () {
      expect(
        value(
          'function f({a, b: [c]}, [d, e = 9]) { return a + c + d + e; } result = f({a: 1, b: [2]}, [3]);',
        ),
        15,
      );
    });

    test('arrow functions capture this and arguments of their parent', () {
      expect(
        value(
          'const o = { v: 3, m() { return [1].map(() => this.v)[0]; } }; result = o.m();',
        ),
        3,
      );
      expect(
        value('function f() { return (() => arguments[0])(); } result = f(7);'),
        7,
      );
    });

    test('arguments object', () {
      expect(
        value(
          'function f() { return arguments.length + ":" + arguments[1]; } result = f(1, 2, 3);',
        ),
        '3:2',
      );
    });

    test('call, apply and bind', () {
      expect(
        value(
          'function f(a, b) { return this.x + a + b; } result = f.call({x: 1}, 2, 3) + f.apply({x: 10}, [20, 30]) + f.bind({x: 100}, 200)(300);',
        ),
        666,
      );
    });

    test('recursion and named function expressions', () {
      expect(
        value(
          'const f = function fact(n) { return n <= 1 ? 1 : n * fact(n - 1); }; result = f(10);',
        ),
        3628800,
      );
    });

    test('deep recursion throws RangeError instead of crashing', () {
      expect(
        value(
          'function f() { return f(); } try { f(); } catch (e) { result = e.name; }',
        ),
        'RangeError',
      );
    });

    test('function properties', () {
      expect(
        value('function foo(a, b) {} result = foo.name + foo.length;'),
        'foo2',
      );
      expect(
        value(
          'function F() {} F.prototype.hi = function() { return "hi"; }; result = new F().hi();',
        ),
        'hi',
      );
    });

    test('immediately invoked function expressions', () {
      expect(value('result = (function() { return 5; })() + (() => 6)();'), 11);
    });
  });

  group('operators', () {
    test('arithmetic and coercion', () {
      expect(value('result = 7 / 2;'), 3.5);
      expect(value('result = 6 / 3;'), 2);
      expect(value('result = 7 % 3 + (-7 % 3);'), 0);
      expect(value('result = 2 ** 10;'), 1024);
      expect(value('result = "5" * "2";'), 10);
      expect(value('result = "5" + 2;'), '52');
      expect(value('result = 1 + null;'), 1);
      expect(show('result = 1 + undefined;'), 'NaN');
      expect(value('result = [] + {};'), '[object Object]');
    });

    test('comparison and equality', () {
      expect(
        value(
          'result = [1 == "1", 1 === "1", null == undefined, null === undefined, NaN == NaN, "a" < "b", 2 < "10", "2" < "10"].join();',
        ),
        'true,false,true,false,false,true,true,false',
      );
      expect(
        value(
          'result = [0 == false, "" == false, null == false, [] == false, [0] == false].join();',
        ),
        'true,true,false,true,true',
      );
    });

    test('bitwise and shifts', () {
      expect(
        value(
          'result = [5 & 3, 5 | 3, 5 ^ 3, ~5, 1 << 3, -8 >> 1, -8 >>> 28].join();',
        ),
        '1,7,6,-6,8,-4,15',
      );
      expect(value('result = 2147483647 + 1 | 0;'), -2147483648);
    });

    test('logical operators short-circuit and return operands', () {
      expect(
        value(
          'var n = 0; function f() { n++; return 1; } result = (0 && f()) + "" + (1 || f()) + n;',
        ),
        '010',
      );
      expect(
        value(
          'result = [null ?? "d", 0 ?? "d", undefined ?? "d", "" || "e"].join();',
        ),
        'd,0,d,e',
      );
    });

    test('logical assignment', () {
      expect(
        value(
          'let a = null; a ??= 5; let b = 1; b ||= 9; let c = 1; c &&= 7; result = [a, b, c].join();',
        ),
        '5,1,7',
      );
      expect(
        value('const o = {x: 0}; o.x ||= 4; o.y ??= 2; result = o.x + o.y;'),
        6,
      );
    });

    test('increment, decrement and compound assignment', () {
      expect(
        value('let i = 1; let a = i++ + ++i; result = [i, a].join();'),
        '3,4',
      );
      expect(
        value('const o = {n: 1}; o.n++; o["n"] += 5; --o.n; result = o.n;'),
        6,
      );
      expect(value('const a = [1]; a[0]++; a[0] *= 3; result = a[0];'), 6);
    });

    test('typeof, void, delete, in and instanceof', () {
      expect(
        value(
          'result = [typeof 1, typeof "s", typeof {}, typeof null, typeof undefined, typeof (() => 1), typeof Symbol()].join();',
        ),
        'number,string,object,object,undefined,function,symbol',
      );
      expect(
        value(
          'const o = {a: 1}; delete o.a; result = ("a" in o) + "" + (void 0);',
        ),
        'falseundefined',
      );
      expect(
        value(
          'class A {} class B extends A {} result = new B() instanceof A && !(new A() instanceof B);',
        ),
        true,
      );
    });

    test('comma, conditional and exponent associativity', () {
      expect(value('result = (1, 2, 3);'), 3);
      expect(value('result = 2 ** 3 ** 2;'), 512);
      expect(value('result = true ? false ? 1 : 2 : 3;'), 2);
    });

    test('number formatting', () {
      expect(
        value(
          'result = [0.1 + 0.2, 1e21, 1e-7, 123456789012345680000, -0, 1/3].join();',
        ),
        '0.30000000000000004,1e+21,1e-7,123456789012345680000,0,0.3333333333333333',
      );
      expect(
        value(
          'result = [(255).toString(16), (0.5).toFixed(0), (1.005).toFixed(2), (1234.5678).toFixed(1)].join();',
        ),
        'ff,1,1.00,1234.6',
      );
    });
  });

  group('objects', () {
    test(
      'literals with shorthand, computed keys, methods, getters and setters',
      () {
        expect(
          show(
            "var k = 'x'; var n = 5; result = {n, [k + 1]: 2, m() { return 3; }, get g() { return 4; }};",
          ),
          '{ n: 5, x1: 2, m: [Function: m], g: [Getter] }',
        );
        expect(
          value(
            'const o = { _v: 1, get v() { return this._v; }, set v(x) { this._v = x * 2; } }; o.v = 5; result = o.v;',
          ),
          10,
        );
      },
    );

    test('spread and rest in objects', () {
      expect(
        show(
          'const a = {x: 1, y: 2}; const {x, ...rest} = a; result = {...rest, z: 3, x};',
        ),
        '{ y: 2, z: 3, x: 1 }',
      );
    });

    test('property enumeration order', () {
      expect(
        value(
          'const o = {b: 1, 2: 1, a: 1, 1: 1}; result = Object.keys(o).join();',
        ),
        '1,2,b,a',
      );
      expect(
        value(
          'const r = []; for (const k in {a: 1, b: 2}) r.push(k); result = r.join();',
        ),
        'a,b',
      );
    });

    test('for-in skips prototype methods of arrays but sees user properties', () {
      expect(
        value(
          'const r = []; for (const i in [5, 6]) r.push(i); result = r.join();',
        ),
        '0,1',
      );
      expect(
        value(
          'function P() {} P.prototype.shared = 1; const o = new P(); o.own = 2; const r = []; for (const k in o) r.push(k); result = r.join();',
        ),
        'own,shared',
      );
    });

    test('Object statics', () {
      expect(
        show('result = Object.entries({a: 1, b: 2});'),
        "[ [ 'a', 1 ], [ 'b', 2 ] ]",
      );
      expect(show("result = Object.fromEntries([['a', 1]]);"), '{ a: 1 }');
      expect(
        value(
          'const o = Object.freeze({a: 1}); o.a = 2; result = o.a + "" + Object.isFrozen(o);',
        ),
        '1true',
      );
      expect(
        value(
          'const o = {}; Object.defineProperty(o, "x", {value: 1, enumerable: false}); result = Object.keys(o).length + "" + o.x;',
        ),
        '01',
      );
      expect(
        show('result = Object.assign({a: 1}, {b: 2}, {a: 3});'),
        '{ a: 3, b: 2 }',
      );
    });

    test('prototype chains', () {
      expect(
        value(
          'const base = {hi() { return "base"; }}; const o = Object.create(base); result = o.hi() + Object.getPrototypeOf(o).hi();',
        ),
        'basebase',
      );
      expect(
        value(
          'const o = {a: 1}; result = o.hasOwnProperty("a") + "" + o.hasOwnProperty("toString");',
        ),
        'truefalse',
      );
    });

    test('optional chaining', () {
      expect(
        value(
          'const o = {a: {b: 1}}; result = [o?.a?.b, o.x?.y.z, o.x?.[0], o.f?.(), o.a?.["b"]].join();',
        ),
        '1,,,,1',
      );
      expect(value('const o = null; result = o?.a.b.c;'), isA<JsUndefined>());
      expect(
        value(
          'const o = {f() { return this.v; }, v: 3}; result = o.f?.() + o?.f();',
        ),
        6,
      );
    });
  });

  group('arrays', () {
    test('mutators', () {
      expect(
        show(
          'const a = [1, 2, 3]; a.push(4); a.unshift(0); a.pop(); a.shift(); result = a;',
        ),
        '[ 1, 2, 3 ]',
      );
      expect(
        show(
          'const a = [1, 2, 3, 4, 5]; const r = a.splice(1, 2, "x"); result = [a, r];',
        ),
        "[ [ 1, 'x', 4, 5 ], [ 2, 3 ] ]",
      );
      expect(show('result = [3, 1, 2].sort();'), '[ 1, 2, 3 ]');
      expect(show('result = [10, 9, 1].sort();'), '[ 1, 10, 9 ]');
      expect(show('result = [3, 1, 2].sort((a, b) => b - a);'), '[ 3, 2, 1 ]');
    });

    test('sort is stable', () {
      expect(
        value(
          'const a = [{k: 1, v: "a"}, {k: 0, v: "b"}, {k: 1, v: "c"}, {k: 0, v: "d"}]; a.sort((x, y) => x.k - y.k); result = a.map(e => e.v).join("");',
        ),
        'bdac',
      );
    });

    test('iteration helpers', () {
      expect(
        value(
          'result = [1, 2, 3, 4].filter(x => x % 2).map(x => x * x).reduce((a, b) => a + b);',
        ),
        10,
      );
      expect(
        value(
          'result = [[1, [2]], [3]].flat(2).join() + [1, 2].flatMap(x => [x, x]).join();',
        ),
        '1,2,31,1,2,2',
      );
      expect(
        value(
          'result = "" + [1, 2, 3].find(x => x > 1) + [1, 2, 3].findIndex(x => x > 5) + [1, 2].some(x => x > 1) + [1, 2].every(x => x > 1);',
        ),
        '2-1truefalse',
      );
      expect(
        value(
          'result = [1, 2, 3].includes(2) + "" + [NaN].includes(NaN) + [1, 2, 3].indexOf(4) + [1, 2, 3].at(-1);',
        ),
        'truetrue-13',
      );
    });

    test('slice, concat, join, reverse, fill, from, of, isArray', () {
      expect(
        show('result = [1, 2, 3, 4].slice(-2).concat([9], 8);'),
        '[ 3, 4, 9, 8 ]',
      );
      expect(
        show('result = Array.from({length: 3}, (_, i) => i * 2);'),
        '[ 0, 2, 4 ]',
      );
      expect(show('result = Array.from("abc");'), "[ 'a', 'b', 'c' ]");
      expect(show('result = Array.from(new Set([1, 1, 2]));'), '[ 1, 2 ]');
      expect(
        value(
          'result = Array.isArray([]) + "" + Array.isArray({}) + Array.of(1, 2).length + new Array(3).length;',
        ),
        'truefalse23',
      );
      expect(value('result = [1, 2, 3].reverse().join("-");'), '3-2-1');
    });

    test('length and index assignment', () {
      expect(value('const a = []; a[2] = 1; result = a.length;'), 3);
      expect(
        value('const a = [1, 2, 3]; a.length = 1; result = a.join();'),
        '1',
      );
    });

    test('destructuring and spread', () {
      expect(
        value(
          'const [a, , b = 5, ...c] = [1, 2, undefined, 4, 5]; result = [a, b, c.join("+")].join();',
        ),
        '1,5,4+5',
      );
      expect(
        value('let a = 1, b = 2; [a, b] = [b, a]; result = a + "" + b;'),
        '21',
      );
      expect(value('result = Math.max(...[1, 5, 3]);'), 5);
      expect(value('const [x, y] = "hi"; result = x + y;'), 'hi');
    });
  });

  group('control flow', () {
    test('switch with fallthrough and default', () {
      expect(
        value(
          'function f(x) { var r = ""; switch (x) { case 1: r += "a"; case 2: r += "b"; break; default: r += "d"; case 3: r += "c"; } return r; } result = f(1) + f(2) + f(3) + f(9);',
        ),
        'abbcdc',
      );
    });

    test('labeled break and continue', () {
      expect(
        value(
          'var r = 0; outer: for (var i = 0; i < 3; i++) { for (var j = 0; j < 3; j++) { if (j == 1) continue outer; if (i == 2) break outer; r++; } } result = r;',
        ),
        2,
      );
    });

    test('while, do-while, break and continue', () {
      expect(
        value(
          'var i = 0, s = 0; while (true) { i++; if (i > 5) break; if (i % 2) continue; s += i; } result = s;',
        ),
        6,
      );
      expect(value('var i = 10; do { i++; } while (i < 5); result = i;'), 11);
    });

    test('for-of over arrays, strings, maps, sets', () {
      expect(
        value(
          'var s = ""; for (const c of "héllo") s += c.toUpperCase(); result = s;',
        ),
        'HÉLLO',
      );
      expect(
        value(
          'var s = 0; for (const [k, v] of new Map([[1, 2], [3, 4]])) s += k * v; result = s;',
        ),
        14,
      );
      expect(
        value(
          'var r = []; for (const v of new Set([1, 2, 2])) r.push(v); result = r.join();',
        ),
        '1,2',
      );
      expect(
        value(
          'var r = []; for (const [i, v] of [5, 6].entries()) r.push(i + ":" + v); result = r.join();',
        ),
        '0:5,1:6',
      );
    });

    test('exceptions', () {
      expect(
        value(
          'try { throw new Error("boom"); } catch (e) { result = e.message; } finally { result += "!"; }',
        ),
        'boom!',
      );
      expect(
        value(
          'function f() { try { return "t"; } finally { f.ran = true; } } result = f() + f.ran;',
        ),
        'ttrue',
      );
      expect(
        value(
          'function f() { for (var i = 0; i < 3; i++) { try { if (i == 1) continue; if (i == 2) break; } finally { f.n = (f.n || 0) + 1; } } return f.n; } result = f();',
        ),
        3,
      );
      expect(
        value('try { null.x; } catch (e) { result = e instanceof TypeError; }'),
        true,
      );
      expect(
        value(
          'try { try { throw 1; } finally { result = "f"; } } catch (e) { result += e; }',
        ),
        'f1',
      );
    });

    test('custom error classes', () {
      expect(
        value(
          'class MyErr extends Error { constructor(m) { super(m); this.name = "MyErr"; } } try { throw new MyErr("x"); } catch (e) { result = [e instanceof MyErr, e instanceof Error, e.name, e.message].join(); }',
        ),
        'true,true,MyErr,x',
      );
    });
  });

  group('classes', () {
    test('constructors, methods, static members and inheritance', () {
      expect(
        value('''
        class A { constructor(x) { this.x = x; } get double() { return this.x * 2; } static make() { return new A(21); } hello() { return "A" + this.x; } }
        class B extends A { constructor() { super(5); this.y = 1; } hello() { return "B" + super.hello(); } }
        result = [A.make().double, new B().hello(), new B() instanceof A].join();
      '''),
        '42,BA5,true',
      );
    });

    test('fields, static fields and class expressions', () {
      expect(
        value(
          'class C { a = 1; b = this.a + 1; static s = 5; static t = C.s * 2; } result = new C().b + C.t;',
        ),
        12,
      );
      expect(
        value(
          'const K = class Named { who() { return Named.name; } }; result = new K().who();',
        ),
        'Named',
      );
    });

    test('calling a class without new throws', () {
      expect(
        value('class A {} try { A(); } catch (e) { result = e.name; }'),
        'TypeError',
      );
    });

    test('derived classes without constructors and field inheritance', () {
      expect(
        value(
          'class A { constructor(a) { this.a = a; } } class B extends A { f = 2; } const b = new B(1); result = b.a + b.f;',
        ),
        3,
      );
    });

    test('methods are not enumerable on instances', () {
      expect(
        value(
          'class A { constructor() { this.p = 1; } m() {} } const r = []; for (const k in new A()) r.push(k); result = r.join();',
        ),
        'p',
      );
    });

    test('accessors and static accessors', () {
      expect(
        value(
          'class T { static #c = 0; get v() { return 7; } static get s() { return 9; } } result = new T().v + T.s;',
        ),
        16,
      );
    });
  });

  group('strings', () {
    test('template literals', () {
      expect(
        value(r'const n = 3; result = `a${n}b${n * 2}c${`n${n}`}`;'),
        'a3b6cn3',
      );
      expect(
        value(
          r'function tag(s, ...v) { return s.raw.join("|") + v.join(); } result = tag`x${1}y${2}z`;',
        ),
        'x|y|z1,2',
      );
    });

    test('methods', () {
      expect(
        value(
          'result = "Hello".toUpperCase() + "Hello".slice(1, 3) + "Hello".substring(3) + "Hello".charAt(1) + "abc".indexOf("c");',
        ),
        'HELLOelloe2',
      );
      expect(
        value(
          'result = "  x ".trim() + "5".padStart(3, "0") + "ab".repeat(2) + "a-b-c".split("-").length;',
        ),
        'x005abab3',
      );
      expect(
        value(
          'result = ["a,b".split(","), "abc".split("")].map(a => a.length).join();',
        ),
        '2,3',
      );
      expect(
        value(
          'result = "abc".at(-1) + "abc".includes("b") + "abc".startsWith("ab") + "abc".endsWith("bc");',
        ),
        'ctruetruetrue',
      );
    });

    test('replace and regular expressions', () {
      expect(
        value(
          'result = "a-b-c".replace("-", "+") + "a-b-c".replaceAll("-", "+") + "a-b-c".replace(/-/g, "_");',
        ),
        'a+b-ca+b+ca_b_c',
      );
      expect(
        value('result = "John Smith".replace(/(\\w+)\\s(\\w+)/, "\$2, \$1");'),
        'Smith, John',
      );
      expect(
        value('result = "x1y22".replace(/\\d+/g, m => "<" + m + ">");'),
        'x<1>y<22>',
      );
      expect(
        value(
          'const m = /(\\d+)-(\\d+)/.exec("a 10-20 b"); result = m[1] + m[2] + m.index;',
        ),
        '10202',
      );
      expect(
        value('result = /^[a-z]+\$/i.test("Hello") + "" + /x/.test("abc");'),
        'truefalse',
      );
      expect(value('result = "a1b2".match(/\\d/g).join();'), '1,2');
      expect(
        value(
          'const re = /a/g; re.test("aa"); re.test("aa"); result = re.lastIndex;',
        ),
        2,
      );
      expect(
        value(
          'const m = "2020-05".match(/(?<y>\\d+)-(?<m>\\d+)/); result = m.groups.y + m.groups.m;',
        ),
        '202005',
      );
    });

    test('escapes and unicode', () {
      expect(value(r'result = "a\tb\n".length + "A\x42".length;'), 6);
      expect(value('result = "😀".length;'), 2);
    });
  });

  group('JSON, Math, Date, collections', () {
    test('JSON round trips', () {
      expect(
        value(
          'result = JSON.stringify({a: [1, "x", null, undefined, () => 1], b: {c: true}, d: undefined});',
        ),
        '{"a":[1,"x",null,null,null],"b":{"c":true}}',
      );
      expect(
        value('result = JSON.stringify({a: 1, b: [2]}, null, 2);'),
        '{\n  "a": 1,\n  "b": [\n    2\n  ]\n}',
      );
      expect(
        value(
          'const o = JSON.parse(\'{"a": [1, 2, {"b": "c"}], "d": 1.5e2}\'); result = o.a[2].b + o.d;',
        ),
        'c150',
      );
      expect(
        value('try { JSON.parse("{bad"); } catch (e) { result = e.name; }'),
        'SyntaxError',
      );
      expect(value('result = JSON.stringify("he\\"llo\\n");'), '"he\\"llo\\n"');
      expect(value('result = JSON.stringify({toJSON() { return 7; }});'), '7');
    });

    test('Math', () {
      expect(
        value(
          'result = [Math.floor(-1.5), Math.ceil(1.2), Math.round(2.5), Math.round(-2.5), Math.abs(-3), Math.max(1, 3, 2), Math.min(), Math.sqrt(16), Math.pow(2, 8), Math.trunc(-4.7), Math.sign(-3), Math.hypot(3, 4)].join();',
        ),
        '-2,2,3,-2,3,3,Infinity,4,256,-4,-1,5',
      );
      expect(value('result = Math.random() < 1;'), true);
    });

    test('Map and Set', () {
      expect(
        value(
          'const m = new Map(); m.set("a", 1).set(NaN, 2); result = m.get("a") + m.get(NaN) + "" + m.size + m.has("b");',
        ),
        '32false',
      );
      expect(
        value(
          'const s = new Set([1, 2, 2, 3]); s.delete(1); result = [s.size, s.has(2), [...s].join("")].join();',
        ),
        '2,true,23',
      );
      expect(
        value(
          'const o = {}; const m = new Map([[o, "v"]]); result = m.get(o) + m.get({});',
        ),
        'vundefined',
      );
    });

    test('Date', () {
      expect(
        value(
          'const d = new Date(2020, 0, 15, 10, 30); result = [d.getFullYear(), d.getMonth(), d.getDate(), d.getHours(), d.getMinutes()].join();',
        ),
        '2020,0,15,10,30',
      );
      expect(
        value('result = new Date("2020-02-29T12:00:00Z").toISOString();'),
        '2020-02-29T12:00:00.000Z',
      );
      expect(
        value(
          'const d = new Date(0); d.setUTCFullYear(2000); result = d.getUTCFullYear();',
        ),
        2000,
      );
      expect(
        value(
          'result = typeof Date.now() + (new Date(NaN).getTime() !== new Date(NaN).getTime());',
        ),
        'numbertrue',
      );
    });

    test('globals', () {
      expect(
        value(
          'result = [parseInt("42px"), parseInt("ff", 16), parseFloat("3.14abc"), Number("12"), Number(""), isNaN("x"), Number.isInteger(5.0)].join();',
        ),
        '42,255,3.14,12,0,true,true',
      );
      expect(
        value(
          'result = encodeURIComponent("a b&c/d") + decodeURIComponent("%C3%A9");',
        ),
        'a%20b%26c%2Fdé',
      );
      expect(value('result = structuredClone({a: [1, {b: 2}]}).a[1].b;'), 2);
    });
  });

  group('promises and async', () {
    test('then chains run in order after the script', () {
      final js = JsHarness();
      js.vm.runScript(
        'var log = []; Promise.resolve(1).then(v => { log.push(v); return v + 1; }).then(v => log.push(v)); log.push("sync");',
      );
      expect(
        js.vm.inspect(js.vm.globalObject.lookup('log'), top: false),
        "[ 'sync' ]",
      );
      js.vm.runMicrotasks();
      expect(
        js.vm.inspect(js.vm.globalObject.lookup('log'), top: false),
        "[ 'sync', 1, 2 ]",
      );
    });

    test('async functions and await', () {
      expect(
        value('''
        async function add(a, b) { await null; return a + b; }
        async function main() { const x = await add(1, 2); const y = await add(x, 10); result = y; }
        main();
      '''),
        13,
      );
    });

    test('await rejections can be caught', () {
      expect(
        value(
          'async function f() { try { await Promise.reject(new Error("no")); } catch (e) { result = e.message; } } f();',
        ),
        'no',
      );
    });

    test('Promise.all, race and the executor', () {
      expect(
        value(
          'Promise.all([1, Promise.resolve(2), new Promise(r => r(3))]).then(v => result = v.join());',
        ),
        '1,2,3',
      );
      expect(
        value(
          'Promise.race([new Promise(() => {}), Promise.resolve("w")]).then(v => result = v);',
        ),
        'w',
      );
      expect(
        value(
          'Promise.allSettled([Promise.reject(1), 2]).then(v => result = v.map(x => x.status).join());',
        ),
        'rejected,fulfilled',
      );
    });

    test('async arrow functions and class methods', () {
      expect(
        value(
          'const f = async x => (await x) * 2; f(4).then(v => result = v);',
        ),
        8,
      );
      expect(
        value(
          'class A { async m() { return await 5; } } new A().m().then(v => result = v);',
        ),
        5,
      );
    });

    test('unhandled rejections are reported', () {
      final js = JsHarness();
      Object? reported;
      js.vm.onUnhandledRejection = (reason) => reported = reason;
      js.vm.runScript('Promise.reject("oops");');
      js.vm.runMicrotasks();
      expect(reported, 'oops');
    });
  });

  group('engine limits', () {
    test('an infinite loop is stopped by the fuel budget', () {
      final js = JsHarness();
      js.vm.fuel = 20000;
      expect(
        () => js.vm.runScript('while (true) {}'),
        throwsA(isA<FuelExhausted>()),
      );
    });

    test('syntax errors surface as JsSyntaxError', () {
      expect(
        () => JsHarness().vm.runScript('var = ;'),
        throwsA(isA<JsSyntaxError>()),
      );
    });

    test('uncaught errors are JsThrow with a message', () {
      final js = JsHarness();
      try {
        js.vm.runScript('null.f();');
        fail('should throw');
      } on JsThrow catch (error) {
        expect(
          js.vm.toStringValue(js.vm.getProp(error.value, 'message')),
          contains('Cannot read properties of null'),
        );
      }
    });
  });

  group('generators', () {
    test('yield produces values one at a time', () {
      expect(
        value(
          'function* g() { yield 1; yield 2; yield 3; } '
          'const it = g(); const out = []; '
          'for (let r = it.next(); !r.done; r = it.next()) out.push(r.value); '
          'result = out.join();',
        ),
        '1,2,3',
      );
    });

    test('for-of, spread and Array.from drive generators', () {
      expect(
        value(
          'function* g() { yield "a"; yield "b"; } '
          'const seen = []; for (const x of g()) seen.push(x); '
          'result = seen.join() + [...g()].join("") + Array.from(g()).length;',
        ),
        'a,bab2',
      );
    });

    test('next passes a value back into the generator', () {
      expect(
        value(
          'function* g() { const a = yield 1; const b = yield a * 2; return a + b; } '
          'const it = g(); it.next(); const r2 = it.next(10); const r3 = it.next(5); '
          'result = [r2.value, r3.value, r3.done].join();',
        ),
        '20,15,true',
      );
    });

    test('yield* delegates to another iterable', () {
      expect(
        value(
          'function* inner() { yield 2; yield 3; } '
          'function* outer() { yield 1; yield* inner(); yield* [4, 5]; } '
          'result = [...outer()].join();',
        ),
        '1,2,3,4,5',
      );
    });

    test('generators work as methods and keep their loop state', () {
      expect(
        value(
          'class Box { constructor(n) { this.n = n; } *items() { for (let i = 0; i < this.n; i++) yield i * i; } } '
          'const o = { *evens() { yield 0; yield 2; } }; '
          'result = [...new Box(4).items()].join() + "|" + [...o.evens()].join();',
        ),
        '0,1,4,9|0,2',
      );
    });

    test('return and throw end a generator', () {
      expect(
        value(
          'function* g() { try { yield 1; yield 2; } catch (e) { yield "caught " + e; } } '
          'const a = g(); a.next(); const t = a.throw("x"); '
          'const b = g(); b.next(); const r = b.return(9); const after = b.next(); '
          'result = [t.value, r.value, r.done, after.done].join();',
        ),
        'caught x,9,true,true',
      );
    });

    test('an infinite generator can be taken from lazily', () {
      expect(
        value(
          'function* nat() { let n = 0; while (true) yield n++; } '
          'const it = nat(); const first = []; '
          'for (let i = 0; i < 4; i++) first.push(it.next().value); '
          'result = first.join();',
        ),
        '0,1,2,3',
      );
    });
  });

  test('the Function constructor compiles in the global scope', () {
    expect(value("result = new Function('a', 'b', 'return a * b')(6, 7);"), 42);
    expect(value("result = Function('return 3')();"), 3);
    expect(value("result = new Function('a, b', 'return a + b')(1, 2);"), 3);
    expect(
      value(
        "result = (function(){ try { new Function('var = ;'); return 'ok'; } catch (e) { return e.name; } }());",
      ),
      'SyntaxError',
    );
  });

  test('syntax a feature test might probe is accepted', () {
    expect(
      value(
        "result = (function(){ try { new Function('try { async function* x() {} } catch {}'); return true; } catch (e) { return false; } }());",
      ),
      true,
    );
  });

  test('RegExp reports every flag', () {
    expect(
      value(
        "const r = /a/gimsuy; result = [r.global, r.ignoreCase, r.multiline, r.dotAll, r.unicode, r.sticky].join();",
      ),
      'true,true,true,true,true,true',
    );
    expect(value('result = /./.dotAll;'), false);
  });

  test(
    'template expressions may hold regexes, strings, comments and templates',
    () {
      expect(
        value(r"result = `a${'}'}b${/[}`]/.test('}') ? 1 : 0}c`;"),
        'a}b1c',
      );
      expect(value(r"result = `${1 /* } */ + 1}${`n${2}`}`;"), '2n2');
      expect(
        value(r"result = `${ {a: 1}.a }${[1,2].map(x => `<${x}>`).join('')}`;"),
        '1<1><2>',
      );
      expect(value(r"result = `x${'a' + `b${'}'}`}y`;"), 'xab}y');
    },
  );

  test('a slash after the head of if, for and while starts a regex', () {
    expect(
      value(
        'let n = 0; for (const s of ["a", "b"]) /a/.test(s) ? n += 1 : n += 10; '
        'if (n) /x/.test("x") && (n += 100); while (n < 0) /y/.test("y"); result = n;',
      ),
      111,
    );
    // After a call's closing paren a slash is still division.
    expect(value('function f() { return 8 } result = f() / 2 / 2;'), 2);
  });

  test('new.target is the constructor that new was applied to', () {
    expect(
      value(
        'function F() { return new.target === F } '
        'result = [new F() instanceof F, F()].join();',
      ),
      'true,false',
    );
    expect(
      value(
        'class A { constructor() { this.kind = new.target.name } } '
        'class B extends A {} result = new A().kind + new B().kind;',
      ),
      'AB',
    );
  });

  test('recent array, object and promise helpers', () {
    expect(
      value('result = [3, 1, 2].toSorted().join() + [3, 1, 2].join();'),
      '1,2,33,1,2',
    );
    expect(
      value('const a = [1, 2, 3]; result = a.toReversed().join() + a.join();'),
      '3,2,11,2,3',
    );
    expect(value('result = [1, 2, 3, 4].toSpliced(1, 2, 9).join();'), '1,9,4');
    expect(value('result = [1, 2, 3].with(1, 7).join();'), '1,7,3');
    expect(
      value(
        'result = Object.groupBy([1, 2, 3, 4], n => n % 2 ? "odd" : "even").odd.join();',
      ),
      '1,3',
    );
    expect(
      value(
        'const d = Object.getOwnPropertyDescriptors({ a: 1, get b() { return 2 } }); '
        'result = d.a.value + "," + typeof d.b.get;',
      ),
      '1,function',
    );
    expect(
      value(
        'const r = Promise.withResolvers(); let got = 0; r.promise.then(v => got = v); r.resolve(5); '
        'result = typeof r.reject;',
      ),
      'function',
    );
  });

  test('Symbol.toPrimitive controls conversion', () {
    expect(
      value(
        'const o = { [Symbol.toPrimitive](hint) { return hint === "number" ? 7 : "s"; } }; '
        r'result = (+o) + "|" + `${o}` + "|" + (o + "");',
      ),
      '7|s|s',
    );
  });

  group('symbols and iterators', () {
    test('a symbol is a unique primitive', () {
      expect(
        value(
          'const a = Symbol("x"); result = typeof a + "," + (a === a) + "," + (a === Symbol("x"));',
        ),
        'symbol,true,false',
      );
      expect(
        value(
          'result = Symbol("desc").description + "," + Symbol().description;',
        ),
        'desc,undefined',
      );
      expect(
        value('result = String(Symbol("s")) + "," + Symbol("t").toString();'),
        'Symbol(s),Symbol(t)',
      );
      expect(value('result = Symbol.for("k") === Symbol.for("k");'), true);
      expect(
        value(
          'result = Symbol.keyFor(Symbol.for("k")) + "," + Symbol.keyFor(Symbol("k"));',
        ),
        'k,undefined',
      );
      expect(value('result = typeof Symbol.iterator;'), 'symbol');
      expect(
        value(
          'try { new Symbol(); result = "no"; } catch (e) { result = e.name; }',
        ),
        'TypeError',
      );
    });

    test('symbol keys are not string keys', () {
      expect(
        value(
          'const s = Symbol("k"); const o = { a: 1, [s]: 2 }; '
          'result = Object.keys(o).join() + "," + o[s] + "," + Object.getOwnPropertySymbols(o).length + "," + JSON.stringify(o);',
        ),
        'a,2,1,{"a":1}',
      );
      expect(
        value(
          'const s = Symbol(); const o = {}; o[s] = 1; let n = 0; for (const k in o) n++; result = n + "," + (s in o);',
        ),
        '0,true',
      );
    });

    test('built-in collections are iterable through Symbol.iterator', () {
      expect(
        value(
          'const it = [1, 2][Symbol.iterator](); result = it.next().value + "," + it.next().value + "," + it.next().done;',
        ),
        '1,2,true',
      );
      expect(
        value(
          'const it = new Map([["a", 1]]).entries(); const v = it.next().value; result = v[0] + v[1];',
        ),
        'a1',
      );
      expect(
        value('const it = new Set([5]).values(); result = it.next().value;'),
        5,
      );
      expect(
        value(
          'const it = "ab"[Symbol.iterator](); result = it.next().value + it.next().value;',
        ),
        'ab',
      );
      expect(
        value(
          'result = typeof [][Symbol.iterator] + typeof new Map()[Symbol.iterator];',
        ),
        'functionfunction',
      );
      expect(
        value(
          'result = [...[1, 2].keys()].join() + [...[1, 2].entries()].join("|");',
        ),
        '0,10,1|1,2',
      );
      expect(
        value('result = Array.from(new Map([[1, 2]]).keys()).join();'),
        '1',
      );
    });

    test('a custom iterable works with for-of and spread', () {
      expect(
        value(
          'const o = { *[Symbol.iterator]() { yield 1; yield 2; } }; '
          'let s = 0; for (const v of o) s += v; result = s + "," + [...o].join();',
        ),
        '3,1,2',
      );
      expect(
        value(
          'const o = { [Symbol.iterator]() { let i = 0; return { next: () => ({ done: i >= 2, value: i++ }) }; } }; '
          'result = [...o].join();',
        ),
        '0,1',
      );
    });
  });

  test('arrays from built-ins accept any value later', () {
    expect(
      value('const k = Object.keys({ a: 1 }); k.push(2); result = k.join();'),
      'a,2',
    );
    expect(
      value(
        'const k = Object.getOwnPropertyNames({ a: 1 }); k.push(5); result = k.length;',
      ),
      2,
    );
    expect(
      value('const k = "a-b".split("-"); k.push(3); result = k.join();'),
      'a,b,3',
    );
  });

  test('in works inside functions written in a for header', () {
    expect(
      value(
        'let seen; for (var f = function (o) { return "a" in o; }, k = 0; k < 1; k++) seen = f({ a: 1 }); result = seen;',
      ),
      true,
    );
    expect(
      value(
        'const g = function* () { yield /x/.test("x") }; result = g().next().value;',
      ),
      true,
    );
    expect(
      value(
        'async function f() { return await /x/.test("x") } let r; f().then(v => r = v); result = typeof f;',
      ),
      'function',
    );
  });

  test('functions declared in a loop body see that pass\'s variables', () {
    expect(
      value(
        'const fs = []; for (const n of [1, 2]) { function g() { return n } fs.push(g); } result = fs.map(f => f()).join();',
      ),
      '1,2',
    );
    expect(
      value(
        'const fs = []; for (let id in {a: 1, b: 2}) { let rule = id.toUpperCase(); function w() { return id + rule } fs.push(w); } result = fs.map(f => f()).join();',
      ),
      'aA,bB',
    );
    expect(
      value(
        'const fs = []; for (let i = 0; i < 2; i++) { const v = i * 5; function h() { return v } fs.push(h); } result = fs.map(f => f()).join();',
      ),
      '0,5',
    );
    expect(
      value(
        'function make(u) { const out = []; for (let id in u) { let rule = u[id]; function wrapped(m) { return rule(m) } out.push([id, wrapped]); } return out; } '
        'result = make({ px: m => "x" + m, py: m => "y" + m }).map(([k, f]) => k + f(1)).join();',
      ),
      'pxx1,pyy1',
    );
    expect(
      value(
        'const fs = []; for (const k of [1, 2]) { function early() { return later } let later = k * 3; fs.push(early); } result = fs.map(f => f()).join();',
      ),
      '3,6',
    );
    expect(
      value(
        'const fs = []; for (const k of [1, 2]) { class C { v() { return k } } fs.push(() => new C().v()); } result = fs.map(f => f()).join();',
      ),
      '1,2',
    );
  });

  test('a closure made before a later let in the same statement is per pass', () {
    expect(
      value(
        'const out = []; for (const id of ["a", "b"]) { let S = function () { return k + id }, k = id.toUpperCase(); out.push(S); } '
        'result = out.map(f => f()).join();',
      ),
      'Aa,Bb',
    );
    expect(
      value(
        'const out = []; for (let i = 0; i < 2; i++) { const get = () => value; const value = i * 7; out.push(get); } '
        'result = out.map(f => f()).join();',
      ),
      '0,7',
    );
  });
}
