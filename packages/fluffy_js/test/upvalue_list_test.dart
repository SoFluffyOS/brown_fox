import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart';

void main() {
  test('every closure keeps its upvalues in a fixed-length list', () {
    // The interpreter loop reads upvalues more than anything but locals; one
    // list class keeps that read a plain indexed load.
    final js = JsHarness();
    js.run(
      '''
      var a = 1;
      function outer() { var b = 2; return function inner() { var c = 3; return () => a + b + c; }; }
      globalThis.none = function () { return 1; };
      globalThis.some = outer()();
      globalThis.evaled = (function () { var d = 4; return eval('(function () { return d; })'); })();''',
    );
    for (final name in const ['none', 'some', 'evaled']) {
      final closure = js.vm.globalObject.lookup(name) as JsClosure;
      expect(
        () => closure.upvalues.add(Cell(null)),
        throwsUnsupportedError,
        reason: name,
      );
    }
    expect(js.run('result = some() + evaled();'), 10);
  });

  test('reading and writing captured variables stays quick', () {
    final ms = best('''
      function make() {
        var n = 0, step = 1, limit = 1000000;
        return function () { while (n < limit) { n = n + step; } return n; };
      }
      result = make()();''');
    report('1M upvalue loop passes', ms);
    expect(ms, lessThan(400));
  });
}
