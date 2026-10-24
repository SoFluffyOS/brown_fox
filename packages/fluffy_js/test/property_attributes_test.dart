import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness('<html></html>').show(source);

void main() {
  group('defineProperty attributes', () {
    test('a property defined by value is read-only, hidden and fixed', () {
      expect(
        eval('''
          const o = {};
          Object.defineProperty(o, 'x', { value: 1 });
          o.x = 2;
          result = [o.x, JSON.stringify(Object.getOwnPropertyDescriptor(o, 'x')), delete o.x, Object.keys(o).length].join('|');
        '''),
        '\'1|{"value":1,"writable":false,"enumerable":false,"configurable":false}|false|0\'',
      );
    });

    test('writable and configurable properties behave like plain ones', () {
      expect(
        eval('''
          const w = {};
          Object.defineProperty(w, 'z', { value: 1, writable: true, configurable: true, enumerable: true });
          w.z = 5;
          const gone = delete w.z;
          result = [gone, 'z' in w].join();
        '''),
        "'true,false'",
      );
    });

    test('redefining a fixed property is a TypeError', () {
      expect(
        eval('''
          const o = {};
          Object.defineProperty(o, 'x', { value: 1 });
          const names = [];
          try { Object.defineProperty(o, 'x', { value: 3 }) } catch (e) { names.push(e.name) }
          try { Object.defineProperty(o, 'x', { get() { return 1 } }) } catch (e) { names.push(e.name) }
          Object.defineProperty(o, 'x', { value: 1 });
          result = names.join();
        '''),
        "'TypeError,TypeError'",
      );
    });

    test('turning an accessor into data keeps it configurable', () {
      expect(
        eval('''
          const q = {};
          Object.defineProperty(q, 'y', { get() { return 1 }, configurable: true });
          Object.defineProperty(q, 'y', { value: 2 });
          result = JSON.stringify(Object.getOwnPropertyDescriptor(q, 'y'));
        '''),
        '\'{"value":2,"writable":false,"enumerable":false,"configurable":true}\'',
      );
    });

    test('a getter alone keeps an earlier setter', () {
      expect(
        eval('''
          const o = {};
          let seen;
          Object.defineProperty(o, 'p', { set(v) { seen = v }, configurable: true });
          Object.defineProperty(o, 'p', { get() { return 7 } });
          o.p = 3;
          result = [o.p, seen].join();
        '''),
        "'7,3'",
      );
    });

    test('a descriptor with only flags keeps an accessor an accessor', () {
      // React tracks an input's value this way: an accessor, then the
      // enumerable flag alone in a second call.
      expect(
        eval('''
          const o = {};
          let store = 1;
          Object.defineProperty(o, 'v', { configurable: true, get() { return store; }, set(x) { store = x * 2; } });
          Object.defineProperty(o, 'v', { enumerable: false });
          (function () { 'use strict'; o.v = 5; })();
          const d = Object.getOwnPropertyDescriptor(o, 'v');
          result = [o.v, typeof d.get, typeof d.set, d.enumerable, d.configurable, 'value' in d].join();
        '''),
        "'10,function,function,false,true,false'",
      );
    });

    test('a descriptor with only flags keeps a data property writable', () {
      expect(
        eval('''
          const o = { a: 1 };
          Object.defineProperty(o, 'a', { enumerable: false });
          o.a = 3;
          const d = Object.getOwnPropertyDescriptor(o, 'a');
          const n = {};
          Object.defineProperty(n, 'n', { enumerable: true });
          const e = Object.getOwnPropertyDescriptor(n, 'n');
          result = [o.a, d.writable, d.enumerable, d.configurable, n.n, e.writable, e.enumerable, e.configurable].join();
        '''),
        "'3,true,false,true,,false,true,false'",
      );
    });

    test('an input keeps its value through React-style tracking', () {
      final dom = DomHarness('<input id="i" value="a">');
      final shown = dom.show('''
        const node = document.getElementById('i');
        const d = Object.getOwnPropertyDescriptor(node.constructor.prototype, 'value');
        let tracked = '';
        Object.defineProperty(node, 'value', { configurable: true, get() { return d.get.call(this); }, set(v) { tracked = '' + v; d.set.call(this, v); } });
        Object.defineProperty(node, 'value', { enumerable: d.enumerable });
        (function () { 'use strict'; node.value = 'b'; })();
        result = [node.value, tracked].join();
      ''');
      expect(dom.reports, isEmpty);
      expect(shown, "'b,b'");
    });

    test('mixing accessors and a value is rejected', () {
      expect(
        eval(
          "try { Object.defineProperty({}, 'a', { get() {}, value: 1 }) } catch (e) { result = e.name }",
        ),
        "'TypeError'",
      );
    });
  });

  group('frozen and sealed objects', () {
    test('defineProperty cannot add to a frozen object', () {
      expect(
        eval('''
          const names = [];
          try { Object.defineProperty(Object.freeze({}), 'a', { value: 1 }) } catch (e) { names.push(e.name) }
          names.push(Reflect.defineProperty(Object.freeze({}), 'x', { value: 1 }));
          result = names.join();
        '''),
        "'TypeError,false'",
      );
    });

    test('seal keeps values writable but not deletable', () {
      expect(
        eval('''
          const s = Object.seal({ a: 1 });
          s.a = 2;
          result = [s.a, delete s.a, Object.isSealed(s), Object.isFrozen(s), Object.isSealed(Object.freeze({})), Object.isFrozen(Object.preventExtensions({}))].join();
        '''),
        "'2,false,true,false,true,true'",
      );
    });

    test('array length is not configurable or enumerable', () {
      expect(
        eval(
          "result = JSON.stringify(Object.getOwnPropertyDescriptor([], 'length'))",
        ),
        '\'{"value":0,"writable":true,"enumerable":false,"configurable":false}\'',
      );
    });
  });
}
