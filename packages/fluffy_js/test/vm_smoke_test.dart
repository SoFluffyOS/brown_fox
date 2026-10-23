import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

void main() {
  test('arithmetic and variables', () {
    final js = JsHarness();
    expect(js.run('var a = 2, b = 3; result = a * b + 1;'), 7);
  });

  test('functions and closures', () {
    final js = JsHarness();
    expect(
      js.run('''
      function counter() { let n = 0; return function() { return ++n; }; }
      const c = counter(); c(); c();
      result = c();
    '''),
      3,
    );
  });

  test('console.log', () {
    final js = JsHarness();
    js.run('console.log("hi", 1 + 1, [1,2], {a: 1});');
    expect(js.logs, ['hi 2 [ 1, 2 ] { a: 1 }']);
  });

  test('loops', () {
    final js = JsHarness();
    expect(
      js.run('var s = 0; for (let i = 0; i < 10; i++) { s += i; } result = s;'),
      45,
    );
  });

  test('objects and arrays', () {
    final js = JsHarness();
    expect(js.show('result = [1,2,3].map(x => x * 2);'), '[ 2, 4, 6 ]');
    expect(
      js.show('result = {a: 1, b: [1, {c: 2}]};'),
      '{ a: 1, b: [ 1, { c: 2 } ] }',
    );
  });
}
