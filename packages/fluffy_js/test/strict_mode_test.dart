import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

/// Each program is a function expression returning a string or number, with
/// what V8 gives for it.
const List<(String, String, String)> _cases = [
  (
    'this-strict',
    r'''(function(){ 'use strict'; return typeof this; })()''',
    r'undefined',
  ),
  ('this-sloppy', r'''(function(){ return typeof this; })()''', r'object'),
  (
    'this-nested-inherits',
    r'''(function(){ 'use strict'; return (function(){ return typeof this; })(); })()''',
    r'undefined',
  ),
  (
    'this-arrow',
    r'''(function(){ 'use strict'; return (() => typeof this)(); })()''',
    r'undefined',
  ),
  (
    'this-call-obj',
    r'''(function(){ 'use strict'; function f(){ return this.v; } return f.call({v: 7}); })()''',
    r'7',
  ),
  (
    'this-not-first-directive',
    r'''(function(){ var a = 1; 'use strict'; return typeof this; })()''',
    r'object',
  ),
  (
    'this-outer-sloppy',
    r'''(function(){ function a(){ 'use strict'; return typeof this; } function b(){ return typeof this; } return a() + ',' + b(); })()''',
    r'undefined,object',
  ),
  (
    'undeclared-strict',
    r'''(function(){ 'use strict'; try { undeclaredVar1 = 1; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'ReferenceError:undeclaredVar1 is not defined',
  ),
  (
    'undeclared-sloppy',
    r'''(function(){ undeclaredVar2 = 1; return typeof undeclaredVar2; })()''',
    r'number',
  ),
  (
    'declared-global-ok',
    r'''(function(){ 'use strict'; globalThis.knownVar3 = 1; knownVar3 = 2; return knownVar3; })()''',
    r'2',
  ),
  (
    'frozen-write',
    r'''(function(){ 'use strict'; var o = Object.freeze({a:1}); try { o.a = 2; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"TypeError:Cannot assign to read only property 'a' of object '#<Object>'",
  ),
  (
    'frozen-write-sloppy',
    r'''(function(){ var o = Object.freeze({a:1}); o.a = 2; return o.a; })()''',
    r'1',
  ),
  (
    'frozen-add',
    r'''(function(){ 'use strict'; var o = Object.freeze({a:1}); try { o.b = 2; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'TypeError:Cannot add property b, object is not extensible',
  ),
  (
    'prototype-after-set-prototype-of-class',
    r'''(function(){ 'use strict'; class A{}; function B(){}; Object.setPrototypeOf(B, A); B.prototype = Object.create(A.prototype); return String(Object.getPrototypeOf(B.prototype) === A.prototype && B.hasOwnProperty('prototype')); })()''',
    r'true',
  ),
  (
    'prototype-after-set-prototype-of-native',
    r'''(function(){ 'use strict'; function E(){}; Object.setPrototypeOf(E, Error); E.prototype = Object.create(Error.prototype); return String(new E() instanceof Error); })()''',
    r'true',
  ),
  (
    'prototype-typescript-extends',
    r'''(function(){ 'use strict'; var extendStatics = Object.setPrototypeOf; function __extends(d, b) { extendStatics(d, b); function __() { this.constructor = d; } d.prototype = b === null ? Object.create(b) : (__.prototype = b.prototype, new __()); } class Base { hi() { return 'hi'; } } function D() {} __extends(D, Base); return new D().hi() + ':' + (D.prototype.constructor === D); })()''',
    r'hi:true',
  ),
  (
    'prototype-inherited-from-function',
    r'''(function(){ 'use strict'; function F(){}; var G = Object.create(F); try { G.prototype = 1; return 'set:' + G.hasOwnProperty('prototype'); } catch (e) { return e.name; } })()''',
    r'set:true',
  ),
  (
    'prototype-after-set-prototype-of-locked',
    r'''(function(){ 'use strict'; function A(){}; A.prototype.hi = function(){ return 'hi'; }; Object.defineProperty(A, 'prototype', {writable: false}); function B(){}; Object.setPrototypeOf(B, A); try { B.prototype = 1; return 'ok:' + B.prototype; } catch (e) { return e.message; } })()''',
    r'ok:1',
  ),
  (
    'prototype-after-proto-of-locked',
    r'''(function(){ 'use strict'; var A = function(){}; A.prototype.hi = function(){ return 'hi'; }; A.extra = 1; Object.defineProperty(A, 'prototype', {writable: false}); var B = function t(){}; B.__proto__ = A; try { B.prototype = Object.create(A.prototype); return 'ok:' + B.hasOwnProperty('prototype') + ':' + new B().hi(); } catch (e) { return e.message; } })()''',
    r'ok:true:hi',
  ),
  (
    'nonext-add',
    r'''(function(){ 'use strict'; var o = Object.preventExtensions({a:1}); try { o.b = 2; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'TypeError:Cannot add property b, object is not extensible',
  ),
  (
    'sealed-add',
    r'''(function(){ 'use strict'; var o = Object.seal({a:1}); o.a = 5; try { o.b = 2; return 'no'; } catch (e) { return e.name + ':' + e.message + ':' + o.a; } })()''',
    r'TypeError:Cannot add property b, object is not extensible:5',
  ),
  (
    'readonly-define',
    r'''(function(){ 'use strict'; var o = {}; Object.defineProperty(o, 'k', {value: 1}); try { o.k = 2; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"TypeError:Cannot assign to read only property 'k' of object '#<Object>'",
  ),
  (
    'getter-only',
    r'''(function(){ 'use strict'; var o = { get x(){ return 1; } }; try { o.x = 2; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'TypeError:Cannot set property x of #<Object> which has only a getter',
  ),
  (
    'getter-only-sloppy',
    r'''(function(){ var o = { get x(){ return 1; } }; o.x = 2; return o.x; })()''',
    r'1',
  ),
  (
    'setter-ok',
    r'''(function(){ 'use strict'; var o = { _v: 0, set v(x){ this._v = x; } }; o.v = 4; return o._v; })()''',
    r'4',
  ),
  (
    'delete-frozen',
    r'''(function(){ 'use strict'; var o = Object.freeze({a:1}); try { delete o.a; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"TypeError:Cannot delete property 'a' of #<Object>",
  ),
  (
    'delete-frozen-sloppy',
    r'''(function(){ var o = Object.freeze({a:1}); return delete o.a; })()''',
    r'false',
  ),
  (
    'delete-ok',
    r'''(function(){ 'use strict'; var o = {a:1}; return delete o.a; })()''',
    r'true',
  ),
  (
    'delete-missing',
    r'''(function(){ 'use strict'; var o = Object.freeze({a:1}); return delete o.zzz; })()''',
    r'true',
  ),
  (
    'prim-string-prop',
    r'''(function(){ 'use strict'; try { 'abc'.x = 1; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"TypeError:Cannot create property 'x' on string 'abc'",
  ),
  (
    'prim-number-prop',
    r'''(function(){ 'use strict'; try { (5).y = 1; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"TypeError:Cannot create property 'y' on number '5'",
  ),
  (
    'prim-bool-prop',
    r'''(function(){ 'use strict'; try { true.y = 1; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"TypeError:Cannot create property 'y' on boolean 'true'",
  ),
  (
    'prim-string-index',
    r'''(function(){ 'use strict'; try { 'abc'[0] = 'z'; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"TypeError:Cannot assign to read only property '0' of string 'abc'",
  ),
  (
    'prim-string-length',
    r'''(function(){ 'use strict'; try { 'abc'.length = 1; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"TypeError:Cannot assign to read only property 'length' of string 'abc'",
  ),
  (
    'prim-sloppy',
    r'''(function(){ 'abc'.x = 1; (5).y = 2; return 'fine'; })()''',
    r'fine',
  ),
  (
    'frozen-array-index',
    r'''(function(){ 'use strict'; var a = Object.freeze([1,2]); try { a[0] = 9; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"TypeError:Cannot assign to read only property '0' of object '[object Array]'",
  ),
  (
    'frozen-array-sloppy',
    r'''(function(){ var a = Object.freeze([1,2]); a[0] = 9; return a[0]; })()''',
    r'1',
  ),
  (
    'compound-frozen',
    r'''(function(){ 'use strict'; var o = Object.freeze({n:1}); try { o.n += 1; return 'no'; } catch (e) { return e.name; } })()''',
    r'TypeError',
  ),
  (
    'update-frozen',
    r'''(function(){ 'use strict'; var o = Object.freeze({n:1}); try { o.n++; return 'no'; } catch (e) { return e.name; } })()''',
    r'TypeError',
  ),
  (
    'elem-frozen',
    r'''(function(){ 'use strict'; var o = Object.freeze({n:1}); var k = 'n'; try { o[k] = 5; return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"TypeError:Cannot assign to read only property 'n' of object '#<Object>'",
  ),
  (
    'class-strict-this',
    r'''(function(){ class A { m(){ return typeof this; } } var f = new A().m; return f(); })()''',
    r'undefined',
  ),
  (
    'class-frozen-write',
    r'''(function(){ class A { w(o){ o.a = 2; } } try { new A().w(Object.freeze({a:1})); return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r"TypeError:Cannot assign to read only property 'a' of object '#<Object>'",
  ),
  (
    'class-getter-only',
    r'''(function(){ class A { get v(){ return 1; } set2(){ this.v = 2; } } try { new A().set2(); return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'TypeError:Cannot set property v of #<A> which has only a getter',
  ),
  (
    'class-undeclared',
    r'''(function(){ class A { m(){ undeclaredVar4 = 1; } } try { new A().m(); return 'no'; } catch (e) { return e.name + ':' + e.message; } })()''',
    r'ReferenceError:undeclaredVar4 is not defined',
  ),
  (
    'class-ctor-this',
    r'''(function(){ class A { constructor(){ this.x = 1; } } return new A().x; })()''',
    r'1',
  ),
  (
    'func-ctor-sloppy',
    r'''(function(){ var f = new Function('return typeof this'); return f(); })()''',
    r'object',
  ),
  (
    'func-ctor-strict',
    r'''(function(){ var f = new Function("'use strict'; return typeof this"); return f(); })()''',
    r'undefined',
  ),
  (
    'with-strict',
    r'''(function(){ try { new Function("'use strict'; with ({}) {}"); return 'no'; } catch (e) { return e.name; } })()''',
    r'SyntaxError',
  ),
  (
    'generator-this',
    r'''(function(){ 'use strict'; function* g(){ yield typeof this; } return g().next().value; })()''',
    r'undefined',
  ),
  (
    'method-extract',
    r'''(function(){ 'use strict'; var o = { m(){ return typeof this; } }; var f = o.m; return f(); })()''',
    r'undefined',
  ),
  (
    'setTimeout-like-callback',
    r'''(function(){ 'use strict'; function run(cb){ return cb(); } return run(function(){ return typeof this; }); })()''',
    r'undefined',
  ),
  (
    'apply-null',
    r'''(function(){ 'use strict'; function f(){ return this; } return String(f.apply(null)) + String(f.call(undefined)); })()''',
    r'nullundefined',
  ),
  (
    'apply-primitive',
    r'''(function(){ 'use strict'; function f(){ return typeof this; } return f.call(5) + ',' + f.call('s'); })()''',
    r'number,string',
  ),
  (
    'sloppy-apply-null',
    r'''(function(){ function f(){ return this === globalThis; } return f.call(null); })()''',
    r'true',
  ),
  (
    'nested-func-decl-inherit',
    r'''(function(){ 'use strict'; function a(){ function b(){ return typeof this; } return b(); } return a(); })()''',
    r'undefined',
  ),
  (
    'arrow-in-sloppy',
    r'''(function(){ var f = () => typeof this; return f.call(1); })()''',
    r'object',
  ),
  (
    'directive-with-semicolon-newline',
    r'''(function(){
 'use strict'
 return typeof this; })()''',
    r'undefined',
  ),
  (
    'directive-double-quote',
    r'''(function(){ "use strict"; return typeof this; })()''',
    r'undefined',
  ),
  (
    'directive-after-other-string',
    r'''(function(){ 'other'; 'use strict'; return typeof this; })()''',
    r'undefined',
  ),
  (
    'not-a-directive-expr',
    r'''(function(){ ('use strict'); return typeof this; })()''',
    r'object',
  ),
  (
    'not-a-directive-concat',
    r'''(function(){ 'use ' + 'strict'; return typeof this; })()''',
    r'object',
  ),
  (
    'escaped-directive',
    r'''(function(){ 'use\x20strict'; return typeof this; })()''',
    r'object',
  ),
  (
    'strict-getter-on-proto',
    r'''(function(){ 'use strict'; var p = { get v(){ return 1; } }; var o = Object.create(p); try { o.v = 2; return 'no'; } catch (e) { return e.name; } })()''',
    r'TypeError',
  ),
  (
    'strict-inherited-readonly',
    r'''(function(){ 'use strict'; var p = Object.defineProperty({}, 'r', {value: 1}); var o = Object.create(p); try { o.r = 2; return 'no'; } catch (e) { return e.name; } })()''',
    r'TypeError',
  ),
];

String _run(String source, {required int threshold}) {
  final js = JsHarness();
  js.vm.lazyBodyThreshold = threshold;
  js.vm.runScript('var result;');
  return js.run('result = $source').toString();
}

void main() {
  group('strict mode', () {
    for (final (name, source, expected) in _cases) {
      test(name, () {
        expect(_run(source, threshold: 1 << 30), expected, reason: 'eager');
        expect(_run(source, threshold: 0), expected, reason: 'lazy');
      });
    }

    test(
      'a directive at the top of a script makes the whole script strict',
      () {
        final js = JsHarness();
        final value = js.run('''
        'use strict';
        var result, log = [];
        try { undeclaredAtTop = 1; log.push('no'); } catch (e) { log.push(e.name); }
        function plain() { return typeof this; }
        log.push(plain());
        try { Object.freeze({a: 1}).a = 2; log.push('no'); } catch (e) { log.push(e.name); }
        result = log.join();
      ''');
        expect(value, 'ReferenceError,undefined,TypeError');
      },
    );

    test('a script without the directive stays sloppy', () {
      final js = JsHarness();
      final value = js.run('''
        function plain() { return typeof this; }
        undeclaredSloppy = 1;
        result = plain() + ',' + typeof undeclaredSloppy;
      ''');
      expect(value, 'object,number');
    });

    test('module code is strict', () {
      final dom = DomHarness(
        '<html><head><script type="module" src="main.js"></script></head></html>',
        scripts: {
          'main.js':
              'function f() { return typeof this; } '
              'try { undeclaredInModule = 1; } catch (e) { console.log(e.name); } '
              'console.log(f());',
        },
      ).load();
      expect(dom.logs, ['ReferenceError', 'undefined']);
    });

    test(
      'a body that opens with the directive inside a lazily parsed function',
      () {
        final js = JsHarness();
        js.vm.lazyBodyThreshold = 0;
        expect(
          js.run('''
          function strictOne() { 'use strict'; return typeof this; }
          function sloppyOne() { return typeof this; }
          result = strictOne() + ',' + sloppyOne();
        '''),
          'undefined,object',
        );
      },
    );
  });
}
