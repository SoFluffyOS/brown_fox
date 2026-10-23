import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

const List<String> _days = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
const List<String> _longMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const List<String> _longDays = [
  'Sunday',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
];

extension DateBuiltins on Interpreter {
  void installDate() {
    final proto = JsObject(objectProto)..hidesFromEnumeration = true;
    final constructor = defineConstructor(
      'Date',
      proto,
      (_, _) => _format(DateTime.now()),
      (args, target) =>
          JsDate(prototypeFor(target, proto), _fromArguments(args)),
      arity: 7,
    );
    method(constructor, 'now', (_, _) => DateTime.now().millisecondsSinceEpoch);
    method(
      constructor,
      'parse',
      (_, args) => _parse(toStringValue(argAt(args, 0))),
      arity: 1,
    );
    method(constructor, 'UTC', (_, args) {
      final parts = [for (final part in args) toInteger(part)];
      while (parts.length < 7) {
        parts.add(parts.length == 2 ? 1 : 0);
      }
      return DateTime.utc(
        parts[0],
        parts[1] + 1,
        parts[2],
        parts[3],
        parts[4],
        parts[5],
        parts[6],
      ).millisecondsSinceEpoch;
    }, arity: 7);

    JsDate self(Object? value) {
      if (value is JsDate) return value;
      throwError('TypeError', 'this is not a Date object');
    }

    DateTime local(JsDate date) =>
        DateTime.fromMillisecondsSinceEpoch(date.millis.toInt());
    DateTime utc(JsDate date) =>
        DateTime.fromMillisecondsSinceEpoch(date.millis.toInt(), isUtc: true);

    void getter(
      String name,
      num Function(DateTime) read, {
      bool inUtc = false,
    }) {
      method(proto, name, (thisValue, _) {
        final date = self(thisValue);
        if (date.millis.isNaN) return double.nan;
        return read(inUtc ? utc(date) : local(date));
      });
    }

    for (final inUtc in const [false, true]) {
      final prefix = inUtc ? 'getUTC' : 'get';
      getter('${prefix}FullYear', (d) => d.year, inUtc: inUtc);
      getter('${prefix}Month', (d) => d.month - 1, inUtc: inUtc);
      getter('${prefix}Date', (d) => d.day, inUtc: inUtc);
      getter('${prefix}Day', (d) => d.weekday % 7, inUtc: inUtc);
      getter('${prefix}Hours', (d) => d.hour, inUtc: inUtc);
      getter('${prefix}Minutes', (d) => d.minute, inUtc: inUtc);
      getter('${prefix}Seconds', (d) => d.second, inUtc: inUtc);
      getter('${prefix}Milliseconds', (d) => d.millisecond, inUtc: inUtc);
    }
    method(proto, 'getTime', (thisValue, _) => self(thisValue).millis);
    method(proto, 'valueOf', (thisValue, _) => self(thisValue).millis);
    method(
      proto,
      'getYear',
      (thisValue, _) => local(self(thisValue)).year - 1900,
    );
    method(
      proto,
      'getTimezoneOffset',
      (thisValue, _) => -local(self(thisValue)).timeZoneOffset.inMinutes,
    );

    void setter(
      String name,
      DateTime Function(DateTime, List<int>) apply, {
      bool inUtc = false,
    }) {
      method(proto, name, (thisValue, args) {
        final date = self(thisValue);
        final base = switch (inUtc) {
          true => utc(date),
          false => local(date),
        };
        final updated = apply(base, [
          for (final argument in args) toInteger(argument),
        ]);
        date.millis = updated.millisecondsSinceEpoch.toDouble();
        return date.millis;
      }, arity: 1);
    }

    for (final inUtc in const [false, true]) {
      final prefix = inUtc ? 'setUTC' : 'set';
      DateTime make(
        int year,
        int month,
        int day,
        int h,
        int m,
        int s,
        int ms,
      ) => inUtc
          ? DateTime.utc(year, month, day, h, m, s, ms)
          : DateTime(year, month, day, h, m, s, ms);
      setter(
        '${prefix}FullYear',
        (d, a) => make(
          a[0],
          a.length > 1 ? a[1] + 1 : d.month,
          a.length > 2 ? a[2] : d.day,
          d.hour,
          d.minute,
          d.second,
          d.millisecond,
        ),
        inUtc: inUtc,
      );
      setter(
        '${prefix}Month',
        (d, a) => make(
          d.year,
          a[0] + 1,
          a.length > 1 ? a[1] : d.day,
          d.hour,
          d.minute,
          d.second,
          d.millisecond,
        ),
        inUtc: inUtc,
      );
      setter(
        '${prefix}Date',
        (d, a) => make(
          d.year,
          d.month,
          a[0],
          d.hour,
          d.minute,
          d.second,
          d.millisecond,
        ),
        inUtc: inUtc,
      );
      setter(
        '${prefix}Hours',
        (d, a) => make(
          d.year,
          d.month,
          d.day,
          a[0],
          a.length > 1 ? a[1] : d.minute,
          a.length > 2 ? a[2] : d.second,
          a.length > 3 ? a[3] : d.millisecond,
        ),
        inUtc: inUtc,
      );
      setter(
        '${prefix}Minutes',
        (d, a) => make(
          d.year,
          d.month,
          d.day,
          d.hour,
          a[0],
          a.length > 1 ? a[1] : d.second,
          a.length > 2 ? a[2] : d.millisecond,
        ),
        inUtc: inUtc,
      );
      setter(
        '${prefix}Seconds',
        (d, a) => make(
          d.year,
          d.month,
          d.day,
          d.hour,
          d.minute,
          a[0],
          a.length > 1 ? a[1] : d.millisecond,
        ),
        inUtc: inUtc,
      );
      setter(
        '${prefix}Milliseconds',
        (d, a) => make(
          d.year,
          d.month,
          d.day,
          d.hour,
          d.minute,
          d.second,
          a[0],
        ),
        inUtc: inUtc,
      );
    }
    method(proto, 'setTime', (thisValue, args) {
      final date = self(thisValue);
      date.millis = toNumber(argAt(args, 0)).toDouble();
      return date.millis;
    }, arity: 1);

    method(proto, 'toISOString', (thisValue, _) {
      final date = self(thisValue);
      if (date.millis.isNaN) throwError('RangeError', 'Invalid time value');
      return utc(date).toIso8601String();
    });
    method(proto, 'toJSON', (thisValue, _) {
      final date = self(thisValue);
      if (date.millis.isNaN) return null;
      return utc(date).toIso8601String();
    });
    method(proto, 'toString', (thisValue, _) {
      final date = self(thisValue);
      if (date.millis.isNaN) return 'Invalid Date';
      return _format(local(date));
    });
    method(proto, 'toDateString', (thisValue, _) {
      final d = local(self(thisValue));
      return '${_days[d.weekday % 7]} ${_months[d.month - 1]} ${_two(d.day)} ${d.year}';
    });
    method(proto, 'toTimeString', (thisValue, _) {
      final d = local(self(thisValue));
      return '${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)} ${_zone(d)}';
    });
    method(proto, 'toUTCString', (thisValue, _) {
      final d = utc(self(thisValue));
      return '${_days[d.weekday % 7]}, ${_two(d.day)} ${_months[d.month - 1]} ${d.year} ${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)} GMT';
    });
    method(
      proto,
      'toLocaleDateString',
      (thisValue, args) => _localeDate(local(self(thisValue)), argAt(args, 1)),
    );
    method(
      proto,
      'toLocaleTimeString',
      (thisValue, _) => _localeTime(local(self(thisValue))),
    );
    method(proto, 'toLocaleString', (thisValue, _) {
      final d = local(self(thisValue));
      return '${_localeDate(d, undefined)}, ${_localeTime(d)}';
    });
  }

  double _fromArguments(List<Object?> args) {
    if (args.isEmpty) return DateTime.now().millisecondsSinceEpoch.toDouble();
    if (args.length == 1) {
      final value = args.first;
      if (value is JsDate) return value.millis;
      final primitive = toPrimitive(value, 'default');
      if (primitive is String) return _parse(primitive).toDouble();
      return toNumber(primitive).toDouble();
    }
    final parts = [for (final part in args) toInteger(part)];
    while (parts.length < 7) {
      parts.add(parts.length == 2 ? 1 : 0);
    }
    var year = parts[0];
    if (year >= 0 && year <= 99) year += 1900;
    return DateTime(
      year,
      parts[1] + 1,
      parts[2],
      parts[3],
      parts[4],
      parts[5],
      parts[6],
    ).millisecondsSinceEpoch.toDouble();
  }

  num _parse(String text) {
    final trimmed = text.trim();
    final dateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(trimmed);
    var parsed = DateTime.tryParse(switch (dateOnly) {
      true => '${trimmed}T00:00:00Z',
      false => trimmed,
    });
    parsed ??= _parseLoose(trimmed);
    if (parsed == null) return double.nan;
    return parsed.millisecondsSinceEpoch;
  }

  DateTime? _parseLoose(String text) {
    final match = RegExp(
      r'^(?:[A-Za-z]{3},?\s+)?([A-Za-z]{3,9})\s+(\d{1,2}),?\s+(\d{4})(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?',
    ).firstMatch(text);
    if (match == null) return null;
    final monthName = (match.group(1) ?? '').substring(0, 3).toLowerCase();
    final month = _months.indexWhere((name) => name.toLowerCase() == monthName);
    if (month < 0) return null;
    return DateTime(
      int.parse(match.group(3) ?? '0'),
      month + 1,
      int.parse(match.group(2) ?? '1'),
      int.tryParse(match.group(4) ?? '') ?? 0,
      int.tryParse(match.group(5) ?? '') ?? 0,
      int.tryParse(match.group(6) ?? '') ?? 0,
    );
  }

  String _two(int value) => value.toString().padLeft(2, '0');

  String _zone(DateTime date) {
    final offset = date.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final minutes = offset.inMinutes.abs();
    return 'GMT$sign${_two(minutes ~/ 60)}${_two(minutes % 60)}';
  }

  String _format(DateTime date) =>
      '${_days[date.weekday % 7]} ${_months[date.month - 1]} ${_two(date.day)} ${date.year} ${_two(date.hour)}:${_two(date.minute)}:${_two(date.second)} ${_zone(date)}';

  String _localeDate(DateTime date, Object? options) {
    if (options is JsObject) {
      final month = options.lookup('month');
      final weekday = options.lookup('weekday');
      final year = options.lookup('year');
      final day = options.lookup('day');
      final parts = <String>[];
      final monthText = switch (month) {
        'long' => _longMonths[date.month - 1],
        'short' => _months[date.month - 1],
        '2-digit' => _two(date.month),
        'numeric' => '${date.month}',
        _ => null,
      };
      final weekdayText = switch (weekday) {
        'long' => _longDays[date.weekday % 7],
        'short' => _days[date.weekday % 7],
        _ => null,
      };
      if (monthText != null && (month == 'long' || month == 'short')) {
        final head = [
          ?weekdayText,
          '$monthText${day != null && !identical(day, missing) ? ' ${date.day}' : ''}',
        ].join(', ');
        final tail = switch (year) {
          'numeric' || '2-digit' => ', ${date.year}',
          _ => '',
        };
        return '$head$tail';
      }
      if (weekdayText != null) parts.add(weekdayText);
    }
    return '${date.month}/${date.day}/${date.year}';
  }

  String _localeTime(DateTime date) {
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    return '$hour:${_two(date.minute)}:${_two(date.second)} ${date.hour < 12 ? 'AM' : 'PM'}';
  }
}
