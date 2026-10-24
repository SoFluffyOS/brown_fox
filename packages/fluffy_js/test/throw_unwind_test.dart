import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('throw statements', () {
    test('a handler in the same function, an outer one and none', () {
      expect(
        run('''
          var log = [];
          try { throw 1; } catch (e) { log.push('a' + e); }
          function inner() { throw 'deep'; }
          function middle() { inner(); log.push('not reached'); }
          try { middle(); } catch (e) { log.push(e); }
          try { try { throw 'x'; } finally { log.push('fin'); } } catch (e) { log.push('outer ' + e); }
          try { try { throw 'a'; } catch (e) { throw e + 'b'; } } catch (e) { log.push(e); }
          function rethrow() { try { throw new TypeError('t'); } catch (e) { throw e; } }
          try { rethrow(); } catch (e) { log.push(e instanceof TypeError); }
          result = log.join('|');'''),
        'a1|deep|fin|outer x|ab|true',
      );
    });

    test('values of every kind are thrown and caught unchanged', () {
      expect(
        run('''
          var out = [];
          for (var v of [0, '', null, undefined, NaN, false, {a: 1}, [1, 2], 5n, Symbol.iterator]) {
            try { throw v; } catch (e) { out.push(Object.is(e, v)); }
          }
          result = out.join();'''),
        List.filled(10, 'true').join(','),
      );
    });

    test('the stack is the same size after a thousand caught throws', () {
      expect(
        run('''
          function thrower(n) { if (n > 0) return thrower(n - 1); throw n; }
          function probe() { try { thrower(5); } catch (e) { return e; } }
          var total = 0;
          for (var i = 0; i < 3000; i++) total += probe() + 1;
          var depth = 0;
          function recurse() { depth++; recurse(); }
          try { recurse(); } catch (e) { var name = e.name; }
          result = [total, name, depth > 100].join();'''),
        '3000,RangeError,true',
      );
    });

    test('throws cross built-in callbacks and are caught outside them', () {
      expect(
        run('''
          var log = [];
          try { [1, 2, 3].forEach(x => { if (x == 2) throw 'in forEach'; }); } catch (e) { log.push(e); }
          try { [3, 2, 1].sort((a, b) => { throw 'in sort'; }); } catch (e) { log.push(e); }
          try { JSON.parse('[1]', (k, v) => { throw 'in reviver'; }); } catch (e) { log.push(e); }
          try { new Promise(() => { throw 'in executor'; }).catch(e => log.push(e)); } catch (e) { log.push('wrong'); }
          try { 'abc'.replace(/b/, () => { throw 'in replace'; }); } catch (e) { log.push(e); }
          var o = { get g() { throw 'in getter'; } };
          try { o.g; } catch (e) { log.push(e); }
          result = log.join('|');'''),
        'in forEach|in sort|in reviver|in replace|in getter',
      );
    });

    test('generators and async functions handle throws and finally blocks', () {
      expect(
        run('''
          var log = [];
          function* g() { try { yield 1; throw 'g'; } catch (e) { yield e; } finally { log.push('gf'); } }
          log.push([...g()].join());
          function* h() { try { yield 1; yield 2; } finally { log.push('hf'); } }
          var it = h(); it.next(); it.return(9);
          var it2 = h(); it2.next();
          try { it2.throw('boom'); } catch (e) { log.push(e); }
          (async function () { try { await null; throw 'async'; } catch (e) { log.push(e); } finally { log.push('af'); } })();
          result = log.join('|');'''),
        'gf|1,g|hf|hf|boom',
      );
    });

    test('an uncaught throw leaves the script with the value', () {
      final js = JsHarness();
      expect(
        () => js.run('function f() { throw new RangeError("out"); } f();'),
        throwsA(
          isA<JsThrow>().having(
            (thrown) => js.vm.toStringValue(thrown.value),
            'text',
            contains('out'),
          ),
        ),
      );
      expect(js.run('result = 1 + 1'), 2);
    });

    test('a throw inside a loop that runs at the fuel limit stops cleanly', () {
      final js = JsHarness()..vm.fuel = 5000;
      expect(
        () => js.run('while (true) { try { throw 1; } catch (e) {} }'),
        throwsA(isA<FuelExhausted>()),
      );
    });
  });
}
