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

  group('symbols', () {
    test('implicit conversion to a string is a TypeError, String() is not', () {
      expect(
        eval(r'''
          const out = [];
          try { Symbol() + '' } catch (e) { out.push(e.name) }
          try { `${Symbol()}` } catch (e) { out.push(e.name) }
          out.push(String(Symbol('q')), Symbol('r').toString());
          result = out.join();
        '''),
        "'TypeError,TypeError,Symbol(q),Symbol(r)'",
      );
    });

    test('Symbol.hasInstance customizes instanceof', () {
      expect(
        eval(
          'result = 1 instanceof class { static [Symbol.hasInstance](x) { return x === 1 } }',
        ),
        'true',
      );
    });

    test('Symbol.isConcatSpreadable', () {
      expect(
        eval('''
          const a = [3]; a[Symbol.isConcatSpreadable] = false;
          result = [[1].concat({ length: 1, 0: 'x', [Symbol.isConcatSpreadable]: true }).length, [1].concat(a).length].join();
        '''),
        "'2,2'",
      );
    });

    test('object rest and spread copy symbol keys', () {
      expect(
        eval('''
          const s = Symbol('k');
          const { a, ...r } = { a: 1, [s]: 2, b: 3 };
          const c = { ...{ [s]: 5, z: 1 } };
          result = [r[s], c[s]].join();
        '''),
        "'2,5'",
      );
    });
  });

  group('literals', () {
    test('legacy octal numbers and escapes', () {
      expect(
        eval(
          r'''result = [017, 08, 09.5, 0, 0o17, '\101', '\0'.charCodeAt(0), '\x41'].join()''',
        ),
        "'15,8,9.5,0,15,A,0,A'",
      );
    });

    test('a tagged template site hands over one frozen strings array', () {
      expect(
        eval('''
          const tag = s => s;
          const site = () => tag`a\${1}b`;
          const first = site();
          result = [first === site(), Object.isFrozen(first), Object.isFrozen(first.raw), Object.keys(first).join(), first.raw.join('|')].join();
        '''),
        "'true,true,true,0,1,a|b'",
      );
    });
  });

  group('errors and JSON', () {
    test('Error statics', () {
      expect(
        eval(
          'result = [Error.stackTraceLimit, Error.isError(new Error()), Error.isError({})].join()',
        ),
        "'10,true,false'",
      );
    });

    test('JSON.stringify escapes lone surrogates', () {
      expect(
        eval(
          r"result = [JSON.stringify('\ud800'), JSON.stringify('x\ud83d\ude00').length].join()",
        ),
        "'\"\\\\ud800\",5'",
      );
    });

    test('BigInt accepts very large whole doubles', () {
      expect(eval('result = BigInt(Number.MAX_VALUE) > 0n'), 'true');
    });

    test('a function lists its own length, name and prototype', () {
      expect(
        eval(
          'result = Object.getOwnPropertyNames(function () {}).sort().join()',
        ),
        "'length,name,prototype'",
      );
    });
  });

  group('functions declared in blocks', () {
    test('also set a var of the enclosing function when reached', () {
      expect(
        eval('''
          function f1() { var before = typeof x2; { function x2() { return 1 } } return [before, typeof x2, x2()].join() }
          function f2(c) { if (c) { function g() { return 'g' } } return typeof g }
          function f3() { { function h() { return 1 } } { function h() { return 2 } } return h() }
          result = [f1(), f2(true), f2(false), f3()].join('|');
        '''),
        "'undefined,function,1|function|undefined|2'",
      );
    });

    test(
      'a parameter of the same name wins, and script blocks reach the global',
      () {
        expect(
          eval('''
          function f4(a) { { function a() {} } return typeof a }
          { function top1() { return 't' } }
          result = [f4(5), typeof top1].join();
        '''),
          "'number,function'",
        );
      },
    );
  });

  group('class source text', () {
    test('toString shows the whole class', () {
      expect(
        eval('''
          class A { m() {} constructor(x) { this.x = x } }
          const B = class extends A {};
          result = [A.toString(), B.toString(), /^class\\s/.test(String(A))].join('|');
        '''),
        "'class A { m() {} constructor(x) { this.x = x } }|class extends A {}|true'",
      );
    });
  });
}
