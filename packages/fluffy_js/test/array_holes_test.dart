import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness('<html></html>').show(source);

void main() {
  group('sparse arrays', () {
    test('holes are missing properties', () {
      expect(
        eval('''
          const a = new Array(3); a[1] = 'x';
          result = [Object.keys(a).join(), 0 in a, 1 in a, a.hasOwnProperty(2), a.length, [, 1].length,
            JSON.stringify(a), a[0], Object.entries(a).length].join('|');
        '''),
        "'1|false|true|false|3|2|[null,\"x\",null]||1'",
      );
    });

    test('literals with elisions and delete', () {
      expect(
        eval('''
          const a = [1, , 3]; const b = [1, 2, 3]; delete b[1];
          result = [1 in a, a.length, 1 in b, b.length, b[1], [,].length, [, ,].length, [1, 2, , ,].length].join();
        '''),
        "'false,3,false,3,,1,2,4'",
      );
    });

    test('iteration methods skip holes', () {
      expect(
        eval('''
          const a = [1, , 3]; const seen = [];
          a.forEach((x, i) => seen.push(i + ':' + x));
          const m = a.map(x => x * 2);
          result = [seen.join(), 1 in m, m.length, m.join('-'), a.filter(() => true).length,
            a.reduce((s, x) => s + x), a.some(x => x === undefined), a.every(x => x > 0), new Array(5).forEach(() => { throw 1 })].join('|');
        '''),
        "'0:1,2:3|false|3|2--6|2|4|false|true|'",
      );
    });

    test('find and the value iterators see undefined', () {
      expect(
        eval('''
          const a = [1, , 3];
          result = [a.findIndex(x => x === undefined), a.find((x, i) => i === 1), a.includes(undefined), a.indexOf(undefined),
            [...a].length, 1 in [...a], Array.from(a).length, 1 in Array.from(a), [...a.entries()].length, [...a.keys()].join(),
            a.at(1), a.join('+'), String(a)].join('|');
        '''),
        "'1||true|-1|3|true|3|true|3|0,1,2||1++3|1,,3'",
      );
    });

    test('growing, fill and typical constructor idioms', () {
      expect(
        eval('''
          const a = []; a[3] = 'z'; const b = [1]; b.length = 4;
          result = [a.length, 0 in a, 3 in a, b.length, 2 in b, Array(3).fill(0).join(), Array.apply(null, Array(3)).length,
            1 in Array.apply(null, Array(3)), Array.from({ length: 2 }).join(), Array(2).join('x'), 1 in Array(2).fill()].join('|');
        '''),
        "'4|false|true|4|false|0,0,0|3|true|,|x|true'",
      );
    });

    test('concat, slice, sort and flat handle holes', () {
      expect(
        eval('''
          const a = [3, , 1]; const sorted = [3, , 1, undefined].sort();
          result = [1 in a.concat([9]), 1 in a.slice(0, 3), a.slice(1, 2).length, 1 in a.slice(1, 2),
            sorted.length, sorted[0] + ',' + sorted[1], 3 in sorted, 2 in sorted, [[1, , 2], , [3]].flat().length, 1 in a.reverse()].join('|');
        '''),
        "'false|false|1|false|4|1,3|false|true|3|false'",
      );
    });

    test('for-in, Object.assign, spread and structuredClone', () {
      expect(
        eval('''
          const a = [1, , 3]; const keys = []; for (const k in a) keys.push(k);
          const c = structuredClone(a);
          result = [keys.join(), 1 in c, c.length, Object.assign([], a).length, 1 in Object.assign([], a), 1 in { ...a }].join('|');
        '''),
        "'0,2|false|3|3|false|false'",
      );
    });

    test('inspecting prints empty items', () {
      final dom = DomHarness('<html></html>');
      expect(dom.show('result = [1, , , 4]'), contains('<2 empty items>'));
      expect(dom.show('result = new Array(1)'), contains('<1 empty item>'));
    });

    test('pop and shift never leak the hole', () {
      expect(
        eval(
          'const a = [, 1]; const b = a.shift(); const c = new Array(2).pop(); result = [typeof b, typeof c, b === undefined].join()',
        ),
        "'undefined,undefined,true'",
      );
    });
  });
}
