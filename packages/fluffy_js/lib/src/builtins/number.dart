import 'dart:math' as math;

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
    method(
      numberProto,
      'toLocaleString',
      (thisValue, args) => _localeString(value(thisValue), argAt(args, 1)),
      arity: 0,
    );
  }

  String _fixed(double number, int digits) {
    var text = number.toStringAsFixed(digits);
    if (text.startsWith('-') && double.parse(text) == 0) {
      text = text.substring(1);
    }
    return text;
  }

  String _localeString(num number, Object? options) {
    var minimum = 0;
    var maximum = 3;
    if (options is JsObject) {
      final min = options.lookup('minimumFractionDigits');
      final max = options.lookup('maximumFractionDigits');
      if (min is num) {
        minimum = min.toInt();
        if (maximum < minimum) maximum = minimum;
      }
      if (max is num) maximum = max.toInt();
    }
    if (number.isNaN) return 'NaN';
    if (number.isInfinite) return number.isNegative ? '-∞' : '∞';
    var text = number.toDouble().toStringAsFixed(maximum);
    var integer = text;
    var fraction = '';
    final dot = text.indexOf('.');
    if (dot >= 0) {
      integer = text.substring(0, dot);
      fraction = text.substring(dot + 1);
    }
    while (fraction.length > minimum && fraction.endsWith('0')) {
      fraction = fraction.substring(0, fraction.length - 1);
    }
    final negative = integer.startsWith('-');
    if (negative) integer = integer.substring(1);
    final grouped = StringBuffer();
    for (var index = 0; index < integer.length; index++) {
      if (index > 0 && (integer.length - index) % 3 == 0) grouped.write(',');
      grouped.write(integer[index]);
    }
    text =
        '${negative ? '-' : ''}$grouped${fraction.isEmpty ? '' : '.$fraction'}';
    return text;
  }

  String _toRadix(num number, int radix) {
    if (number.isNaN) return 'NaN';
    if (number.isInfinite) return numberToString(number);
    final negative = number < 0;
    final value = number.abs();
    final integer = value.truncate();
    var text = integer.toRadixString(radix);
    final fraction = value - integer;
    if (fraction > 0) {
      final buffer = StringBuffer('.');
      var remainder = fraction.toDouble();
      var count = 0;
      while (remainder > 0 && count < 52) {
        remainder *= radix;
        final digit = remainder.floor();
        buffer.write(digit.toRadixString(radix));
        remainder -= digit;
        count++;
      }
      text += buffer.toString();
    }
    return negative ? '-$text' : text;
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
