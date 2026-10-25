import 'package:fluffy_js/src/builtins/realm.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';

/// Shows the interpreter loop, once per isolate, the kinds of values pages
/// hand it, before it runs a page.
///
/// A JIT (debug builds and the test runner the benchmarks use) compiles the
/// loop for the value types it has seen so far and recompiles it when a new
/// one arrives; after twelve such deoptimizations it stops inlining in the
/// loop, after sixteen it gives up optimizing it at all, and a long-lived
/// process that runs many pages gets there (a loop four to ten times
/// slower). Running this short script first, while the loop is still
/// unoptimized and collecting types, halves those recompilations. Ahead of
/// time compiled builds never deoptimize and skip it.
abstract final class JitWarmUp {
  static var _done = false;

  /// Runs the warm-up the first time it is called in an isolate, and tells
  /// whether this call ran it to its end.
  static bool run() {
    if (_done || const bool.fromEnvironment('dart.vm.product')) return false;
    _done = true;
    final vm = Interpreter()..installBuiltins();
    // Bounded: the script loops over a fixed list of values.
    vm.fuel = 1000000;
    try {
      vm.runScript(_script);
      vm.runMicrotasks();
      return true;
    } on Object {
      // A warm-up that fails only leaves the loop as it would have been.
      return false;
    }
  }

  static const String _script = r'''
var warmGlobal = 0;
(function () {
  var values = [0, 1, -1, 2147483648, 4294967296 * 4096, 1.5, -0, NaN, 'a', '', '10', 'é', '\u2014x', '\ud83d\ude00', true, false, null, undefined,
    {}, [], [1, 2], function () {}, Symbol.iterator, 2n, new Map(), /x/, new Date(0), new Uint8Array(2), Object.create(null)];
  (function () { values.push(arguments); })(1, 2);
  var s = ''; s += 'rope'; values.push(s);
  var sink = 0, text = '';
  function each(f) { for (var i = 0; i < values.length; i++) { try { f(values[i], values[(i * 7 + 3) % values.length]); } catch (e) { sink++; } } }
  each(function (a, b) { if (a == b) sink++; if (a === b) sink++; if (a < b) sink++; if (a >= 1) sink++; if (null !== a) sink++; if (typeof a === 'object') sink++; });
  each(function (a, b) { var x = a + b; x = a - 1; x = a * b; x = a / 2; x = a % 3; x = a & b; x = a | 0; x = a << 1; x = a >> 1; x = a >>> 0; x = -a; x = +a; x = !a; x = ~a; x = a ** 2; sink += typeof x === 'number'; });
  each(function (a, b) { var x = a; x++; x--; ++x; text += a; text = text + b; sink += x ? 1 : 0; });
  each(function (a, b) { var o = {p: a, q: b}; o.r = a; o[b] = a; sink += o.p === a; var t = a && a.length; t = a ? a[0] : 0; t = a ? a.x : 0; t = a ? a[1] = b : 0; });
  each(function (a) { if (a !== null && a !== undefined) { for (var k in a) sink++; } if (a && typeof a[Symbol.iterator] === 'function') { for (var v of a) sink++; } });
  each(function (a, b) { sink += a instanceof Object; sink += (typeof b === 'string' && b in {a: 1}); });
  each(function (a) { if (typeof a === 'function') { a(); a.call(null); a.apply(null, [1]); } });

  each(function (a, b) { var r = [a < b, a > b, a <= b, a >= b, a == b, a != b, a === b, a !== b]; sink += r.length; var t = `${a}-${b}`; sink += t.length; });
  each(function (a) { warmGlobal = a; sink += warmGlobal === a; warmGlobal += 1; });
  each(function (a) { if (a !== null && a !== undefined) { var m = a.toString; if (typeof m === 'function') sink += String(a.toString()).length; var l = a.length; sink += l ? 1 : 0; } });
  each(function (a) { var arr = [a, a]; for (var k in arr) sink++; for (var k2 in 'ab') sink++; var e = arr[0]; arr[5] = a; sink += arr.length; var i = 0; while (i < arr.length) { e = arr[i]; i++; } });
  each(function (a, b) { var o = {get x() { return a; }, set x(v) { b = v; }}; o.x = a; sink += o.x === a; var f = o.toString(); });
  class K { constructor(v) { this.v = v; } get g() { return this.v; } set g(x) { this.v = x; } m() { return this.v; } }
  each(function (a) { var k = new K(a); k.g = a; sink += k.g === a; sink += k.m() === a; var arr = [a]; arr.push(a); arr[0] = a; sink += arr.length; });
  each(function (a, b) { switch (a) { case 0: sink++; break; case 1: sink--; break; case 2: break; default: sink += 2; } switch (b) { case 'a': case 'b': case 'c': sink++; } });
  [1, 2].forEach(function (x) { sink += x; }); [1, 'a', null].map(String); Object.keys({a: 1}).filter(Boolean);
  Math.max.apply(null, [1, 2]); Object.prototype.hasOwnProperty.call({}, 'a'); JSON.parse(JSON.stringify({a: [1, 'b', null]}));
  return sink + text.length;
})();
''';
}
