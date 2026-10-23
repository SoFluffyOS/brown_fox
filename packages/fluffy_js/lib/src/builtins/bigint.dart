import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

extension BigIntBuiltins on Interpreter {
  void installBigInt() {
    BigInt thisBig(Object? value) => switch (value) {
      final BigInt big => big,
      JsHostObject(data: final BigInt big) => big,
      _ => throwError('TypeError', 'Receiver is not a BigInt'),
    };

    BigInt fromString(String text) {
      final trimmed = text.trim();
      if (trimmed.isEmpty) return BigInt.zero;
      var radix = 10;
      var digits = trimmed;
      if (trimmed.length > 2 && trimmed.codeUnitAt(0) == 0x30) {
        switch (trimmed.codeUnitAt(1) | 0x20) {
          case 0x78:
            radix = 16;
            digits = trimmed.substring(2);
          case 0x6F:
            radix = 8;
            digits = trimmed.substring(2);
          case 0x62:
            radix = 2;
            digits = trimmed.substring(2);
        }
      }
      final parsed = BigInt.tryParse(digits, radix: radix);
      if (parsed == null || (radix != 10 && digits.startsWith('-'))) {
        throwError('SyntaxError', 'Cannot convert $text to a BigInt');
      }
      return parsed;
    }

    BigInt convert(Object? value) {
      final primitive = toPrimitive(value, 'number');
      switch (primitive) {
        case final BigInt big:
          return big;
        case final bool flag:
          return switch (flag) {
            true => BigInt.one,
            false => BigInt.zero,
          };
        case final String text:
          return fromString(text);
        case final num number:
          if (!number.isFinite || number != number.truncate()) {
            throwError(
              'RangeError',
              'The number ${numberToString(number)} cannot be converted to a '
                  'BigInt because it is not an integer',
            );
          }
          return BigInt.from(number);
        default:
          throwError(
            'TypeError',
            'Cannot convert ${toStringValue(primitive)} to a BigInt',
          );
      }
    }

    final constructor = defineConstructor(
      'BigInt',
      bigintProto,
      (_, args) => convert(argAt(args, 0)),
      (_, _) => throwError('TypeError', 'BigInt is not a constructor'),
      arity: 1,
    );
    method(constructor, 'asIntN', (_, args) {
      final bits = toInteger(argAt(args, 0));
      final value = convert(argAt(args, 1));
      if (bits == 0) return BigInt.zero;
      return value.toSigned(bits);
    }, arity: 2);
    method(constructor, 'asUintN', (_, args) {
      final bits = toInteger(argAt(args, 0));
      final value = convert(argAt(args, 1));
      if (bits == 0) return BigInt.zero;
      return value.toUnsigned(bits);
    }, arity: 2);

    method(bigintProto, 'toString', (thisValue, args) {
      final value = thisBig(thisValue);
      final radix = switch (argAt(args, 0)) {
        final Object? v when identical(v, undefined) => 10,
        final v => toInteger(v),
      };
      if (radix < 2 || radix > 36) {
        throwError('RangeError', 'toString() radix must be between 2 and 36');
      }
      return value.toRadixString(radix);
    });
    method(bigintProto, 'toLocaleString', (thisValue, _) {
      final digits = thisBig(thisValue).abs().toString();
      final grouped = StringBuffer();
      for (var index = 0; index < digits.length; index++) {
        if (index > 0 && (digits.length - index) % 3 == 0) grouped.write(',');
        grouped.write(digits[index]);
      }
      final sign = switch (thisBig(thisValue).isNegative) {
        true => '-',
        false => '',
      };
      return '$sign$grouped';
    });
    method(bigintProto, 'valueOf', (thisValue, _) => thisBig(thisValue));
    bigintProto.put('@@toStringTag', 'BigInt');
  }
}
