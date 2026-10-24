import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('compare and jump', () {
    test('every comparison picks the right branch for mixed operands', () {
      expect(
        run('''
          const values = [1, 2, '2', 'b', 'a', null, undefined, NaN, true, 0, -0, 1n, {valueOf() { return 2; }}, [2]];
          const ops = {
            lt: (a, b) => { if (a < b) return 1; return 0; },
            le: (a, b) => { if (a <= b) return 1; return 0; },
            gt: (a, b) => { if (a > b) return 1; return 0; },
            ge: (a, b) => { if (a >= b) return 1; return 0; },
            seq: (a, b) => { if (a === b) return 1; return 0; },
            sne: (a, b) => { if (a !== b) return 1; return 0; },
            eq: (a, b) => { if (a == b) return 1; return 0; },
            ne: (a, b) => { if (a != b) return 1; return 0; },
          };
          const direct = {
            lt: (a, b) => a < b, le: (a, b) => a <= b, gt: (a, b) => a > b, ge: (a, b) => a >= b,
            seq: (a, b) => a === b, sne: (a, b) => a !== b, eq: (a, b) => a == b, ne: (a, b) => a != b,
          };
          let bad = 0, total = 0;
          for (const name in ops)
            for (const a of values) for (const b of values) {
              total++;
              if (!!ops[name](a, b) !== direct[name](a, b)) bad++;
            }
          result = bad + '/' + total;'''),
        '0/1568',
      );
    });

    test('loops and conditions with and, or, not and ternaries', () {
      expect(
        run('''
          let n = 0, m = 0;
          for (let i = 0; i < 10 && n < 100; i++) { if (i % 2 === 0 || i > 6) n += i; else m++; }
          let k = 0;
          while (k < 5 && !(k >= 3)) k++;
          let d = 0;
          do { d++; } while (d < 4);
          const t = n > 5 ? (m < 3 ? 'a' : 'b') : 'c';
          result = [n, m, k, d, t].join();'''),
        '36,3,3,4,b',
      );
    });

    test('switch statements compare strictly', () {
      expect(
        run('''
          function f(x) { switch (x) { case 1: return 'one'; case '1': return 'str'; case null: return 'null'; default: return 'other'; } }
          result = [f(1), f('1'), f(null), f(undefined), f(NaN)].join();'''),
        'one,str,null,other,other',
      );
    });

    test('a short circuit that lands on a branch is not fused wrongly', () {
      expect(
        run(
          '''
          function g(a, b, c) { if (a && b < c) return 'yes'; return 'no'; }
          function h(a, b, c) { if (a || b < c) return 'yes'; return 'no'; }
          result = [g(1, 1, 2), g(0, 1, 2), g(1, 2, 1), h(0, 1, 2), h(0, 2, 1), h(1, 2, 1)].join();''',
        ),
        'yes,no,no,yes,no,yes',
      );
    });

    test('big integers, doubles and strings compare like before', () {
      expect(
        run('''
          const out = [];
          if (9007199254740993 > 9007199254740992) out.push('big');
          if (0.1 + 0.2 > 0.3) out.push('float');
          if ('10' < '9') out.push('text');
          if ('10' < 9) out.push('wrong'); else out.push('num');
          if (NaN === NaN) out.push('nan'); else out.push('ok');
          result = out.join();'''),
        'float,text,num,ok',
      );
    });
  });

  group('increment of a local', () {
    test('counts through numbers, strings, bigints and undefined', () {
      expect(
        run('''
          function t() {
            let a = 5; a++; ++a; a--;
            let s = '7'; s++;
            let u; u++;
            let n = null; n++;
            let b = 10n; b++; b--; b++;
            let o = {valueOf() { return 3; }}; o++;
            let big = 9007199254740991; big++;
            let f = 1.5; f++; f--;
            let neg = -0; neg++;
            return [a, s, u, n, b, o, big, f, neg].join();
          }
          result = t();'''),
        '6,8,NaN,1,11,4,9007199254740992,1.5,1',
      );
    });

    test('closures and globals still see updates', () {
      expect(
        run('''
          let g = 0;
          function mk() { let c = 0; return () => { c++; return c; }; }
          const f = mk(); f(); f();
          for (let i = 0; i < 3; i++) g++;
          var arr = []; for (var j = 0; j < 3; j++) arr.push(() => j);
          result = [f(), g, arr.map(x => x()).join('')].join();'''),
        '3,3,333',
      );
    });

    test('const variables and tdz still throw', () {
      expect(
        run('''
          const out = [];
          try { const c = 1; c++; } catch (e) { out.push(e.constructor.name); }
          try { x++; let x = 1; } catch (e) { out.push(e.constructor.name); }
          result = out.join();'''),
        'TypeError,ReferenceError',
      );
    });

    test('members keep the value they return', () {
      expect(
        run('''
          const o = {n: 1, s: '4'}; const a = [1];
          const r = [o.n++, o.n, ++o.n, o.s++, o.s, a[0]++, a[0], --a[0]];
          o.n--; --o.n;
          result = r.join() + ':' + o.n;'''),
        '1,2,3,4,5,1,2,1:1',
      );
    });
  });

  test('tight loops are quick', () {
    final ms = speed.best('''
      (function () {
        var s = 0;
        for (var i = 0; i < 2000000; i++) { if (i % 3 == 0) s++; else s += 2; }
        return s;
      })();''');
    speed.report('2M loop iterations', ms);
    expect(ms, lessThan(2500));
  });
}
