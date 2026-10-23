import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

Object? value(String source) => JsHarness().run(source);

void main() {
  group('BigInt', () {
    test('literals and typeof', () {
      expect(value('result = typeof 10n;'), 'bigint');
      expect(value('result = String(2n ** 64n);'), '18446744073709551616');
      expect(
        value(
          'result = String(0xFFn) + "," + String(0b101n) + "," + String(0o17n);',
        ),
        '255,5,15',
      );
      expect(value('result = String(1_000n);'), '1000');
      expect(value('result = typeof BigInt(5);'), 'bigint');
    });

    test('arithmetic stays exact', () {
      expect(
        value('result = String(9007199254740993n + 2n);'),
        '9007199254740995',
      );
      expect(
        value('result = String(123456789012345678901234567890n * 3n);'),
        '370370367037037036703703703670',
      );
      expect(
        value(
          'result = String(7n / 2n) + "," + String(-7n / 2n) + "," + String(7n % 3n) + "," + String(-7n % 3n);',
        ),
        '3,-3,1,-1',
      );
      expect(
        value('result = String(2n ** 100n);'),
        '1267650600228229401496703205376',
      );
      expect(
        value('result = String(-(5n)) + "," + String(10n - 15n);'),
        '-5,-5',
      );
    });

    test('bitwise operators and shifts', () {
      expect(
        value(
          'result = String(0b1100n & 0b1010n) + "," + String(0b1100n | 0b1010n) + "," + String(0b1100n ^ 0b1010n);',
        ),
        '8,14,6',
      );
      expect(
        value(
          'result = String(1n << 70n) + "," + String(1024n >> 3n) + "," + String(~5n);',
        ),
        '1180591620717411303424,128,-6',
      );
      expect(
        value(
          'try { 1n >>> 1n; result = "no"; } catch (e) { result = e.name; }',
        ),
        'TypeError',
      );
    });

    test('increment and decrement', () {
      expect(value('let n = 5n; n++; ++n; n--; result = String(n);'), '6');
      expect(
        value(
          'let i = 0n; const out = []; while (i < 3n) { out.push(String(i)); i++; } result = out.join();',
        ),
        '0,1,2',
      );
    });

    test('mixing with numbers is an error but comparison is fine', () {
      expect(
        value('try { 1n + 1; result = "no"; } catch (e) { result = e.name; }'),
        'TypeError',
      );
      expect(
        value('try { 2n * 2; result = "no"; } catch (e) { result = e.name; }'),
        'TypeError',
      );
      expect(
        value('try { +1n; result = "no"; } catch (e) { result = e.name; }'),
        'TypeError',
      );
      expect(
        value(
          'result = (1n < 2) + "," + (2n > 1.5) + "," + (1n == 1) + "," + (1n === 1) + "," + (2n >= 2n) + "," + ("3" > 2n);',
        ),
        'true,true,true,false,true,true',
      );
      expect(
        value('result = (1n == "1") + "," + (0n == false) + "," + (1n < NaN);'),
        'true,true,false',
      );
      expect(value('result = 5n + "x" + 2n;'), '5x2');
    });

    test('truthiness, conversion and strings', () {
      expect(value('result = (0n ? "t" : "f") + (1n ? "t" : "f");'), 'ft');
      expect(
        value(
          'result = Number(12n) + "," + parseInt("12") + "," + Number(2n ** 80n);',
        ),
        '12,12,1.2089258196146292e+24',
      );
      expect(
        value(
          'result = (255n).toString(16) + "," + (255n).toString(2) + "," + (1234567n).toLocaleString();',
        ),
        'ff,11111111,1,234,567',
      );
      expect(
        value(
          'result = BigInt("0x10") + "" + BigInt("  42  ") + BigInt(true);',
        ),
        '16421',
      );
      expect(
        value(
          'try { BigInt(1.5); result = "no"; } catch (e) { result = e.name; }',
        ),
        'RangeError',
      );
      expect(
        value(
          'try { BigInt("abc"); result = "no"; } catch (e) { result = e.name; }',
        ),
        'SyntaxError',
      );
      expect(
        value(
          'result = BigInt.asUintN(8, 257n) + "," + BigInt.asIntN(8, 255n);',
        ),
        '1,-1',
      );
    });

    test('division by zero and negative exponents', () {
      expect(
        value('try { 1n / 0n; result = "no"; } catch (e) { result = e.name; }'),
        'RangeError',
      );
      expect(
        value(
          'try { 2n ** -1n; result = "no"; } catch (e) { result = e.name; }',
        ),
        'RangeError',
      );
    });

    test('JSON refuses BigInt and the console shows the suffix', () {
      expect(
        value(
          'try { JSON.stringify({ a: 1n }); result = "no"; } catch (e) { result = e.name; }',
        ),
        'TypeError',
      );
      expect(JsHarness().show('result = [1n, 2n];'), '[ 1n, 2n ]');
    });

    test('Map and Set treat equal BigInts as one key', () {
      expect(
        value(
          'const m = new Map([[1n, "a"]]); result = m.get(1n) + "," + new Set([2n, 2n]).size;',
        ),
        'a,1',
      );
    });
  });
}
