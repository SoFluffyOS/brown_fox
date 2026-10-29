part of 'interpreter.dart';

/// Formats a number the way JavaScript does.
String numberToString(num value) {
  if (value is int) return value.toString();
  final number = value.toDouble();
  if (number.isNaN) return 'NaN';
  if (number.isInfinite) {
    if (number > 0) return 'Infinity';
    return '-Infinity';
  }
  if (number == 0) return '0';
  if (number == number.truncateToDouble() && number.abs() < 1e21) {
    if (number.abs() < 9007199254740992) return number.toStringAsFixed(0);
    final text = number.toString();
    if (text.endsWith('.0')) return text.substring(0, text.length - 2);
    return _expandExponent(text);
  }
  return number.toString();
}

const int _maxSafeInt = 9007199254740992;

/// A sum or difference of two integers, as the double JavaScript computes
/// once it no longer fits 53 bits.
num fitNumber(num value) {
  if (value is int && (value > _maxSafeInt || value < -_maxSafeInt)) {
    return value.toDouble();
  }
  return value;
}

final RegExp _numericString = RegExp(
  r'^[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?$',
);

/// The binary operators [Conversions.binaryNumeric] applies.
enum NumericOp {
  sub,
  mul,
  div,
  mod,
  pow,
  bitAnd,
  bitOr,
  bitXor,
  shl,
  shr,
  ushr,
}

extension Conversions on Interpreter {
  bool toBoolean(Object? value) {
    if (value is bool) return value;
    if (value == null || identical(value, undefined)) return false;
    if (value is num) return value != 0 && !value.isNaN;
    if (value is String) return value.isNotEmpty;
    if (value is BigInt) return value != BigInt.zero;
    return true;
  }

  num toNumber(Object? value) {
    if (value is num) return value;
    if (value == null) return 0;
    if (identical(value, undefined)) return double.nan;
    if (value is bool) return value ? 1 : 0;
    if (value is String) return stringToNumber(value);
    if (value is JsObject) return toNumber(toPrimitive(value, 'number'));
    if (value is JsSymbol) {
      throwError('TypeError', 'Cannot convert a Symbol value to a number');
    }
    if (value is BigInt) {
      throwError('TypeError', 'Cannot convert a BigInt value to a number');
    }
    return double.nan;
  }

  num stringToNumber(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;
    if (trimmed == 'Infinity' || trimmed == '+Infinity') return double.infinity;
    if (trimmed == '-Infinity') return double.negativeInfinity;
    if (trimmed.length > 2 && trimmed.codeUnitAt(0) == 0x30) {
      final prefix = trimmed.codeUnitAt(1) | 0x20;
      final radix = switch (prefix) {
        0x78 => 16,
        0x6F => 8,
        0x62 => 2,
        _ => 0,
      };
      if (radix != 0) {
        return int.tryParse(trimmed.substring(2), radix: radix) ?? double.nan;
      }
    }
    if (!_numericString.hasMatch(trimmed)) return double.nan;
    final parsed = num.tryParse(trimmed);
    if (parsed == null) return double.nan;
    if (parsed is double &&
        parsed == parsed.truncateToDouble() &&
        parsed.abs() < 9007199254740992) {
      return parsed.toInt();
    }
    return parsed;
  }

  int toInt32(Object? value) {
    final number = toNumber(value);
    if (number is int) {
      if (number >= -0x80000000 && number <= 0x7FFFFFFF) return number;
      return _wrap32(number);
    }
    final double d = number.toDouble();
    if (d.isNaN || d.isInfinite) return 0;
    final truncated = d.truncateToDouble();
    final modulo = truncated % 4294967296.0;
    return _wrap32(modulo.toInt());
  }

  int _wrap32(int value) {
    final wrapped = value & 0xFFFFFFFF;
    if (wrapped >= 0x80000000) return wrapped - 0x100000000;
    return wrapped;
  }

  int toUint32(Object? value) => toInt32(value) & 0xFFFFFFFF;

  /// The integer part, clamped to the `int` range, for indices and counts.
  int toInteger(Object? value) {
    final number = toNumber(value);
    if (number is int) return number;
    final d = number.toDouble();
    if (d.isNaN) return 0;
    if (d.isInfinite) {
      if (d > 0) return 0x7FFFFFFFFFFFF;
      return -0x7FFFFFFFFFFFF;
    }
    return d.truncate();
  }

  String toStringValue(Object? value) {
    if (value is String) return value;
    if (value is num) return numberToString(value);
    if (value == null) return 'null';
    if (identical(value, undefined)) return 'undefined';
    if (value is bool) return value ? 'true' : 'false';
    if (value is JsObject) return toStringValue(toPrimitive(value, 'string'));
    if (value is JsSymbol) {
      throwError('TypeError', 'Cannot convert a Symbol value to a string');
    }
    return value.toString();
  }

  /// The key a value names a property by.
  String toPropertyKey(Object? value) {
    if (value is String) return value;
    if (value is int) return value.toString();
    if (value is JsSymbol) return value.key;
    if (value is JsObject) {
      final primitive = toPrimitive(value, 'string');
      if (primitive is JsSymbol) return primitive.key;
      return toStringValue(primitive);
    }
    return toStringValue(value);
  }

  Object? toPrimitive(Object? value, String hint) {
    if (value is! JsObject) return value;
    final custom = getProp(value, '@@toPrimitive');
    if (custom is JsFunction) {
      final result = call1(custom, value, hint);
      if (result is! JsObject) return result;
      throwError('TypeError', 'Cannot convert object to primitive value');
    }
    final order = switch (hint) {
      'string' => const ['toString', 'valueOf'],
      _ => const ['valueOf', 'toString'],
    };
    if (value is JsDate && hint == 'default') {
      return toPrimitive(value, 'string');
    }
    for (final name in order) {
      final candidate = getProp(value, name);
      if (candidate is JsFunction) {
        final result = callFunction(candidate, value, const []);
        if (result is! JsObject) return result;
      }
    }
    throwError('TypeError', 'Cannot convert object to primitive value');
  }

  JsObject toObject(Object? value) {
    if (value is JsObject) return value;
    if (value == null || identical(value, undefined)) {
      throwError('TypeError', 'Cannot convert undefined or null to object');
    }
    final boxed = switch (value) {
      String() => JsHostObject(stringProto, value, kind: 'String'),
      num() => JsHostObject(numberProto, value, kind: 'Number'),
      bool() => JsHostObject(booleanProto, value, kind: 'Boolean'),
      JsSymbol() => JsHostObject(symbolProto, value, kind: 'Symbol'),
      BigInt() => JsHostObject(bigintProto, value, kind: 'BigInt'),
      _ => newObject(),
    };
    return boxed;
  }

  String typeOf(Object? value) {
    if (identical(value, undefined)) return 'undefined';
    if (value == null) return 'object';
    if (value is bool) return 'boolean';
    if (value is num) return 'number';
    if (value is String) return 'string';
    if (value is JsFunction) return 'function';
    if (value is JsSymbol) return 'symbol';
    if (value is BigInt) return 'bigint';
    return 'object';
  }

  bool strictEquals(Object? a, Object? b) {
    if (a is num && b is num) return a == b;
    if (a is String && b is String) return a == b;
    if (a is bool && b is bool) return a == b;
    if (a is BigInt && b is BigInt) return a == b;
    return identical(a, b);
  }

  bool looseEquals(Object? a, Object? b) {
    if (a is num && b is num) return a == b;
    if (a is String && b is String) return a == b;
    final aNullish = a == null || identical(a, undefined);
    final bNullish = b == null || identical(b, undefined);
    if (aNullish || bNullish) return aNullish && bNullish;
    if (a is JsObject && b is JsObject) return identical(a, b);
    if (a is bool) return looseEquals(a ? 1 : 0, b);
    if (b is bool) return looseEquals(a, b ? 1 : 0);
    if (a is BigInt || b is BigInt) {
      final order = _compareBig(a, b);
      return order == 0;
    }
    if (a is num && b is String) return a == stringToNumber(b);
    if (a is String && b is num) return stringToNumber(a) == b;
    if (a is JsObject) return looseEquals(toPrimitive(a, 'default'), b);
    if (b is JsObject) return looseEquals(a, toPrimitive(b, 'default'));
    return identical(a, b);
  }

  /// `SameValueZero`, as used by `includes`, `Map` and `Set`.
  bool sameValueZero(Object? a, Object? b) {
    if (a is num && b is num) {
      if (a.isNaN && b.isNaN) return true;
      return a == b;
    }
    return strictEquals(a, b);
  }

  /// The result of `a < b`, or `null` when either side is NaN.
  bool? lessThan(Object? a, Object? b) {
    final left = toPrimitive(a, 'number');
    final right = toPrimitive(b, 'number');
    if (left is String && right is String) return left.compareTo(right) < 0;
    if (left is BigInt || right is BigInt) {
      final order = _compareBig(left, right);
      if (order == null) return null;
      return order < 0;
    }
    final x = toNumber(left);
    final y = toNumber(right);
    if (x.isNaN || y.isNaN) return null;
    return x < y;
  }

  String _joined(String a, String b) {
    final length = a.length + b.length;
    if (length >= Interpreter.shortString) {
      chargeString(length, math.min(a.length, b.length));
    }
    return a + b;
  }

  Object? add(Object? a, Object? b) {
    if (a is num && b is num) return fitNumber(a + b);
    if (a is String && b is String) return _joined(a, b);
    final left = toPrimitive(a, 'default');
    final right = toPrimitive(b, 'default');
    if (left is String || right is String) {
      return _joined(toStringValue(left), toStringValue(right));
    }
    if (left is BigInt || right is BigInt) {
      if (left is BigInt && right is BigInt) return left + right;
      _mixError();
    }
    return toNumber(left) + toNumber(right);
  }

  Never _mixError() => throwError(
    'TypeError',
    'Cannot mix BigInt and other types, use explicit conversions',
  );

  /// Compares a BigInt with a number, string or BigInt: -1, 0 or 1, or `null`
  /// when the other side is NaN or not numeric.
  int? _compareBig(Object? a, Object? b) {
    final left = switch (a) {
      final String text => BigInt.tryParse(text.trim()) ?? double.nan,
      _ => a,
    };
    final right = switch (b) {
      final String text => BigInt.tryParse(text.trim()) ?? double.nan,
      _ => b,
    };
    if (left is BigInt && right is BigInt) return left.compareTo(right);
    if (left is BigInt && right is num) return _compareBigNumber(left, right);
    if (left is num && right is BigInt) {
      final flipped = _compareBigNumber(right, left);
      if (flipped == null) return null;
      return -flipped;
    }
    return null;
  }

  int? _compareBigNumber(BigInt big, num number) {
    if (number.isNaN) return null;
    if (number.isInfinite) {
      return switch (number > 0) {
        true => -1,
        false => 1,
      };
    }
    final whole = number.floor();
    final order = big.compareTo(BigInt.from(whole));
    if (order != 0) return order;
    return switch (number > whole) {
      true => -1,
      false => 0,
    };
  }

  /// The operand of an arithmetic operator: a BigInt stays one, anything
  /// else becomes a number.
  Object _numeric(Object? value) {
    final primitive = toPrimitive(value, 'number');
    if (primitive is BigInt) return primitive;
    return toNumber(primitive);
  }

  /// `a * b`, keeping the sign of a zero result: `0 * -1` is `-0`, and
  /// rounding an integer product that no longer fits 53 bits.
  num multiply(num a, num b) {
    if (a is int && b is int) {
      if (((a + 0x80000000) | (b + 0x80000000)) >>> 32 != 0) {
        return a.toDouble() * b.toDouble();
      }
      final product = a * b;
      if (product == 0) {
        return switch (a < 0 || b < 0) {
          true => -0.0,
          false => 0,
        };
      }
      return fitNumber(product);
    }
    return a * b;
  }

  /// `-value`, for numbers and BigInts.
  Object negate(Object? value) {
    final operand = _numeric(value);
    if (operand is BigInt) return -operand;
    final number = operand as num;
    if (number is int && number == 0) return -0.0;
    return -number;
  }

  /// A binary arithmetic or bitwise operator on any two values.
  Object? binaryNumeric(NumericOp op, Object? a, Object? b) {
    final left = _numeric(a);
    final right = _numeric(b);
    if (left is BigInt || right is BigInt) {
      if (left is! BigInt || right is! BigInt) _mixError();
      return _bigArithmetic(op, left, right);
    }
    final x = left as num;
    final y = right as num;
    return switch (op) {
      NumericOp.sub => fitNumber(x - y),
      NumericOp.mul => multiply(x, y),
      NumericOp.div => _divide(x, y),
      NumericOp.mod => remainder(x, y),
      NumericOp.pow => power(x, y),
      NumericOp.bitAnd => toInt32(x) & toInt32(y),
      NumericOp.bitOr => toInt32(x) | toInt32(y),
      NumericOp.bitXor => toInt32(x) ^ toInt32(y),
      NumericOp.shl => _wrap32(toInt32(x) << (toUint32(y) & 31)),
      NumericOp.shr => toInt32(x) >> (toUint32(y) & 31),
      NumericOp.ushr => toUint32(x) >> (toUint32(y) & 31),
    };
  }

  Object _bigArithmetic(NumericOp op, BigInt x, BigInt y) {
    switch (op) {
      case NumericOp.sub:
        return x - y;
      case NumericOp.mul:
        return x * y;
      case NumericOp.div:
        if (y == BigInt.zero) throwError('RangeError', 'Division by zero');
        return x ~/ y;
      case NumericOp.mod:
        if (y == BigInt.zero) throwError('RangeError', 'Division by zero');
        return x.remainder(y);
      case NumericOp.pow:
        if (y.isNegative) {
          throwError('RangeError', 'Exponent must be non-negative');
        }
        return x.pow(y.toInt());
      case NumericOp.bitAnd:
        return x & y;
      case NumericOp.bitOr:
        return x | y;
      case NumericOp.bitXor:
        return x ^ y;
      case NumericOp.shl:
        return _shiftBig(x, y.toInt());
      case NumericOp.shr:
        return _shiftBig(x, -y.toInt());
      case NumericOp.ushr:
        throwError(
          'TypeError',
          'BigInts have no unsigned right shift, use >> instead',
        );
    }
  }

  BigInt _shiftBig(BigInt value, int by) => switch (by >= 0) {
    true => value << by,
    false => value >> -by,
  };

  /// Floating-point remainder with JavaScript's sign rules.
  num remainder(num a, num b) {
    if (a is int && b is int) {
      if (b == 0) return double.nan;
      final result = a.remainder(b);
      if (result == 0 && a < 0) return -0.0;
      return result;
    }
    final x = a.toDouble();
    final y = b.toDouble();
    if (y == 0 || x.isInfinite || x.isNaN || y.isNaN) return double.nan;
    if (y.isInfinite) return a;
    return x.remainder(y);
  }

  num power(num base, num exponent) {
    if (exponent == 0) return 1;
    if (base is int && exponent is int && exponent > 0 && exponent < 64) {
      final approximate = math.pow(base.toDouble(), exponent.toDouble());
      if (approximate.abs() >= _maxSafeInt) return approximate;
      return math.pow(base, exponent);
    }
    if (base.isNaN || exponent.isNaN) return double.nan;
    if (base.abs() == 1 && exponent.isInfinite) return double.nan;
    return math.pow(base.toDouble(), exponent.toDouble());
  }
}

/// Rewrites Dart's `1.2345e+20` as plain digits, as JavaScript prints
/// integers below 1e21.
String _expandExponent(String text) {
  final match = RegExp(r'^(-?)(\d)(?:\.(\d+))?e\+?(\d+)$').firstMatch(text);
  if (match == null) return text;
  final sign = match.group(1) ?? '';
  final digits = '${match.group(2)}${match.group(3) ?? ''}';
  final exponent = int.parse(match.group(4) ?? '0');
  final padding = exponent + 1 - digits.length;
  if (padding < 0) return text;
  return '$sign$digits${'0' * padding}';
}
