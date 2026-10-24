import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness('<html></html>').show(source);

void main() {
  group('boxed strings', () {
    test('expose length and indexed characters', () {
      expect(
        eval(
          "result = [new String('s').length, new String('abc')[1], new String('abc')[5]].join()",
        ),
        "'1,b,'",
      );
    });

    test('enumerate their characters', () {
      expect(
        eval(
          "const s = new String('ab'); result = [Object.keys(s), Object.getOwnPropertyNames(s), 1 in s, 2 in s].join('|')",
        ),
        "'0,1|0,1,length|true|false'",
      );
    });

    test('spread and compare like the primitive', () {
      expect(
        eval(
          "result = [[...new String('hey')].length, new String('a') == 'a', new String('a') === 'a', new String('a') + 'b'].join()",
        ),
        "'3,true,false,ab'",
      );
    });
  });

  group('Object helpers on primitives', () {
    test('keys, values, entries and assign read a string', () {
      expect(
        eval(
          "result = [Object.entries('ab').join('|'), JSON.stringify(Object.assign({}, 'ab')), Object.values('xy').join()].join(';')",
        ),
        "'0,a|1,b;{\"0\":\"a\",\"1\":\"b\"};x,y'",
      );
    });

    test('hasOwn and getOwnPropertyNames accept a string', () {
      expect(
        eval(
          "result = [Object.hasOwn('abc', 'length'), Object.hasOwn('abc', 1), Object.getOwnPropertyNames('ab').join()].join(';')",
        ),
        "'true;true;0,1,length'",
      );
    });

    test('keys of null throw a TypeError', () {
      expect(
        eval(
          'try { Object.keys(null) } catch (e) { result = e.name }',
        ),
        "'TypeError'",
      );
    });

    test('assign copies symbol keys', () {
      expect(
        eval(
          "const s = Symbol('k'); const t = Object.assign({}, { [s]: 1 }); result = t[s]",
        ),
        '1',
      );
    });
  });
}
