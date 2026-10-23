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

final RegExp _numericString = RegExp(
  r'^[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?$',
);

extension Conversions on Interpreter {
  bool toBoolean(Object? value) {
    if (value is bool) return value;
    if (value == null || identical(value, undefined)) return false;
    if (value is num) return value != 0 && !value.isNaN;
    if (value is String) return value.isNotEmpty;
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
      final result = callFunction(custom, value, [hint]);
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
    return 'object';
  }

  bool strictEquals(Object? a, Object? b) {
    if (a is num && b is num) return a == b;
    if (a is String && b is String) return a == b;
    if (a is bool && b is bool) return a == b;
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
    final x = toNumber(left);
    final y = toNumber(right);
    if (x.isNaN || y.isNaN) return null;
    return x < y;
  }

  Object? add(Object? a, Object? b) {
    if (a is num && b is num) return a + b;
    if (a is String && b is String) return a + b;
    final left = toPrimitive(a, 'default');
    final right = toPrimitive(b, 'default');
    if (left is String || right is String) {
      return toStringValue(left) + toStringValue(right);
    }
    return toNumber(left) + toNumber(right);
  }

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
      final result = math.pow(base, exponent);
      if (result is int && result.abs() < 9007199254740992) return result;
      return result.toDouble();
    }
    if (base.isNaN || exponent.isNaN) return double.nan;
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
