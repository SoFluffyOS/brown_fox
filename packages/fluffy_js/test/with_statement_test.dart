import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness('<html></html>').show(source);

void main() {
  group('with', () {
    test('reads and writes go through the object first', () {
      expect(
        eval('''
          var x = 'global', y = 'y';
          const o = { x: 'obj', z: 'z' };
          with (o) { var seen = [x, y, z].join(); x = 'changed'; y = 'also'; w = 'new-global'; }
          result = [seen, o.x, x, y, typeof w, w].join('|');
        '''),
        "'obj,y,z|changed|global|also|string|new-global'",
      );
    });

    test('calls use the with object as this', () {
      expect(
        eval('''
          const o = { name: 'o', hi() { return this.name }, k: 3 };
          function plain() { return typeof this }
          var out;
          with (o) { out = [hi(), plain(), typeof missing, typeof k].join() }
          result = out;
        '''),
        "'o,object,undefined,number'",
      );
    });

    test('compound assignment, update and typeof', () {
      expect(
        eval('''
          const o = { n: 1, s: 'a' };
          let outer = 10;
          with (o) { n += 4; n++; ++n; s += 'b'; outer -= 3; }
          result = [o.n, o.s, outer].join();
        '''),
        "'7,ab,7'",
      );
    });

    test('nested with, shadowing by inner declarations and functions', () {
      expect(
        eval('''
          const a = { v: 'a', only: 'A' }, b = { v: 'b' };
          const results = [];
          with (a) { with (b) { results.push(v + only) } results.push(v) }
          with ({ x: 'with-x' }) {
            results.push((function (x) { return x })('param'));
            results.push(((x) => x)('arrow'));
            results.push((function () { return x })());
            let x2 = 'local'; results.push(x2);
          }
          result = results.join('|');
        '''),
        "'bA|a|param|arrow|with-x|local'",
      );
    });

    test('closures created inside keep their scope chain', () {
      expect(
        eval('''
          const o = { n: 1 }; let f;
          with (o) { f = function () { return n } }
          o.n = 2;
          result = f();
        '''),
        '2',
      );
    });

    test('template-engine style code', () {
      expect(
        eval('''
          const compile = new Function('obj', "var __p = ''; with (obj || {}) { __p += 'Hi ' + name + ' x' + items.length; } return __p;");
          result = compile({ name: 'Bo', items: [1, 2] });
        '''),
        "'Hi Bo x2'",
      );
    });

    test('with on arrays and functions as scope objects', () {
      expect(
        eval('''
          const arr = [1, 2, 3];
          let r;
          with (arr) { r = length + ':' + join('-') }
          result = r;
        '''),
        "'3:1-2-3'",
      );
    });
  });
}
