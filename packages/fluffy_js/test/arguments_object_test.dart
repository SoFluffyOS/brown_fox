import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('arguments objects', () {
    test('are independent copies of what the call passed', () {
      expect(
        run(
          '''
          function f() { Array.prototype.push.call(arguments, 'x'); return arguments.length + ':' + Array.prototype.join.call(arguments, ''); }
          const list = [1, 2];
          result = [f(1, 2), f.apply(null, list), f(...list), list.length].join('|');''',
        ),
        '3:12x|3:12x|3:12x|2',
      );
    });

    test('share their hidden callee without leaking changes between calls', () {
      expect(
        run('''
          function f() { return arguments; }
          const a = f(1), b = f(2);
          Object.defineProperty(a, 'callee', {enumerable: true});
          result = [Object.keys(a).join(), Object.keys(b).join(), a.callee === f, b.callee === f,
            typeof a[Symbol.iterator], [...b].join()].join('|');'''),
        '0,callee|0|true|true|function|2',
      );
    });

    test('iterate even when Array.prototype changes afterwards', () {
      expect(
        run('''
          function f() { return [...arguments].join(); }
          const first = f(1, 2);
          Array.prototype[Symbol.iterator] = function* () { yield 'changed'; };
          result = first + '|' + f(3, 4);'''),
        '1,2|3,4',
      );
    });
  });
}
