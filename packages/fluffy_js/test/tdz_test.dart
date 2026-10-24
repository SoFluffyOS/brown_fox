import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/src/compiler/compiler.dart';
import 'package:fluffy_js/src/compiler/opcodes.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

/// Each program is a function expression returning a string or number, with
/// what V8 gives for it.
const List<(String, String, String)> _cases = [
  (
    'read-before-let',
    r'''(function(){ try { x; let x = 1; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"ReferenceError:Cannot access 'x' before initialization",
  ),
  (
    'read-before-const',
    r'''(function(){ try { return y + 1; const y = 2; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"ReferenceError:Cannot access 'y' before initialization",
  ),
  (
    'typeof-tdz',
    r'''(function(){ try { return typeof z; let z; } catch (e) { return e.name; } })()''',
    r'ReferenceError',
  ),
  (
    'typeof-undeclared',
    r'''(function(){ return typeof nothingHere; })()''',
    r'undefined',
  ),
  (
    'assign-before',
    r'''(function(){ try { a = 1; let a; return 'no'; } catch (e) { return e.name; } })()''',
    r'ReferenceError',
  ),
  (
    'self-init',
    r'''(function(){ try { let q = q + 1; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"ReferenceError:Cannot access 'q' before initialization",
  ),
  (
    'class-before',
    r'''(function(){ try { new K(); class K {} return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"ReferenceError:Cannot access 'K' before initialization",
  ),
  (
    'class-after',
    r'''(function(){ class K { m(){ return 5; } } return new K().m(); })()''',
    r'5',
  ),
  (
    'hoisted-early',
    r'''(function(){ try { f(); let x = 1; function f(){ return x; } return 'no'; } catch (e) { return e.name; } })()''',
    r'ReferenceError',
  ),
  (
    'hoisted-late',
    r'''(function(){ let x = 7; function f(){ return x; } return f(); })()''',
    r'7',
  ),
  (
    'hoisted-late2',
    r'''(function(){ function f(){ return x; } let x = 7; return f(); })()''',
    r'7',
  ),
  (
    'hoisted-mutual',
    r'''(function(){ function a(){ return b() + x; } function b(){ return 1; } const x = 10; return a(); })()''',
    r'11',
  ),
  (
    'closure-early',
    r'''(function(){ var f = () => v; try { f(); } catch (e) { var r1 = e.name; } let v = 3; return r1 + ':' + f(); })()''',
    r'ReferenceError:3',
  ),
  (
    'closure-late',
    r'''(function(){ let v = 3; var f = () => v; return f(); })()''',
    r'3',
  ),
  (
    'loop-closures',
    r'''(function(){ var fs = []; for (let i = 0; i < 3; i++) { let j = i * 2; fs.push(() => i + j); } return fs.map(f => f()).join(); })()''',
    r'0,3,6',
  ),
  (
    'loop-reentry',
    r'''(function(){ var out = []; for (var k = 0; k < 3; k++) { try { if (k > 0) { w; } out.push('ok'); } catch (e) { out.push(e.name); } let w = k; } return out.join(); })()''',
    r'ok,ReferenceError,ReferenceError',
  ),
  (
    'switch-cross',
    r'''(function(){ try { switch (2) { case 1: let s = 1; break; case 2: return s; } } catch (e) { return e.name; } })()''',
    r'ReferenceError',
  ),
  (
    'switch-same',
    r'''(function(){ switch (1) { case 1: let s = 5; return s; case 2: return 0; } })()''',
    r'5',
  ),
  (
    'switch-fall',
    r'''(function(){ var r = []; switch (1) { case 1: let s = 5; r.push(s); case 2: r.push(s); } return r.join(); })()''',
    r'5,5',
  ),
  (
    'destructure-default',
    r'''(function(){ let {a, b = a} = {a: 4}; return a + b; })()''',
    r'8',
  ),
  (
    'destructure-tdz',
    r'''(function(){ try { let [p = q, q] = []; return 'no'; } catch (e) { return e.name; } })()''',
    r'ReferenceError',
  ),
  (
    'nested-fn-read',
    r'''(function(){ let z = 1; function g(){ function h(){ return z; } return h(); } return g(); })()''',
    r'1',
  ),
  (
    'nested-early',
    r'''(function(){ try { (function(){ return deep; })(); let deep = 1; } catch (e) { return e.name; } })()''',
    r'ReferenceError',
  ),
  (
    'generator',
    r'''(function(){ function* gen(){ try { yield t; } catch (e) { yield e.name; } let t = 1; } return [...gen()].join(); })()''',
    r'ReferenceError',
  ),
  (
    'const-assign-ok',
    r'''(function(){ const c = 1; try { c = 2; } catch (e) { return e.name; } })()''',
    r'TypeError',
  ),
  (
    'block-shadow',
    r'''(function(){ let x = 'outer'; { try { x; } catch (e) { var r = e.name; } let x = 'inner'; } return r + ':' + x; })()''',
    r'ReferenceError:outer',
  ),
  (
    'for-let-closure',
    r'''(function(){ var r = []; for (let i = 0; i < 2; i++) { r.push(() => i); } return r.map(f => f()).join(); })()''',
    r'0,1',
  ),
  (
    'for-of-let',
    r'''(function(){ var r = []; for (const v of [1,2]) { r.push(() => v); } return r.map(f => f()).join(); })()''',
    r'1,2',
  ),
  (
    'catch-param',
    r'''(function(){ try { throw 1; } catch (e) { let n = e + 1; return n; } })()''',
    r'2',
  ),
  (
    'class-static-early',
    r'''(function(){ try { class A { static x = B.y; } class B { static y = 1; } return 'no'; } catch (e) { return e.name; } })()''',
    r'ReferenceError',
  ),
  (
    'class-extends-self',
    r'''(function(){ try { class A extends A {} return 'no'; } catch (e) { return e.name; } })()''',
    r'ReferenceError',
  ),
  (
    'arrow-default-param',
    r'''(function(){ var f = (a, b = () => a) => b(); return f(9); })()''',
    r'9',
  ),
  (
    'async-order',
    r'''(function(){ var log = []; (async function(){ try { await 1; log.push(w); } catch (e) { log.push(e.name); } let w = 1; })(); return 'sync'; })()''',
    r'sync',
  ),
  (
    'label-break',
    r'''(function(){ var r = ''; a: { r += '1'; break a; let z = 2; } return r; })()''',
    r'1',
  ),
  (
    'typeof-after',
    r'''(function(){ let t = 1; return typeof t; })()''',
    r'number',
  ),
  (
    'update-tdz',
    r'''(function(){ try { c++; let c = 0; return 'no'; } catch (e) { return e.name; } })()''',
    r'ReferenceError',
  ),
  (
    'compound-tdz',
    r'''(function(){ try { s += 'a'; let s = ''; return 'no'; } catch (e) { return e.name; } })()''',
    r'ReferenceError',
  ),
  (
    'closure-called-late',
    r'''(function(){ var f; { f = () => y; let y = 4; } return f(); })()''',
    r'4',
  ),
  (
    'fn-in-block-early',
    r'''(function(){ var r; { try { r = g(); } catch (e) { r = e.name; } let y = 1; function g(){ return y; } } return r; })()''',
    r'ReferenceError',
  ),
  (
    'fn-in-block-late',
    r'''(function(){ var r; { let y = 1; function g(){ return y; } r = g(); } return r; })()''',
    r'1',
  ),
  (
    'recursion',
    r'''(function(){ const fib = n => n < 2 ? n : fib(n-1) + fib(n-2); return fib(10); })()''',
    r'55',
  ),
  (
    'recursion-decl',
    r'''(function(){ function fib(n){ return n < 2 ? n : fib(n-1) + fib(n-2); } const k = fib(10); return k; })()''',
    r'55',
  ),
  (
    'multi-decl',
    r'''(function(){ let a = 1, b = a + 1, c = b + 1; return [a,b,c].join(); })()''',
    r'1,2,3',
  ),
  (
    'multi-decl-tdz',
    r'''(function(){ try { let a = b, b = 1; return 'no'; } catch (e) { return e.name; } })()''',
    r'ReferenceError',
  ),
  (
    'getter-early',
    r'''(function(){ var o = { get v(){ return val; } }; try { o.v; } catch (e) { var r = e.name; } let val = 2; return r + o.v; })()''',
    r'ReferenceError2',
  ),
  (
    'iife-order',
    r'''(function(){ var r = []; var f = function(){ return typeof late; }; try { f(); } catch (e) { r.push(e.name); } let late = 1; r.push(f()); return r.join(); })()''',
    r'ReferenceError,number',
  ),
];

String _run(String source, {required int threshold}) {
  final js = JsHarness();
  js.vm.lazyBodyThreshold = threshold;
  js.vm.runScript('var result;');
  return js.run('result = $source').toString();
}

void main() {
  group('temporal dead zone', () {
    for (final (name, source, expected) in _cases) {
      test(name, () {
        expect(_run(source, threshold: 1 << 30), expected, reason: 'eager');
        expect(_run(source, threshold: 0), expected, reason: 'lazy');
      });
    }
  });

  group('modules', () {
    test('an export read before its declaration ran is a ReferenceError', () {
      final dom = DomHarness(
        '<html><head><script type="module" src="main.js"></script></head></html>',
        scripts: {
          'main.js': 'import "./a.js";',
          'a.js':
              'import { bv } from "./b.js"; export const av = 1; console.log("a", bv);',
          'b.js':
              'import { av } from "./a.js"; try { console.log("b sees", av); } '
              'catch (e) { console.log("b", e.name, e.message); } export const bv = 2;',
        },
      ).load();
      expect(dom.logs, [
        "b ReferenceError Cannot access 'av' before initialization",
        'a 2',
      ]);
      expect(dom.reports, isEmpty);
    });

    test('exports read after the module ran see their values', () {
      final dom = DomHarness(
        '<html><head><script type="module" src="main.js"></script></head></html>',
        scripts: {
          'main.js':
              'import { n, bump } from "./c.js"; bump(); console.log(n);',
          'c.js': 'export let n = 1; export function bump() { n += 1; }',
        },
      ).load();
      expect(dom.logs, ['2']);
      expect(dom.reports, isEmpty);
    });
  });

  group('checks only where needed', () {
    List<FunctionTemplate> compile(String source) {
      final program = Parser(source).parseProgram();
      return Compiler(source).compileProgram(program).functions;
    }

    bool checks(String source) => compile(
      source,
    ).any((function) => function.code.contains(Op.loadSpecial));

    test('variables declared before use have no checks and no extra code', () {
      const withLet =
          'function f(a) { let x = a + 1; const y = x * 2; if (y > 3) { let z = y; return z; } return x; }';
      final withVar = withLet
          .replaceAll('let ', 'var ')
          .replaceAll('const ', 'var ');
      expect(checks(withLet), isFalse);
      expect(
        compile(withLet).single.code.length,
        compile(withVar).single.code.length,
      );
    });

    test('closures made after the declaration need no checks', () {
      expect(
        checks('function f(a) { let x = a; const g = () => x; return g; }'),
        isFalse,
      );
      expect(
        checks(
          'function f(a) { const x = a; function g() { return x; } return g(); }',
        ),
        isFalse,
      );
    });

    test('a hoisted function named only after the declaration needs none', () {
      expect(
        checks(
          'function f() { function g() { return x; } const x = 1; return g(); }',
        ),
        isFalse,
      );
    });

    test('a read before the declaration is checked', () {
      expect(
        checks('function f() { try { x; } catch (e) {} let x = 1; }'),
        isTrue,
      );
    });

    test('a hoisted function named before the declaration is checked', () {
      expect(
        checks('function f() { g(); let x = 1; function g() { return x; } }'),
        isTrue,
      );
    });

    test('a closure made before the declaration is checked', () {
      expect(
        checks('function f() { const g = () => x; let x = 1; return g; }'),
        isTrue,
      );
    });
  });
}
