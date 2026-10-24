import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness('<html></html>').show(source);

void main() {
  group('super property assignment', () {
    test('runs the parent setter with this', () {
      expect(
        eval('''
          class A { set v(x) { this._v = x } get v() { return this._v } }
          class B extends A { set v(x) { super.v = x * 2 } get v() { return super.v } }
          const b = new B(); b.v = 5;
          result = b.v;
        '''),
        '10',
      );
    });

    test('a plain parent property lands on this', () {
      expect(
        eval('''
          class A {}
          class C extends A { m() { super.plain = 4; return this.plain } }
          result = new C().m();
        '''),
        '4',
      );
    });
  });

  group('destructuring iterators', () {
    test(
      'an array pattern reads only what it needs from an endless iterator',
      () {
        expect(
          eval('''
          const log = [];
          function* g() { let i = 0; try { while (true) yield i++ } finally { log.push('closed') } }
          const [a, b, c] = g();
          result = [a, b, c, log.join()].join();
        '''),
          "'0,1,2,closed'",
        );
      },
    );

    test('a rest element still takes everything', () {
      expect(
        eval(
          'const [first, ...rest] = new Set([1, 2, 3]); result = [first, rest.join("-")].join()',
        ),
        "'1,2-3'",
      );
    });
  });

  group('arguments', () {
    test('is array-like but not an Array', () {
      expect(
        eval('''
          function f(a) {
            return [Object.prototype.toString.call(arguments), Array.isArray(arguments), arguments.length, [...arguments].join(), Array.prototype.slice.call(arguments, 1).join(), typeof arguments.slice, arguments.callee === f, [].concat(arguments).length].join('|');
          }
          result = f(1, 2, 3);
        '''),
        "'[object Arguments]|false|3|1,2,3|2,3|undefined|true|1'",
      );
    });
  });

  group('generator objects', () {
    test('inherit from the prototype of their function', () {
      expect(
        eval('''
          const g = function* () { yield 1 };
          const it = g();
          result = [Object.getPrototypeOf(it) === g.prototype, it instanceof g, Object.prototype.toString.call(it), [...it].join()].join();
        '''),
        "'true,true,[object Generator],1'",
      );
    });
  });

  group('classes', () {
    test('methods and accessors are not enumerable, fields are', () {
      expect(
        eval('''
          class A { static a = 1; static m() {} get g() { return 1 } n() {} f = 2 }
          const seen = [];
          for (const k in new A()) seen.push(k);
          result = [Object.keys(A).join(), Object.getOwnPropertyDescriptor(A.prototype, 'g').enumerable, seen.join()].join('|');
        '''),
        "'a|false|f'",
      );
    });
  });

  group('arrays', () {
    test('an array that contains itself joins as empty', () {
      expect(
        eval(
          "const a = [1, 2]; a.push(a); result = [a.join('-'), String(a)].join('|')",
        ),
        "'1-2-|1,2,'",
      );
    });

    test('Array.from passes thisArg to the mapper', () {
      expect(
        eval(
          'result = Array.from({ length: 3 }, function (_, i) { return this.m * i }, { m: 2 }).join()',
        ),
        "'0,2,4'",
      );
    });
  });

  group('legacy accessors and errors', () {
    test('__defineGetter__ and friends', () {
      expect(
        eval('''
          const o = {};
          o.__defineGetter__('z', function () { return 9 });
          o.__defineSetter__('z', function (v) { this.w = v });
          o.z = 3;
          result = [o.z, o.w, typeof o.__lookupGetter__('z'), typeof o.__lookupSetter__('nope')].join();
        '''),
        "'9,3,function,undefined'",
      );
    });

    test('parse errors are SyntaxError, selector errors are DOMException', () {
      expect(
        eval('''
          const out = [];
          try { JSON.parse('undefined') } catch (e) { out.push(e instanceof SyntaxError, e.constructor.name) }
          try { document.querySelector('<<') } catch (e) { out.push(e instanceof DOMException, e.name, e.code, e instanceof SyntaxError) }
          result = out.join();
        '''),
        "'true,SyntaxError,true,SyntaxError,12,false'",
      );
    });

    test('Object.defineProperty on a proxy reaches the trap', () {
      expect(
        eval('''
          const target = {};
          const p = new Proxy(target, { defineProperty(t, k, d) { t.touched = k; return Reflect.defineProperty(t, k, d) } });
          Object.defineProperty(p, 'q', { value: 1 });
          result = [target.touched, target.q].join();
        '''),
        "'q,1'",
      );
    });
  });

  group('typeof on the global object', () {
    test('sees the value behind an accessor', () {
      expect(
        eval(
          'result = [typeof scrollX, typeof innerWidth, typeof undefinedThing, typeof document].join()',
        ),
        "'number,number,undefined,object'",
      );
    });
  });
}
