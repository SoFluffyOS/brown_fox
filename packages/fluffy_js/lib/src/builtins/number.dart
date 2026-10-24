import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

extension NumberBuiltins on Interpreter {
  /// `Number(value)`, which unlike the other conversions accepts a BigInt.
  num _numberFrom(Object? value) {
    final primitive = toPrimitive(value, 'number');
    if (primitive is BigInt) {
      return switch (primitive.bitLength < 53) {
        true => primitive.toInt(),
        false => primitive.toDouble(),
      };
    }
    return toNumber(primitive);
  }

  void installNumber() {
    final constructor = defineConstructor(
      'Number',
      numberProto,
      (_, args) => switch (args.isEmpty) {
        true => 0,
        false => _numberFrom(args.first),
      },
      (args, target) => JsHostObject(
        prototypeFor(target, numberProto),
        switch (args.isEmpty) {
          true => 0,
          false => _numberFrom(args.first),
        },
        kind: 'Number',
      ),
      arity: 1,
    );
    constructor.put('MAX_SAFE_INTEGER', 9007199254740991);
    constructor.put('MIN_SAFE_INTEGER', -9007199254740991);
    constructor.put('MAX_VALUE', double.maxFinite);
    constructor.put('MIN_VALUE', 5e-324);
    constructor.put('EPSILON', 2.220446049250313e-16);
    constructor.put('POSITIVE_INFINITY', double.infinity);
    constructor.put('NEGATIVE_INFINITY', double.negativeInfinity);
    constructor.put('NaN', double.nan);
    method(constructor, 'isInteger', (_, args) {
      final value = argAt(args, 0);
      return value is num && value.isFinite && value == value.truncate();
    }, arity: 1);
    method(constructor, 'isSafeInteger', (_, args) {
      final value = argAt(args, 0);
      return value is num &&
          value.isFinite &&
          value == value.truncate() &&
          value.abs() <= 9007199254740991;
    }, arity: 1);
    method(constructor, 'isFinite', (_, args) {
      final value = argAt(args, 0);
      return value is num && value.isFinite;
    }, arity: 1);
    method(constructor, 'isNaN', (_, args) {
      final value = argAt(args, 0);
      return value is num && value.isNaN;
    }, arity: 1);
    final parseFloat = makeNative(
      'parseFloat',
      (_, args) => _parseFloat(toStringValue(argAt(args, 0))),
      arity: 1,
    );
    final parseInt = makeNative(
      'parseInt',
      (_, args) => _parseInt(toStringValue(argAt(args, 0)), argAt(args, 1)),
      arity: 2,
    );
    constructor.put('parseFloat', parseFloat);
    constructor.put('parseInt', parseInt);
    globalObject.put('parseFloat', parseFloat);
    globalObject.put('parseInt', parseInt);

    num value(Object? thisValue) {
      if (thisValue is num) return thisValue;
      if (thisValue is JsHostObject && thisValue.data is num) {
        return thisValue.data as num;
      }
      throwError(
        'TypeError',
        'Number.prototype method called on incompatible receiver',
      );
    }

    method(numberProto, 'valueOf', (thisValue, _) => value(thisValue));
    method(numberProto, 'toString', (thisValue, args) {
      final number = value(thisValue);
      final radixArgument = argAt(args, 0);
      if (identical(radixArgument, undefined)) return numberToString(number);
      final radix = toInteger(radixArgument);
      if (radix < 2 || radix > 36) {
        throwError('RangeError', 'toString() radix must be between 2 and 36');
      }
      if (radix == 10) return numberToString(number);
      return _toRadix(number, radix);
    }, arity: 1);
    method(numberProto, 'toFixed', (thisValue, args) {
      final number = value(thisValue);
      final digits = toInteger(argAt(args, 0));
      if (digits < 0 || digits > 100) {
        throwError(
          'RangeError',
          'toFixed() digits argument must be between 0 and 100',
        );
      }
      if (number.isNaN) return 'NaN';
      if (number.isInfinite) return numberToString(number);
      if (number.abs() >= 1e21) return numberToString(number);
      return _fixed(number.toDouble(), digits);
    }, arity: 1);
    method(numberProto, 'toPrecision', (thisValue, args) {
      final number = value(thisValue);
      if (identical(argAt(args, 0), undefined)) return numberToString(number);
      final precision = toInteger(argAt(args, 0));
      if (precision < 1 || precision > 100) {
        throwError(
          'RangeError',
          'toPrecision() argument must be between 1 and 100',
        );
      }
      if (number.isNaN || number.isInfinite) return numberToString(number);
      final d = number.toDouble();
      if (d == 0) return precision > 1 ? '0.${'0' * (precision - 1)}' : '0';
      final exponent = (math.log(d.abs()) / math.ln10).floor();
      if (exponent < -6 || exponent >= precision) {
        final text = d.toStringAsExponential(precision - 1);
        return text
            .replaceFirst('e+', 'e+')
            .replaceFirstMapped(
              RegExp(r'e([+-])(\d)$'),
              (m) => 'e${m[1]}${m[2]}',
            );
      }
      return d.toStringAsFixed(math.max(0, precision - 1 - exponent));
    }, arity: 1);
    method(numberProto, 'toExponential', (thisValue, args) {
      final number = value(thisValue).toDouble();
      final digits = switch (argAt(args, 0)) {
        final Object? v when identical(v, undefined) => null,
        final v => toInteger(v),
      };
      var text = switch (digits) {
        final int fixed => number.toStringAsExponential(fixed),
        null => number.toStringAsExponential(),
      };
      text = text.replaceFirstMapped(
        RegExp(r'e([+-]?)(\d+)$'),
        (m) => 'e${m[1]!.isEmpty ? '+' : m[1]}${m[2]}',
      );
      return text;
    }, arity: 1);
  }

  String _fixed(double number, int digits) {
    var text = number.toStringAsFixed(digits);
    if (text.startsWith('-') && double.parse(text) == 0) {
      text = text.substring(1);
    }
    return text;
  }

  /// `Number.prototype.toString(radix)`, following V8: fraction digits stop
  /// once they identify the number, and integer digits beyond the 53-bit
  /// mantissa are zeros.
  String _toRadix(num number, int radix) {
    if (number.isNaN) return 'NaN';
    if (number.isInfinite) return numberToString(number);
    if (number == 0) return '0';
    const chars = '0123456789abcdefghijklmnopqrstuvwxyz';
    final negative = number < 0;
    final value = number.abs().toDouble();
    var integer = value.floorToDouble();
    var fraction = value - integer;
    final bits = ByteData(8)..setFloat64(0, value);
    bits.setUint64(0, bits.getUint64(0) + 1);
    var delta = 0.5 * (bits.getFloat64(0) - value);
    delta = math.max(double.minPositive, delta);
    final digits = <int>[];
    if (fraction >= delta) {
      do {
        fraction *= radix;
        delta *= radix;
        final digit = fraction.toInt();
        digits.add(digit);
        fraction -= digit;
        final roundsUp =
            fraction > 0.5 || (fraction == 0.5 && (digit & 1) == 1);
        if (roundsUp && fraction + delta > 1) {
          while (true) {
            if (digits.isEmpty) {
              integer += 1;
              break;
            }
            final last = digits.removeLast();
            if (last + 1 < radix) {
              digits.add(last + 1);
              break;
            }
          }
          break;
        }
      } while (fraction >= delta);
    }
    final whole = StringBuffer();
    var zeros = 0;
    final isPowerOfTwo = radix & (radix - 1) == 0;
    if (isPowerOfTwo && integer >= 9007199254740992) {
      // Every digit of a power-of-two radix is exact, so none are dropped.
      final exact = BigInt.from(integer).toRadixString(radix);
      return switch ((negative, digits.isEmpty)) {
        (true, true) => '-$exact',
        (true, false) => '-$exact.${digits.map((d) => chars[d]).join()}',
        (false, true) => exact,
        (false, false) => '$exact.${digits.map((d) => chars[d]).join()}',
      };
    }
    while (integer >= 9007199254740992) {
      integer /= radix;
      zeros++;
    }
    final reversed = <String>[];
    do {
      final remainder = integer % radix;
      reversed.add(chars[remainder.toInt()]);
      integer = (integer - remainder) / radix;
    } while (integer > 0);
    whole.write(reversed.reversed.join());
    whole.write('0' * zeros);
    final text = switch (digits.isEmpty) {
      true => whole.toString(),
      false => '$whole.${digits.map((d) => chars[d]).join()}',
    };
    return switch (negative) {
      true => '-$text',
      false => text,
    };
  }

  num _parseFloat(String source) {
    final text = source.trimLeft();
    final match = RegExp(
      r'^[+-]?(?:Infinity|\d+\.?\d*(?:[eE][+-]?\d+)?|\.\d+(?:[eE][+-]?\d+)?)',
    ).firstMatch(text);
    if (match == null) return double.nan;
    final matched = match.group(0) ?? '';
    if (matched.endsWith('Infinity')) {
      return matched.startsWith('-')
          ? double.negativeInfinity
          : double.infinity;
    }
    final parsed = double.tryParse(matched);
    if (parsed == null) return double.nan;
    if (parsed == parsed.truncateToDouble() &&
        parsed.abs() < 9007199254740992) {
      return parsed.toInt();
    }
    return parsed;
  }

  num _parseInt(String source, Object? radixArgument) {
    var text = source.trim();
    var sign = 1;
    if (text.startsWith('-')) {
      sign = -1;
      text = text.substring(1);
    } else if (text.startsWith('+')) {
      text = text.substring(1);
    }
    var radix = switch (radixArgument) {
      final Object? v when identical(v, undefined) => 0,
      final v => toInt32(v),
    };
    if (radix != 0 && (radix < 2 || radix > 36)) return double.nan;
    if ((radix == 0 || radix == 16) &&
        (text.startsWith('0x') || text.startsWith('0X'))) {
      text = text.substring(2);
      radix = 16;
    }
    if (radix == 0) radix = 10;
    var end = 0;
    while (end < text.length) {
      final digit = int.tryParse(text[end], radix: radix);
      if (digit == null) break;
      end++;
    }
    if (end == 0) return double.nan;
    final parsed = int.tryParse(text.substring(0, end), radix: radix);
    if (parsed == null) {
      var value = 0.0;
      for (var index = 0; index < end; index++) {
        value = value * radix + int.parse(text[index], radix: radix);
      }
      return sign * value;
    }
    return sign * parsed;
  }
}
