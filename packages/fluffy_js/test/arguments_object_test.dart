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

    test('every call gets its own object with the same properties', () {
      expect(
        run('''
          function f() { return arguments; }
          var out = [];
          for (var i = 0; i < 3; i++) {
            var a = f(i, 'x');
            a.extra = i;
            delete a.callee;
            out.push(Object.keys(a).join() + ':' + ('callee' in a) + ':' + a.length);
            var b = f();
            out.push(Object.getOwnPropertyNames(b).sort().join() + ':' + (b.callee === f) + ':' + b.extra);
            for (var k in f(7)) out.push('key ' + k);
          }
          result = out.join('|');'''),
        List.filled(
          3,
          '0,1,extra:false:2|callee,length:true:undefined|key 0',
        ).join('|'),
      );
    });
  });

  group('arguments read by length and index', () {
    test('read what the call passed without making the object', () {
      final js = JsHarness();
      final shown = js.run(
        '''
        function rest() {
          for (var n = arguments.length, all = Array(n), i = 0; i < n; i++) all[i] = arguments[i];
          return all.join();
        }
        function tail(first) {
          for (var n = arguments.length, all = Array(n > 1 ? n - 1 : 0), i = 1; i < n; i++) all[i - 1] = arguments[i];
          return first + ':' + all.join();
        }
        function third() { return 2 < arguments.length && void 0 !== arguments[2] ? arguments[2] : 'none'; }
        result = [rest(1, 2, 3), rest(), tail('a', 'b', 'c'), third(1, 2), third(1, 2, 'x')].join('|');''',
      );
      expect(shown, '1,2,3||a:b,c|none|x');
      expect(js.vm.argumentsObjects, 0);
    });

    test('keys that are not elements read the object', () {
      expect(
        run('''
          function keys() {
            return [arguments[5], arguments['0'], arguments[-1], arguments[1.5], typeof arguments[Symbol.iterator]].join();
          }
          result = keys('a', 'b');'''),
        ',a,,,function',
      );
    });

    test('see what code did to the object once it exists', () {
      expect(
        run('''
          function f() {
            var before = arguments.length;
            Array.prototype.push.call(arguments, 'x');
            arguments[0] = 9;
            return [before, arguments.length, arguments[0], arguments[2], arguments.callee === f].join();
          }
          result = f(1, 2);'''),
        '2,3,9,x,true',
      );
    });

    test('assigned, captured, evaluated and generator arguments', () {
      expect(
        run(
          '''
          function assigned() { arguments = [7]; return arguments.length + arguments[0]; }
          function captured() { return (() => arguments.length + arguments[0])(); }
          function evaluated() { return eval('arguments.length'); }
          function* steps() { yield arguments.length; yield arguments[1]; }
          function bumped() { arguments[0]++; return arguments[0]; }
          result = [assigned(1, 2), captured(4, 5), evaluated(1, 2, 3), [...steps(1, 2)].join('+'), bumped(1)].join();''',
        ),
        '8,6,3,2+2,2',
      );
    });
  });
}
