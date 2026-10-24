import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  String eval(String source) => DomHarness('<html></html>').show(source);

  group('negative zero', () {
    test('the literal and arithmetic keep the sign', () {
      expect(eval('result = Object.is(-0, 0)'), 'false');
      expect(eval('result = 1 / -0'), '-Infinity');
      expect(eval('result = Object.is(0 * -1, -0)'), 'true');
      expect(eval('var x = 0; result = Object.is(-x, -0)'), 'true');
      expect(eval('result = Object.is(-1 % 1, -0)'), 'true');
      expect(eval('result = Object.is(0 + -0, 0)'), 'true');
    });

    test('it prints as 0 and equals 0', () {
      expect(eval('result = String(-0)'), "'0'");
      expect(eval('result = -0 === 0'), 'true');
      expect(eval('result = JSON.stringify([-0])'), "'[0]'");
    });

    test('Math functions return it where they should', () {
      expect(eval('result = Object.is(Math.round(-0.2), -0)'), 'true');
      expect(eval('result = Object.is(Math.ceil(-0.5), -0)'), 'true');
      expect(eval('result = Object.is(Math.sign(-0), -0)'), 'true');
      expect(eval('result = Math.round(0.49999999999999994)'), '0');
      expect(eval('result = Math.round(-2.5)'), '-2');
      expect(eval('result = Math.round(2.5)'), '3');
    });
  });

  group('Intl defaults', () {
    test('toLocaleString uses en-US grouping', () {
      expect(
        eval('result = (1234567.891).toLocaleString()'),
        "'1,234,567.891'",
      );
      expect(eval('result = 1234.5.toLocaleString("de-DE")'), "'1.234,5'");
    });

    test('Intl has a tag and constructors that work without new', () {
      expect(
        eval('result = Object.prototype.toString.call(Intl)'),
        "'[object Intl]'",
      );
      expect(
        eval('result = typeof Intl.NumberFormat(undefined).format'),
        "'function'",
      );
    });
  });
}
