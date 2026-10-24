import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness('<html></html>').show(source);

void main() {
  group('labeled jumps out of nested loops', () {
    test('continue to an outer for-of drops the inner iterator', () {
      expect(
        eval('''
          let n = 0;
          lbl: for (const x of [1, 2, 3]) {
            for (const y of [1, 2]) { if (y === 2) continue lbl; n += x }
          }
          result = n;
        '''),
        '6',
      );
    });

    test('break out through for-in and for-of loops', () {
      expect(
        eval('''
          let c = 0;
          o: for (const a of [1, 2]) {
            for (const b in { p: 1, q: 2 }) { for (const d of [1, 2]) { c++; break o } }
          }
          result = c;
        '''),
        '1',
      );
    });

    test('break closes the inner generators before the finalizer order', () {
      expect(
        eval('''
          const log = [];
          function* g(t) { try { yield 1; yield 2 } finally { log.push('close' + t) } }
          outer: for (const a of g('A')) {
            for (const b of g('B')) { try { break outer } finally { log.push('fin') } }
          }
          result = log.join();
        '''),
        "'fin,closeB,closeA'",
      );
    });

    test('return inside for-of closes every open iterator', () {
      expect(
        eval('''
          const log = [];
          function* g(t) { try { yield 1; yield 2 } finally { log.push('close' + t) } }
          function f() { for (const a of g('A')) { for (const b of g('B')) { return 5 } } }
          result = f() + log.join();
        '''),
        "'5closeB,closeA'",
      );
    });
  });

  group('yield*', () {
    test('passes sent values and evaluates to the inner return value', () {
      expect(
        eval('''
          function* inner() { const a = yield 'i1'; const b = yield 'i2:' + a; return 'ret' + b }
          function* g() { const r = yield* inner(); yield r; yield* [7, 8]; yield* 'xy' }
          const it = g();
          result = [it.next().value, it.next('A').value, it.next('B').value].join() + '|' + [...g()].join();
        '''),
        "'i1,i2:A,retB|i1,i2:undefined,retundefined,7,8,x,y'",
      );
    });
  });

  group('classes', () {
    test(
      'a static initializer reads the class by its own name in a function',
      () {
        expect(
          eval('''
          var r;
          (function () { class A { static y = 1; static z = A.y + 1; m() { return A } } r = [A.z, new A().m() === A] })();
          result = r.join();
        '''),
          "'2,true'",
        );
      },
    );

    test('computed field names', () {
      expect(
        eval('''
          class A { x = 1; ['y' + 1] = 2; static ['t' + 2] = 4; 'quoted' = 5; 5 = 6; [Symbol.for('k')] = 7 }
          const a = new A();
          result = Object.keys(a).join() + A.t2 + a[Symbol.for('k')];
        '''),
        "'5,x,y1,quoted47'",
      );
    });
  });

  group('function names and length', () {
    test('anonymous functions take the name they are assigned to', () {
      expect(
        eval('''
          const o = { f() {}, g: function () {}, h: () => {}, k: class {}, l: function named() {} };
          let a; a = () => 1;
          const C = class {};
          function d(cb = () => {}) { return cb.name }
          class K { fld = () => 1; static sf = function () {} }
          result = [o.f.name, o.g.name, o.h.name, o.k.name, o.l.name, a.name, C.name, d(), new K().fld.name, K.sf.name].join();
        '''),
        "'f,g,h,k,named,a,C,cb,fld,sf'",
      );
    });

    test('length stops at the first default or rest parameter', () {
      expect(
        eval(
          'result = [(function (a, b = 1, ...c) {}).length, ((a, b) => 1).length, ((...r) => 1).length].join()',
        ),
        "'1,2,0'",
      );
    });
  });
}
