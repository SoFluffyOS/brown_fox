import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart' as speed;

String run(String source) => '${JsHarness().run(source)}';

void main() {
  group('getters written in script', () {
    test('see the receiver, also through prototypes and in chains', () {
      expect(
        run('''
          class A { constructor() { this.n = 3; } get double() { return this.n * 2; } get self() { return this; } }
          class B extends A { get triple() { return this.n * 3; } }
          const b = new B();
          const viaProto = Object.create({get who() { return this.tag; }});
          viaProto.tag = 'receiver';
          result = [b.double, b.triple, b.self.self.self.double, viaProto.who,
            ({get a() { return {get b() { return 7; }}; }}).a.b].join();'''),
        '6,9,6,receiver,7',
      );
    });

    test('propagate exceptions to the reader and leave the stack usable', () {
      expect(
        run('''
          const o = {get bad() { throw new RangeError('boom'); }, get ok() { return 1; }};
          let seen = '';
          try { o.bad; } catch (e) { seen = e.message; }
          let total = 0;
          for (let i = 0; i < 5; i++) { try { o.bad; } catch (e) { total++; } total += o.ok; }
          result = seen + total;'''),
        'boom10',
      );
    });

    test('are bounded by the call depth and the fuel budget', () {
      expect(
        run('''
          const loop = {get x() { return this.x; }};
          let name = '';
          try { loop.x; } catch (e) { name = e.constructor.name; }
          result = name;'''),
        'RangeError',
      );
      final js = JsHarness()..vm.fuel = 10000;
      expect(
        () => js.run('const o = {get x() { while (true) {} }}; o.x;'),
        throwsA(anything),
      );
    });

    test('run quickly in a loop', () {
      final ms = speed.best('''
        class P { constructor() { this._v = 1; } get v() { return this._v; } }
        var p = new P(), s = 0;
        for (var i = 0; i < 400000; i++) { s += p.v; }
        result = s;''');
      speed.report('400k getter reads', ms);
      expect(ms, lessThan(1500));
    });
  });
}
