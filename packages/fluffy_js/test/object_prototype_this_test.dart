import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String eval(String source) => DomHarness('<html></html>').show(source);

String throws(String call) =>
    eval('try { $call; result = "none" } catch (e) { result = e.name }');

void main() {
  group('Object.prototype methods convert this with ToObject', () {
    for (final receiver in const ['null', 'undefined']) {
      for (final call in [
        'Object.prototype.hasOwnProperty.call($receiver, "x")',
        'Object.prototype.propertyIsEnumerable.call($receiver, "x")',
        'Object.prototype.isPrototypeOf.call($receiver, {})',
        'Object.prototype.valueOf.call($receiver)',
        'Object.prototype.toLocaleString.call($receiver)',
        'Object.getOwnPropertyDescriptor(Object.prototype, "__proto__")'
            '.get.call($receiver)',
        'Object.getOwnPropertyDescriptor(Object.prototype, "__proto__")'
            '.set.call($receiver, {})',
        'Object.prototype.__lookupGetter__.call($receiver, "x")',
        'Object.prototype.__defineGetter__.call($receiver, "x", () => 1)',
      ]) {
        test('$call throws a TypeError', () {
          expect(throws(call), "'TypeError'");
        });
      }
    }

    test('isPrototypeOf answers false for a primitive before converting', () {
      expect(
        eval('result = Object.prototype.isPrototypeOf.call(null, 1)'),
        'false',
      );
    });

    test('primitives are boxed rather than refused', () {
      expect(
        eval(
          'const op = Object.prototype; result = ['
          'op.hasOwnProperty.call("ab", 1), '
          'op.hasOwnProperty.call("ab", "length"), '
          'op.propertyIsEnumerable.call("ab", 0), '
          'op.propertyIsEnumerable.call("ab", "length"), '
          'typeof op.valueOf.call(1), '
          '(1).__proto__ === Number.prototype, '
          '"s".__proto__ === String.prototype, '
          'Number.prototype.isPrototypeOf(Object(2))].join()',
        ),
        "'true,true,true,false,object,true,true,true'",
      );
    });
  });
}
