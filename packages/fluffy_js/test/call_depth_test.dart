import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) {
  final harness = DomHarness('<html></html>');
  final shown = harness.show(source);
  if (harness.reports.isNotEmpty) return harness.reports.join('\n');
  return shown;
}

void main() {
  group('call depth', () {
    test('ten thousand frames of plain recursion run', () {
      expect(
        eval('''
          function down(n) { if (n === 0) return 0; return 1 + down(n - 1); }
          result = down(10000);
        '''),
        '10000',
      );
    });

    test('recursion through call and apply runs as deep', () {
      expect(
        eval('''
          function viaCall(n) { if (n === 0) return 0; return 1 + viaCall.call(null, n - 1); }
          function viaApply(n) { if (n === 0) return 0; return 1 + viaApply.apply(null, [n - 1]); }
          result = viaCall(5000) + viaApply(5000);
        '''),
        '10000',
      );
    });

    test('recursion through a getter and a constructor runs as deep', () {
      expect(
        eval('''
          const node = { n: 0, get depth() { return this.next ? 1 + this.next.depth : 0; } };
          let tail = node;
          for (let i = 0; i < 3000; i++) { tail.next = { __proto__: node, next: null }; tail = tail.next; }
          function Chain(n) { this.rest = n === 0 ? null : new Chain(n - 1); }
          let c = new Chain(3000), links = 0;
          while (c.rest) { links++; c = c.rest; }
          result = node.depth + links;
        '''),
        '6000',
      );
    });

    test('recursion through map and filter runs as deep', () {
      expect(
        eval('''
          function viaMap(n) { if (n === 0) return 0; return [n - 1].map(viaMap)[0] + 1; }
          function viaFilter(n) {
            if (n === 0) return 0;
            let depth = 0;
            [n - 1].filter((m) => { depth = viaFilter(m) + 1; return true; });
            return depth;
          }
          result = viaMap(3000) + viaFilter(3000);
        '''),
        '6000',
      );
    });

    test('a chain of super calls runs as deep', () {
      expect(
        eval('''
          let C = class { constructor() { this.depth = 0; } };
          for (let i = 0; i < 2000; i++) {
            C = class extends C { constructor() { super(); this.depth++; } };
          }
          result = new C().depth;
        '''),
        '2000',
      );
    });

    test('template literals convert objects through toString as deep', () {
      expect(
        eval(r'''
          class Node { constructor(next) { this.next = next; } toString() { return this.next ? `(${this.next})` : 'x'; } }
          let chain = null;
          for (let i = 0; i < 2000; i++) chain = new Node(chain);
          result = `${chain}`.length;
        '''),
        '3999',
      );
    });

    test('template literals convert like String does in every case', () {
      expect(
        eval(r'''
          const plain = { toString() { return 'plain'; } };
          const viaValueOf = { toString() { return {}; }, valueOf() { return 42; } };
          const viaGetter = { get toString() { return () => 'getter'; } };
          const primitive = { [Symbol.toPrimitive](hint) { return hint; } };
          const thrower = { toString() { throw new Error('boom'); } };
          const symbolic = { toString() { return Symbol('s'); } };
          const out = [`${plain}`, `${viaValueOf}`, `${viaGetter}`, `${primitive}`, `${{}}`, `${[1, 2]}`, `${new Date(0).getTime()}`];
          try { `${thrower}`; } catch (e) { out.push(e.message); }
          try { `${symbolic}`; } catch (e) { out.push(e.constructor.name); }
          result = out.join('|');
        '''),
        "'plain|42|getter|string|[object Object]|1,2|0|boom|TypeError'",
      );
    });

    test('endless recursion throws a catchable RangeError', () {
      expect(
        eval('''
          function forever(n) { return forever(n + 1) + 1; }
          let caught;
          try { forever(0); } catch (error) { caught = error; }
          result = [caught instanceof RangeError, caught.message].join(' ');
        '''),
        "'true Maximum call stack size exceeded'",
      );
    });

    test('endless recursion through apply and a getter throws cleanly', () {
      expect(
        eval('''
          function viaApply() { return viaApply.apply(this, arguments); }
          const loop = { get self() { return this.self; } };
          const names = [];
          try { viaApply(); } catch (error) { names.push(error.name); }
          try { loop.self; } catch (error) { names.push(error.name); }
          try { [1].map(function again() { return [1].map(again); }); } catch (error) { names.push(error.name); }
          function down(n) { return n === 0 ? 0 : 1 + down(n - 1); }
          names.push(down(2000));
          result = names.join(' ');
        '''),
        "'RangeError RangeError RangeError 2000'",
      );
    });
  });

  group('call and apply', () {
    test('pass this and arguments like a plain call', () {
      expect(
        eval('''
          function sloppy() { return this === globalThis; }
          function strict() { 'use strict'; return typeof this; }
          function rest(first, ...others) { return first + ':' + others.join(','); }
          function count() { return arguments.length + '/' + [].slice.call(arguments).join(','); }
          function fill(a, b = 'B') { return a + b; }
          const like = { length: 2, 0: 'x', 1: 'y' };
          result = [
            sloppy.call(), sloppy.call(null), sloppy.apply(undefined, []),
            strict.call(5), strict.call(), strict.apply(null),
            rest.call(null, 1, 2, 3), rest.apply(null, [4, 5]),
            count.call(null), count.call(null, 1, 2), count.apply(null, like),
            (function () { return count.apply(null, arguments); })(7, 8, 9),
            fill.call(null, 'a'), fill.apply(null, ['a', 'b']),
            Math.max.apply(null, [1, 9, 3]),
          ].join(' ');
        '''),
        "'true true true number undefined object 1:2,3 4:5 0/ 2/1,2 2/x,y 3/7,8,9 aB ab 9'",
      );
    });

    test('throw through to the caller and return values', () {
      expect(
        eval('''
          function fail(message) { throw new Error(message); }
          function pick(key) { return this[key]; }
          let caught = '';
          try { fail.call(null, 'boom'); } catch (error) { caught = error.message; }
          try { fail.apply(null, ['bang']); } catch (error) { caught += ' ' + error.message; }
          class K {}
          try { K.call({}); } catch (error) { caught += ' ' + error.name; }
          result = [caught, pick.call({ a: 1 }, 'a'), pick.apply([5, 6], [1])].join(' ');
        '''),
        "'boom bang TypeError 1 6'",
      );
    });
  });
}
