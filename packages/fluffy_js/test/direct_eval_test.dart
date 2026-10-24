import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('direct eval sees the local scope', () {
    test('function locals, parameters and block scopes', () {
      expect(
        run('''
          function f(p) {
            let a = 2; const b = 3; var c = 4;
            { let inner = 5; return eval('p + a + b + c + inner'); }
          }
          result = f(1);
        '''),
        '15',
      );
    });

    test('writes reach the caller', () {
      expect(
        run('''
          function f() {
            let n = 1; var s = 'a';
            eval('n += 41; s = s + "b"');
            return n + s;
          }
          result = f();
        '''),
        '42ab',
      );
    });

    test('closures and enclosing functions', () {
      expect(
        run('''
          function outer() {
            let hidden = 'h';
            return function inner(x) {
              let y = 'y';
              return eval('hidden + x + y');
            };
          }
          result = outer()('X');
        '''),
        'hXy',
      );
    });

    test('this, arrow functions and arguments', () {
      expect(
        run('''
          var o = {
            v: 7,
            m() { return eval('this.v'); },
            n() { return (() => eval('this.v + 1'))(); },
            a() { return eval('arguments.length'); },
          };
          result = [o.m(), o.n(), o.a(1, 2, 3)].join();
        '''),
        '7,8,3',
      );
    });

    test('returns the value of the last expression and parses statements', () {
      expect(
        run('''
          function f() {
            let x = 3;
            return [eval('x * 2'), eval('if (x > 2) { x + 100 } else { 0 }'),
              eval('(function (k) { return k + x; })(1)'), String(eval(''))].join('|');
          }
          result = f();
        '''),
        '6|103|4|undefined',
      );
    });

    test('closures made by the evaluated code keep the caller variables', () {
      expect(
        run('''
          function f() {
            let count = 0;
            const inc = eval('(function () { return ++count; })');
            inc(); inc();
            return count;
          }
          result = f();
        '''),
        '2',
      );
    });

    test('a string being built with += is read flat', () {
      expect(
        run('''
          function f() {
            let s = '';
            for (let i = 0; i < 300; i++) { s += 'ab'; }
            const seen = eval('s');
            const grab = eval('(function () { return s; })');
            s += '!';
            return [typeof seen, seen.length, grab().length, grab().slice(-3),
              eval('s += "?"; s.length')].join('|');
          }
          result = f();
        '''),
        'string|600|601|ab!|602',
      );
    });

    test('a declaration that has not run yet is readable and fillable', () {
      expect(
        run('''
          function f() {
            let early = eval('typeof later');
            let later = 5;
            return early + eval('later');
          }
          result = f();
        '''),
        'undefined5',
      );
    });

    test('errors from the evaluated code are catchable', () {
      expect(
        run('''
          function f() {
            let a = 1;
            try { eval('a +'); } catch (e) { return e.name; }
          }
          result = f();
        '''),
        'SyntaxError',
      );
      expect(
        run('''
          function f() { try { eval('missing + 1'); } catch (e) { return e.name; } }
          result = f();
        '''),
        'ReferenceError',
      );
    });

    test('works inside generators and async functions', () {
      expect(
        run('''
          function* g() { let v = 1; yield eval('v + 1'); v = 10; yield eval('v'); }
          result = [...g()].join();
        '''),
        '2,10',
      );
    });
  });

  group('indirect eval stays global', () {
    test('(0, eval) and window.eval do not see locals', () {
      expect(
        run('''
          var g = 'global';
          function f() {
            let g = 'local';
            const indirect = eval;
            return [eval('g'), (0, eval)('g'), indirect('g'),
              globalThis.eval('g')].join();
          }
          result = f();
        '''),
        'local,global,global,global',
      );
    });

    test('a second argument from script code is ignored', () {
      expect(
        run(
          "function f() { let a = 1; return eval('1 + 1', [1, 2]); } result = f();",
        ),
        '2',
      );
    });

    test('top-level eval declares globals', () {
      expect(
        run(
          "eval('var made = 4; function fn() { return 9; }'); result = made + fn();",
        ),
        '13',
      );
    });

    test('non-string arguments pass through', () {
      expect(
        run(
          'function f() { let a = 1; return eval(a) + eval(); } result = f();',
        ),
        'NaN',
      );
      expect(
        run('function f() { let a = 5; return eval(a); } result = f();'),
        '5',
      );
    });
  });
}
