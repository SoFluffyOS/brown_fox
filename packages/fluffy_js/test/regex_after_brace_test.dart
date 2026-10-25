import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source, {int threshold = 96}) {
  final js = JsHarness();
  js.vm.lazyBodyThreshold = threshold;
  return '${js.run(source)}';
}

void main() {
  test('a slash after a brace that ends a statement starts a regex', () {
    const source = '''
      var out = [];
      function f() { return 1; } /^lo|c/.test('complete') && out.push('decl');
      { var x = 1; } /b/.test('b') && out.push('block');
      if (x) { x = 2; } /c/.test('c') && out.push('if');
      (function () {
        // Long enough that its body is skipped at first and parsed later.
        function g() { var t, e; for (t = 0, e = 2; t < e; t++) out.length; } /d/.test('d') && out.push('lazy');
        g();
      })();
      var half = {} / 2, fn = function () {} / 2;
      out.push(typeof half, typeof fn);
      result = out.join();''';
    const expected = 'decl,block,if,lazy,number,number';
    expect(run(source), expected);
    expect(run(source, threshold: 0), expected);
    expect(run(source, threshold: 1 << 30), expected);
  });
}
