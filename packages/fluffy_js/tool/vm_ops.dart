// Cost of single operations in nanoseconds per loop iteration; subtract the
// empty loop to get the operation itself. Run it compiled (`dart compile exe`)
// to see what a release build does.
import 'dart:io';

import 'package:fluffy_js/testing/js_harness.dart';

void main() {
  final cases = <String, String>{
    'empty loop': 'for (var i = 0; i < 3000000; i++) {}',
    'x = i': 'var x; for (var i = 0; i < 3000000; i++) { x = i; }',
    's += i': 'var s = 0; for (var i = 0; i < 3000000; i++) { s += i; }',
    's = s + i * 2':
        'var s = 0; for (var i = 0; i < 3000000; i++) { s = s + i * 2; }',
    'f() empty': 'function f() {} for (var i = 0; i < 3000000; i++) { f(); }',
    'f(i) return':
        'function f(a) { return a; } for (var i = 0; i < 3000000; i++) { f(i); }',
    'o.x get':
        'var o = {x: 1}, x; for (var i = 0; i < 3000000; i++) { x = o.x; }',
    'o.x = i': 'var o = {x: 1}; for (var i = 0; i < 3000000; i++) { o.x = i; }',
    'o.m()': 'var o = {m() {}}; for (var i = 0; i < 3000000; i++) { o.m(); }',
    'this.n++':
        'var o = {n: 0, m() { this.n++; }}; for (var i = 0; i < 3000000; i++) { o.m(); }',
    'a[i&7] get':
        'var a = [1,2,3,4,5,6,7,8], x; for (var i = 0; i < 3000000; i++) { x = a[i & 7]; }',
    'a[i&7] = i':
        'var a = [1,2,3,4,5,6,7,8]; for (var i = 0; i < 3000000; i++) { a[i & 7] = i; }',
    'i < n && ...':
        'var c = 0; for (var i = 0; i < 3000000; i++) { if (i % 3 == 0) c++; }',
    'x * 1.5 (double)':
        'var x = 0; for (var i = 0; i < 3000000; i++) { x = i * 1.5; }',
    'x / 3': 'var x = 0; for (var i = 0; i < 3000000; i++) { x = i / 3; }',
    '{} alloc': 'var o; for (var i = 0; i < 3000000; i++) { o = {}; }',
    '[] alloc': 'var o; for (var i = 0; i < 3000000; i++) { o = []; }',
    'closure alloc':
        'var o; for (var i = 0; i < 3000000; i++) { o = () => i; }',
    'new F':
        'function F() {} var o; for (var i = 0; i < 1000000; i++) { o = new F(); }',
    'Math.abs(i)':
        'var x; for (var i = 0; i < 3000000; i++) { x = Math.abs(i); }',
    '"s".length':
        'var s = "hello", x; for (var i = 0; i < 3000000; i++) { x = s.length; }',
    's.charCodeAt(0)':
        'var s = "hello", x; for (var i = 0; i < 3000000; i++) { x = s.charCodeAt(1); }',
    'arr.push/pop':
        'var a = []; for (var i = 0; i < 3000000; i++) { a.push(i); a.pop(); }',
    'try{}':
        'var x = 0; for (var i = 0; i < 3000000; i++) { try { x++; } catch (e) {} }',
  };
  for (final entry in cases.entries) {
    var best = double.infinity;
    for (var round = 0; round < 5; round++) {
      final js = JsHarness();
      js.vm.fuel = 1 << 60;
      final w = Stopwatch()..start();
      js.run('(function () {${entry.value}})();');
      final ms = w.elapsedMicroseconds / 1000;
      if (round > 0 && ms < best) best = ms;
    }
    final per = entry.key == 'new F' ? 1000000 : 3000000;
    stdout.writeln(
      '${entry.key.padRight(20)} ${(best * 1e6 / per).toStringAsFixed(1).padLeft(7)} ns/iter',
    );
  }
}
