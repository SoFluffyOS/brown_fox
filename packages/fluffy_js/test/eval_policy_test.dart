import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

const _directive = "script-src 'self'";

DomHarness _refusing() {
  final harness = DomHarness('<html><body></body></html>');
  harness.runtime.evalDirective = () => _directive;
  return harness..load();
}

void main() {
  test('eval of a string throws an EvalError the policy refuses', () {
    final harness = _refusing();
    expect(
      harness.show(
        'try { eval("1 + 1"); result = "ran"; }'
        ' catch (error) { result = error.name + ": " + error.message; }',
      ),
      '"EvalError: Evaluating a string as JavaScript violates the following '
      "Content Security Policy directive because 'unsafe-eval' is not an "
      'allowed source of script: $_directive"',
    );
    expect(harness.show('result = eval(5)'), '5');
    expect(
      harness.reports.where((text) => text.startsWith('Refused to evaluate')),
      hasLength(1),
    );
  });

  test('new Function and its kin throw an EvalError', () {
    final harness = _refusing();
    expect(
      harness.show(
        'result = [];'
        'for (const make of [() => new Function("return 1"),'
        ' () => Function("return 1"),'
        ' () => new (Object.getPrototypeOf(async function () {})'
        '.constructor)("return 1")]) {'
        ' try { make(); result.push("ran"); }'
        ' catch (error) { result.push(error.name); } }'
        'result = result.join()',
      ),
      "'EvalError,EvalError,EvalError'",
    );
  });

  test('a string timer handler is refused and returns 0', () {
    final harness = _refusing();
    harness.run(
      'var ran = 0;'
      'var ids = [setTimeout("ran = 1", 0), setInterval("ran = 2", 5)];'
      'setTimeout(() => { ran += 10; }, 0);',
    );
    harness.advance(20);
    expect(harness.show('result = ids.join()'), "'0,0'");
    expect(harness.show('result = ran'), '10');
    expect(
      harness.reports.where((text) => text.startsWith('Refused to evaluate')),
      hasLength(2),
    );
  });

  test('a policy that allows eval lets every string compile', () {
    final harness = DomHarness('<html><body></body></html>');
    harness.runtime.evalDirective = () => null;
    harness.load();
    harness.run(
      'var ran = 0; result = eval("1 + 1") + new Function("return 2")();'
      'setTimeout("ran = 1", 0);',
    );
    expect(harness.show('result'), '4');
    harness.advance(1);
    expect(harness.show('result = ran'), '1');
    expect(harness.reports, isEmpty);
  });
}
