import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('loops that test at the bottom', () {
    test('while, for and do-while count, skip and stop as before', () {
      expect(
        run('''
          function f() {
            var out = [];
            var i = 0;
            while (i < 6) { i++; if (i == 2) continue; if (i == 5) break; out.push(i); }
            for (var j = 0; j < 6; j++) { if (j == 1) continue; if (j == 4) break; out.push('f' + j); }
            var k = 0;
            do { k++; if (k == 2) continue; out.push('d' + k); } while (k < 4);
            for (var m = 0; m < 0; m++) out.push('never');
            while (false) out.push('never');
            do { out.push('once'); } while (false);
            return out.join();
          }
          result = f();'''),
        '1,3,4,f0,f2,f3,d1,d3,d4,once',
      );
    });

    test('labeled break and continue leave and resume the right loop', () {
      expect(
        run('''
          var out = [];
          outer: for (var i = 0; i < 4; i++) {
            var j = 0;
            while (j < 4) {
              j++;
              if (j == 2) continue;
              if (i == 1) continue outer;
              if (i == 3) break outer;
              out.push(i + ':' + j);
            }
          }
          result = out.join();'''),
        '0:1,0:3,0:4,2:1,2:3,2:4',
      );
    });

    test('a test that has side effects runs once per pass', () {
      expect(
        run('''
          var calls = 0;
          function more() { calls++; return calls < 5; }
          var n = 0;
          while (more()) n++;
          for (var i = 0; more() || i < 2; i++) n++;
          result = calls + ',' + n;'''),
        '8,6',
      );
    });

    test('closures capture a fresh binding for each pass', () {
      expect(
        run('''
          var fns = [];
          for (let i = 0; i < 3; i++) fns.push(() => i);
          var k = 0;
          while (k < 2) { let c = k; fns.push(() => c * 10); k++; }
          result = fns.map(f => f()).join();'''),
        '0,1,2,0,10',
      );
    });

    test('endless loops stop at the fuel budget in every shape', () {
      for (final loop in const [
        'while (true) {}',
        'while (1) { x++; }',
        'for (;;) {}',
        'for (var i = 0; true; i++) {}',
        'var i = 0; while (i < 1e12) { i++; if (i < 0) break; i = i - 1 + 1 - 1 + 1; i++; }',
        'var i = 0, n = 10; for (; i < n; ) {}',
        'var i = 0, n = 10; for (; i < 10; ) {}',
        'var s = "a"; while (s === "a") {}',
        'var o = {a: 1}; do {} while (o.a);',
        'do {} while (true);',
      ]) {
        final js = JsHarness()..vm.fuel = 50000;
        expect(
          () => js.run('var x = 0; $loop'),
          throwsA(isA<FuelExhausted>()),
          reason: loop,
        );
      }
    });
  });

  group('for-in', () {
    test('visits own and inherited keys once, skipping deleted ones', () {
      expect(
        run('''
          const out = [];
          const o = {a: 1, b: 2, c: 3};
          for (const k in o) { out.push(k); if (k === 'a') delete o.b; }
          out.push('|');
          for (const k in o) { out.push(k); if (k === 'a') o.z = 1; }
          out.push('|');
          const child = Object.create({inherited: 1, shared: 2});
          child.own = 1; child.shared = 3;
          for (const k in child) out.push(k);
          out.push('|');
          const big = {};
          for (let i = 0; i < 300; i++) big['k' + i] = i;
          let count = 0;
          for (const k in big) { if (k === 'k0') delete big.k299; count++; }
          out.push(count);
          out.push('|');
          for (const k in Array.prototype) out.push(k);
          for (const k in [5, 6]) out.push(k);
          for (const k in 'xy') out.push(k);
          class A { m() {} }
          const a = new A(); a.f = 1;
          for (const k in a) out.push(k);
          result = out.join(' ');'''),
        'a c | a c | own shared inherited | 299 | 0 1 0 1 f',
      );
    });
  });

  group('comparisons between locals and constants', () {
    test('every kind agrees with the general comparison', () {
      expect(
        run('''
          var values = [0, 1, 2, -1, 1.5, '1', '2', 'a', null, undefined, NaN, true, false, 1n, 9007199254740993, -0];
          var bad = 0, total = 0;
          function check(name, fast, slow) { total++; if (fast !== slow) { bad++; } }
          function viaLocals(a, b) {
            var r = [];
            if (a < b) r.push(1); else r.push(0);
            if (a <= b) r.push(1); else r.push(0);
            if (a > b) r.push(1); else r.push(0);
            if (a >= b) r.push(1); else r.push(0);
            if (a === b) r.push(1); else r.push(0);
            if (a !== b) r.push(1); else r.push(0);
            if (a == b) r.push(1); else r.push(0);
            if (a != b) r.push(1); else r.push(0);
            return r.join('');
          }
          function viaValues(a, b) {
            var lt = a < b, le = a <= b, gt = a > b, ge = a >= b;
            var seq = a === b, sne = a !== b, eq = a == b, ne = a != b;
            return [lt, le, gt, ge, seq, sne, eq, ne].map(x => x ? 1 : 0).join('');
          }
          for (var a of values) for (var b of values) check('x', viaLocals(a, b), viaValues(a, b));
          function viaImmediate(a) {
            var r = [];
            if (a < 3) r.push(1); else r.push(0);
            if (a <= 3) r.push(1); else r.push(0);
            if (a > 3) r.push(1); else r.push(0);
            if (a >= 3) r.push(1); else r.push(0);
            if (a === 3) r.push(1); else r.push(0);
            if (a !== 3) r.push(1); else r.push(0);
            if (a == 3) r.push(1); else r.push(0);
            if (a != 3) r.push(1); else r.push(0);
            return r.join('');
          }
          function viaImmediateValues(a) {
            return [a < 3, a <= 3, a > 3, a >= 3, a === 3, a !== 3, a == 3, a != 3].map(x => x ? 1 : 0).join('');
          }
          for (var a of values.concat([3, '3', 3.5, 2.5])) check('i', viaImmediate(a), viaImmediateValues(a));
          result = bad + '/' + total;'''),
        '0/276',
      );
    });

    test('a loop bound that is a local reads the current value', () {
      expect(
        run('''
          function f() {
            var n = 3, count = 0;
            for (var i = 0; i < n; i++) { count++; if (i == 1) n = 5; }
            var big = 1e15, steps = 0;
            for (var j = big; j < big + 3; j++) steps++;
            return count + ',' + steps;
          }
          result = f();'''),
        '5,3',
      );
    });
  });

  group('returns', () {
    test('a local, undefined and an expression come back as written', () {
      expect(
        run(
          '''
          function a(x) { var y = x * 2; return y; }
          function b() { return; }
          function c() {}
          function d(x) { return x; }
          function e(x) { if (x) return undefined; return x + 1; }
          function f(...r) { return r; }
          function g() { var t = 0; try { t = 5; return t; } finally { t = 9; } }
          function h(a, b) { return b; }
          result = [a(4), b(), c(), d('s'), e(true), e(1), f(1, 2).length, g(), h(1)].map(String).join();''',
        ),
        '8,undefined,undefined,s,undefined,undefined,2,5,undefined',
      );
    });

    test('a value returned from a getter, a callback and a constructor', () {
      expect(
        run(
          '''
          var o = { get v() { var q = 7; return q; } };
          function K() { var k = 1; this.x = k; return k; }
          var kobj = new K();
          function Z() { var z = {w: 3}; return z; }
          var zobj = new Z();
          result = [o.v, [1, 2].map(function (n) { var m = n + 1; return m; }).join('|'), kobj.x, zobj.w].join();''',
        ),
        '7,2|3,1,3',
      );
    });
  });

  group('a returned value the caller stores in a local', () {
    test('lands in that local, from every kind of call', () {
      expect(
        run(
          '''
          function f(n) { return n * 2; }
          var o = { m(n) { return n + 1; }, get g() { return 'got'; } };
          function K(v) { this.v = v; }
          function outer() {
            var a = f(3), b = o.m(1), c = o.g, d = new K(5), e, total = 0;
            e = f(a);
            for (var i = 0; i < 4; i++) { var r = f(i); total += r; }
            var nested = f(f(f(1)));
            var mapped = [1, 2].map(function (x) { var y = f(x); return y; });
            return [a, b, c, d.v, e, total, nested, mapped.join('|')].join();
          }
          result = outer();''',
        ),
        '6,2,got,5,12,12,8,2|4',
      );
    });
  });

  group('calls without a receiver', () {
    test('this is the global object, or undefined in strict code', () {
      expect(
        run(
          '''
          var tag = 'g';
          function sloppy() { return this === globalThis; }
          function strict() { 'use strict'; return this === undefined; }
          var o = { m() { return typeof this; } };
          var arrow = () => typeof this;
          result = [sloppy(), strict(), (0, function () { return typeof this; })(), o.m(), arrow()].join();''',
        ),
        'true,true,object,object,object',
      );
    });

    test(
      'optional calls, spread calls, tagged templates and eval still work',
      () {
        expect(
          run(
            '''
          function add(a, b) { return a + b; }
          var none = null;
          function tag(s, v) { return s.raw.join('|') + v; }
          var args = [1, 2];
          function inner() { var local = 40; return eval('local + 2'); }
          result = [add?.(1, 2), none?.(1), add(...args), tag`a\${1}b`, inner()].join();''',
          ),
          '3,,3,a|b1,42',
        );
      },
    );

    test('callee expressions of other shapes get their arguments', () {
      expect(
        run(
          '''
          var table = [function (x) { return x + 1; }];
          var o = { f: function (x) { return x * 2; } };
          function make() { return function (x) { return x - 1; }; }
          result = [table[0](1), o.f(2), o['f'](3), make()(5), (function (x) { return x; })(8), (() => 9)()].join();''',
        ),
        '2,4,6,4,8,9',
      );
    });

    test('too few and too many arguments fill and drop slots', () {
      expect(
        run(
          '''
          function f(a, b, c) { var d = 1; return [a, b, c, d].map(String).join(); }
          function g(a) { var x = 5; return arguments.length + ':' + x + ':' + a; }
          function r(a, ...rest) { return a + '/' + rest.length; }
          result = [f(), f(1), f(1, 2, 3, 4, 5), g(1, 2, 3), r(1, 2, 3), r()].join(' ');''',
        ),
        'undefined,undefined,undefined,1 1,undefined,undefined,1 1,2,3,1 3:5:1 1/2 undefined/0',
      );
    });

    test('a non-function is reported by name', () {
      expect(
        run(
          '''
          var cb = 5;
          try { cb(1); } catch (e) { result = e.constructor.name + ': ' + e.message; }''',
        ),
        'TypeError: cb is not a function',
      );
    });
  });

  group('assignments used as statements', () {
    test('property and element stores keep their value only when read', () {
      expect(
        run('''
          var o = {a: 0}, arr = [0, 0, 0];
          function f() {
            o.a = 1;
            o.b = 2;
            arr[1] = 3;
            arr[5] = 4;
            var x = (o.a = 7) + (arr[0] = 8);
            var y = o.a = o.b = 9;
            return [o.a, o.b, arr.join(), x, y].join('|');
          }
          result = f();'''),
        '9|9|8,3,0,,,4|15|9',
      );
    });

    test('stores through setters, frozen objects and strict mode', () {
      expect(
        run('''
          var log = [];
          var o = { set v(x) { log.push(x); } };
          o.v = 1; o.v = 2;
          var fz = Object.freeze({a: 1}); fz.a = 2; fz.b = 3;
          var farr = Object.freeze([1, 2]); farr[0] = 9;
          var strictFails = (function () { 'use strict'; try { fz.a = 5; return 'no'; } catch (e) { return 'threw'; } })();
          result = [log.join(), fz.a, fz.b, farr[0], strictFails].join();'''),
        '1,2,1,,1,threw',
      );
    });

    test('element reads handle holes, ranges, strings and typed arrays', () {
      expect(
        run(
          '''
          var a = [1, , 3];
          var t = new Uint8Array([5, 6]);
          var s = 'abc';
          result = [a[0], a[1], a[2], a[3], a[-1], t[1], t[2], s[1], s[5], a['1'], a[1.5]].map(String).join();''',
        ),
        '1,undefined,3,undefined,undefined,6,undefined,b,undefined,undefined,undefined',
      );
    });
  });

  group('adding to a variable', () {
    test('locals, captured variables and upvalues take numbers and text', () {
      expect(
        run('''
          function f() {
            var n = 0, s = '', mixed = 1;
            var captured = 0, text = 'x';
            var bump = function () { captured += 5; text += '!'; return captured; };
            for (var i = 0; i < 4; i++) {
              n += i; s += i; mixed += i % 2 ? 'a' : 1;
              bump();
              captured += i;
            }
            var big = 9007199254740991;
            big += 2;
            var f1 = 0.5; f1 += 0.25;
            return [n, s, mixed, captured, text, big, f1].join('|');
          }
          result = f();'''),
        '6|0123|2a1a|26|x!!!!|9007199254740992|0.75',
      );
    });

    test('apply reads the array as it was at the call', () {
      expect(
        run(
          '''
          var arr = [1, 2, , 4];
          function f(a, b, c, d) {
            arr[0] = 'changed';
            arr.length = 0;
            return [a, b, c, d, arguments.length].join();
          }
          var first = f.apply(null, arr);
          arr = [5, 6];
          var args = (function () { return arguments; })(7, 8);
          result = [first, f.apply(null, arr), f.apply(null, args), arr.length].join('|');''',
        ),
        '1,2,,4,4|5,6,,,2|7,8,,,2|0',
      );
    });
  });
}
