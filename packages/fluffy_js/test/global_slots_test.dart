import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

int _best(String source, {int runs = 5}) {
  var best = 1 << 30;
  for (var run = 0; run < runs; run++) {
    final js = JsHarness()..vm.fuel = 1 << 40;
    final watch = Stopwatch()..start();
    js.run(source);
    if (watch.elapsedMicroseconds < best) best = watch.elapsedMicroseconds;
  }
  return best;
}

void main() {
  group('cached global access stays correct', () {
    test('window property writes show up in cached reads', () {
      final js = JsHarness();
      expect(
        js.run('''
          var x = 1;
          function read() { return x; }
          var seen = [read()];
          globalThis.x = 2; seen.push(read());
          globalThis['x'] = 3; seen.push(read());
          x = 4; seen.push(globalThis.x);
          result = seen.join();
        '''),
        '1,2,3,4',
      );
    });

    test('deleting a global makes later reads throw, recreating works', () {
      final js = JsHarness();
      expect(
        js.run('''
          globalThis.g = 1;
          function read() { return g; }
          var log = [read()];
          delete globalThis.g;
          try { read(); } catch (e) { log.push(e.name); }
          globalThis.g = 7;
          log.push(read());
          result = log.join();
        '''),
        '1,ReferenceError,7',
      );
    });

    test('a getter defined after caching is used', () {
      final js = JsHarness();
      expect(
        js.run('''
          var v = 1;
          function read() { return v; }
          function write(n) { v = n; }
          var log = [read()]; write(2); log.push(read());
          var stored = [];
          Object.defineProperty(globalThis, 'v', {
            get() { return 'got'; },
            set(n) { stored.push(n); },
            configurable: true,
          });
          log.push(read());
          write(9);
          log.push(stored.join());
          result = log.join('|');
        '''),
        '1|2|got|9',
      );
    });

    test('a frozen global object ignores stores through a cache', () {
      final js = JsHarness();
      js.run('''
        var f = 1;
        function set(n) { f = n; }
        set(2);
        Object.freeze(globalThis);
        set(3);
        console.log(f);
      ''');
      expect(js.logs, ['2']);
    });

    test('implicit globals created in functions are shared', () {
      final js = JsHarness();
      expect(
        js.run('''
          function a() { made = 5; }
          function b() { return made; }
          a();
          var first = b();
          made = 6;
          result = first + ',' + b() + ',' + globalThis.made;
        '''),
        '5,6,6',
      );
    });

    test('names found on the prototype chain and missing ones', () {
      final js = JsHarness();
      expect(
        js.run('''
          function probe() {
            return [typeof hasOwnProperty, typeof nothingHere,
              typeof toString].join();
          }
          probe(); result = probe();
        '''),
        'function,undefined,function',
      );
    });

    test('hoisted functions, let and const at the top level', () {
      final js = JsHarness();
      expect(
        js.run('''
          let a = 1; const b = 2; var c = 3;
          function d() { return a + b + c; }
          function bump() { a++; c += 10; }
          bump(); bump();
          result = d() + ',' + globalThis.c;
        '''),
        '28,23',
      );
    });

    test('a deleted-then-redefined name is seen by an old cache', () {
      final js = JsHarness();
      expect(
        js.run('''
          globalThis.n = 'old';
          function read() { return n; }
          read();
          delete globalThis.n;
          Object.defineProperty(globalThis, 'n', {
            value: 'fresh', writable: true, configurable: true,
          });
          result = read();
        '''),
        'fresh',
      );
    });

    test('enumeration and descriptors see plain values', () {
      final js = JsHarness();
      expect(
        js.run('''
          var shown = 'a';
          for (var i = 0; i < 300; i++) { shown += 'b'; }
          var d = Object.getOwnPropertyDescriptor(globalThis, 'shown');
          result = [typeof d.value, d.value.length, d.writable,
            Object.keys(globalThis).includes('shown')].join();
        '''),
        'string,301,true,true',
      );
    });
  });

  test('a loop over globals is close to the same loop over locals', () {
    const global =
        'var n = 0; for (var i = 0; i < 1000000; i++) { n = n + i; }';
    const local =
        '(function () { var n = 0; for (var i = 0; i < 1000000; i++) '
        '{ n = n + i; } })();';
    final globalTime = _best(global);
    final localTime = _best(local);
    // A local loop is two fused instructions a pass, a global one still loads
    // and stores through its cache, so the gap is wider than it once was.
    expect(globalTime, lessThan(localTime * 2.6));
  });
}
