import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('setters written in script', () {
    test('see the receiver, also through prototypes and in chains', () {
      expect(
        run(
          '''
          class A { constructor() { this._n = 0; } set n(v) { this._n = v * 2; } get n() { return this._n; } }
          class B extends A { set m(v) { this.n = v + 1; } }
          var b = new B();
          function assign(o, v) { o.n = v; o.m = v; }
          for (var i = 0; i < 4; i++) assign(b, i);
          var viaProto = Object.create({ set who(v) { this.tag = 'set ' + v; } });
          viaProto.who = 'x';
          var own = { _v: 0, set v(x) { this._v = x; } };
          for (var i = 0; i < 3; i++) own.v = i;
          result = [b.n, b._n, viaProto.tag, own._v, Object.keys(viaProto).join()].join('|');''',
        ),
        '8|8|set x|2|tag',
      );
    });

    test('an assignment yields the assigned value, not the setter result', () {
      expect(
        run('''
          var o = { set v(x) { return 'ignored'; } };
          var out = [];
          for (var i = 0; i < 3; i++) {
            out.push(o.v = i);
            out.push((o.v = 'a' + i) + '!');
            o.v = 'statement';
            var chained = (o.v = o.v = 7);
            out.push(chained);
          }
          result = out.join();'''),
        '0,a0!,7,1,a1!,7,2,a2!,7',
      );
    });

    test('compound assignments and increments call get and set', () {
      expect(
        run('''
          var log = [];
          var o = { _n: 1, get n() { log.push('get'); return this._n; }, set n(v) { log.push('set' + v); this._n = v; } };
          for (var i = 0; i < 2; i++) { o.n += 5; o.n++; ++o.n; }
          result = [o._n, log.join(' ')].join('|');'''),
        '15|get set6 get set7 get set8 get set13 get set14 get set15',
      );
    });

    test('a changed prototype is noticed by sites that cached the setter', () {
      expect(
        run('''
          var log = [];
          var proto = { set v(x) { log.push('first ' + x); } };
          var o = Object.create(proto);
          function put(x) { o.v = x; }
          put(1); put(2);
          Object.defineProperty(proto, 'v', { set(x) { log.push('second ' + x); }, configurable: true });
          put(3);
          delete proto.v;
          put(4);
          proto.v = 'data';
          put(5);
          o.v = 'own';
          put(6);
          result = log.join(',') + '|' + o.v + '|' + Object.keys(o).join();'''),
        'first 1,first 2,second 3|6|v',
      );
    });

    test(
      'an object that shares the shape but has its own value is not confused',
      () {
        expect(
          run('''
          class P { set v(x) { this.log = 'setter'; } }
          var a = new P(), b = new P();
          function put(o, x) { o.v = x; }
          put(a, 1); put(a, 2);
          Object.defineProperty(b, 'v', { value: 'own', writable: true, configurable: true });
          put(b, 3);
          result = [a.log, b.log, b.v].join();'''),
          'setter,,3',
        );
      },
    );

    test('exceptions reach the writer and leave the stack usable', () {
      expect(
        run('''
          var o = { set bad(x) { throw new RangeError('boom ' + x); }, set ok(x) { this.last = x; } };
          var seen = [];
          for (var i = 0; i < 4; i++) {
            try { o.bad = i; } catch (e) { seen.push(e.message); }
            o.ok = i;
          }
          result = seen.join() + '|' + o.last;'''),
        'boom 0,boom 1,boom 2,boom 3|3',
      );
    });

    test('accessors without a setter and frozen objects ignore the write', () {
      expect(
        run('''
          var o = { get only() { return 1; } };
          var f = Object.freeze({ _x: 1, set x(v) { this._x = v; } });
          function put(t, v) { t.only = v; t.x = v; }
          for (var i = 0; i < 3; i++) { put(o, i); put(f, i); }
          var strictThrows = (function () { 'use strict'; try { o.only = 1; return 'no'; } catch (e) { return e.constructor.name; } })();
          result = [o.only, f._x, strictThrows].join();'''),
        '1,1,TypeError',
      );
    });

    test('are bounded by the call depth and the fuel budget', () {
      expect(
        run('''
          var loop = { set x(v) { this.x = v; } };
          var name = '';
          try { loop.x = 1; } catch (e) { name = e.constructor.name; }
          result = name;'''),
        'RangeError',
      );
      final js = JsHarness()..vm.fuel = 10000;
      expect(
        () => js.run('var o = { set x(v) { while (true) {} } }; o.x = 1;'),
        throwsA(isA<FuelExhausted>()),
      );
    });

    test('run quickly in a loop', () {
      final ms = speed.best('''
        class P { constructor() { this._v = 1; } set v(x) { this._v = x; } }
        var p = new P();
        for (var i = 0; i < 400000; i++) { p.v = i; }
        result = p._v;''');
      speed.report('400k setter writes', ms);
      expect(ms, lessThan(1500));
    });
  });
}
