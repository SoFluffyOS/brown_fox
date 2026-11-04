import 'package:fluffy_js/src/builtins/civil_time.dart';
import 'package:fluffy_js/src/builtins/date_parse.dart';
import 'package:fluffy_js/src/builtins/date_zone.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/intl/zones.dart';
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

/// Long names for the abbreviations the platform reports for its zone.
const Map<String, String> _zoneLongNames = {
  'UTC': 'Coordinated Universal Time',
  'GMT': 'Greenwich Mean Time',
  'BST': 'British Summer Time',
  'IST': 'India Standard Time',
  'JST': 'Japan Standard Time',
  'KST': 'Korean Standard Time',
  'HKT': 'Hong Kong Standard Time',
  'CET': 'Central European Standard Time',
  'CEST': 'Central European Summer Time',
  'EET': 'Eastern European Standard Time',
  'EEST': 'Eastern European Summer Time',
  'WET': 'Western European Standard Time',
  'WEST': 'Western European Summer Time',
  'MSK': 'Moscow Standard Time',
  'AEST': 'Australian Eastern Standard Time',
  'AEDT': 'Australian Eastern Daylight Time',
  'NZST': 'New Zealand Standard Time',
  'NZDT': 'New Zealand Daylight Time',
};

/// The platform's zone, shared by every interpreter in the process.
final LocalZoneOffsets _localZone = LocalZoneOffsets();

/// Long zone names by abbreviation and offset, since finding one walks the
/// zone table.
final Map<String, String> _zoneNames = {};

extension DateBuiltins on Interpreter {
  void installDate() {
    final proto = JsObject(objectProto)..hidesFromEnumeration = true;
    final constructor = defineConstructor(
      'Date',
      proto,
      (_, _) => _format(
        DateTime.fromMillisecondsSinceEpoch(epochNow().floor()),
      ),
      (args, target) =>
          JsDate(prototypeFor(target, proto), _fromArguments(args)),
      arity: 7,
    );
    method(constructor, 'now', (_, _) => epochNow().floor());
    method(
      constructor,
      'parse',
      (_, args) => parseDateText(toStringValue(argAt(args, 0))),
      arity: 1,
    );
    method(constructor, 'UTC', (_, args) {
      final parts = _calendarParts(args);
      if (parts == null) return double.nan;
      return _calendarTime(parts, inUtc: true);
    }, arity: 7);

    JsDate self(Object? value) {
      if (value is JsDate) return value;
      throwError('TypeError', 'this is not a Date object');
    }

    final zone = _localZone;
    DateTime local(JsDate date) =>
        DateTime.fromMillisecondsSinceEpoch(date.millis.toInt());
    // For reading fields only: a UTC date holding the local wall clock.
    DateTime wall(JsDate date) => zone.wallClock(date.millis.toInt());
    DateTime utc(JsDate date) =>
        DateTime.fromMillisecondsSinceEpoch(date.millis.toInt(), isUtc: true);

    // A getter reads its field from the time value shifted to the wall clock
    // for local time, without building a date.
    void getter(
      String name,
      int Function(int millis) read, {
      bool inUtc = false,
    }) {
      method(proto, name, (thisValue, _) {
        final date = self(thisValue);
        if (date.millis.isNaN) return double.nan;
        final millis = date.millis.toInt();
        return read(switch (inUtc) {
          true => millis,
          false => millis + zone.offsetAt(millis),
        });
      });
    }

    for (final inUtc in const [false, true]) {
      final prefix = inUtc ? 'getUTC' : 'get';
      getter('${prefix}FullYear', CivilTime.year, inUtc: inUtc);
      getter('${prefix}Month', (t) => CivilTime.month(t) - 1, inUtc: inUtc);
      getter('${prefix}Date', CivilTime.day, inUtc: inUtc);
      getter('${prefix}Day', CivilTime.weekday, inUtc: inUtc);
      getter('${prefix}Hours', CivilTime.hour, inUtc: inUtc);
      getter('${prefix}Minutes', CivilTime.minute, inUtc: inUtc);
      getter('${prefix}Seconds', CivilTime.second, inUtc: inUtc);
      getter('${prefix}Milliseconds', CivilTime.millisecond, inUtc: inUtc);
    }
    method(proto, 'getTime', (thisValue, _) => self(thisValue).millis);
    method(proto, 'valueOf', (thisValue, _) => self(thisValue).millis);
    method(
      proto,
      'getYear',
      (thisValue, _) => switch (self(thisValue)) {
        final date when date.millis.isNaN => double.nan,
        final date => wall(date).year - 1900,
      },
    );
    method(
      proto,
      'getTimezoneOffset',
      (thisValue, _) => switch (self(thisValue).millis) {
        final millis when millis.isNaN => double.nan,
        final millis => -zone.offsetAt(millis.toInt()) ~/ 60000,
      },
    );

    void setter(
      String name,
      DateTime Function(DateTime, List<int>) apply, {
      bool inUtc = false,
    }) {
      method(proto, name, (thisValue, args) {
        final date = self(thisValue);
        final numbers = [for (final argument in args) toNumber(argument)];
        final unusable = numbers.any(
          (value) => value.isNaN || value.isInfinite,
        );
        final isYear = name.endsWith('FullYear');
        if (date.millis.isNaN && !isYear || args.isEmpty || unusable) {
          date.millis = double.nan;
          return date.millis;
        }
        final base = switch ((date.millis.isNaN, inUtc)) {
          (true, true) => DateTime.utc(1970),
          (true, false) => DateTime(1970),
          (false, true) => utc(date),
          (false, false) => local(date),
        };
        try {
          final updated = apply(base, [
            for (final value in numbers) value.truncate(),
          ]);
          date.millis = _timeClip(updated.millisecondsSinceEpoch.toDouble());
        } on ArgumentError {
          date.millis = double.nan;
        }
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
      date.millis = _timeClip(toNumber(argAt(args, 0)).toDouble());
      return date.millis;
    }, arity: 1);

    method(proto, 'toISOString', (thisValue, _) {
      final date = self(thisValue);
      if (date.millis.isNaN) throwError('RangeError', 'Invalid time value');
      return _isoString(utc(date));
    });
    method(proto, 'toJSON', (thisValue, _) {
      final time = toPrimitive(thisValue, 'number');
      if (time is num && (time.isNaN || time.isInfinite)) return null;
      final custom = getProp(thisValue, 'toISOString');
      if (custom is! JsFunction) {
        throwError('TypeError', 'toISOString is not a function');
      }
      return callFunction(custom, thisValue, const []);
    });
    method(proto, '@@toPrimitive', (thisValue, args) {
      if (thisValue is! JsObject) {
        throwError(
          'TypeError',
          'Date.prototype[Symbol.toPrimitive] called on non-object',
        );
      }
      final hint = argAt(args, 0);
      final order = switch (hint) {
        'string' || 'default' => const ['toString', 'valueOf'],
        'number' => const ['valueOf', 'toString'],
        _ => throwError('TypeError', 'Invalid hint: ${toStringValue(hint)}'),
      };
      for (final name in order) {
        final candidate = getProp(thisValue, name);
        if (candidate is! JsFunction) continue;
        final result = callFunction(candidate, thisValue, const []);
        if (result is! JsObject) return result;
      }
      throwError('TypeError', 'Cannot convert object to primitive value');
    }, arity: 1);
    method(proto, 'toString', (thisValue, _) {
      final date = self(thisValue);
      if (date.millis.isNaN) return 'Invalid Date';
      return _format(local(date));
    });
    method(proto, 'toDateString', (thisValue, _) {
      final date = self(thisValue);
      if (date.millis.isNaN) return 'Invalid Date';
      final d = local(date);
      return '${_days[d.weekday % 7]} ${_months[d.month - 1]} ${_two(d.day)} ${_year(d.year)}';
    });
    method(proto, 'toTimeString', (thisValue, _) {
      final date = self(thisValue);
      if (date.millis.isNaN) return 'Invalid Date';
      final d = local(date);
      return '${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)} ${_zone(d)}';
    });
    method(proto, 'toUTCString', (thisValue, _) {
      final date = self(thisValue);
      if (date.millis.isNaN) return 'Invalid Date';
      final d = utc(date);
      return '${_days[d.weekday % 7]}, ${_two(d.day)} ${_months[d.month - 1]} ${_year(d.year)} ${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)} GMT';
    });
    alias(proto, 'toGMTString', 'toUTCString');
    proto.nonEnumerable = {...?proto.nonEnumerable, 'toGMTString'};
  }

  double _fromArguments(List<Object?> args) {
    if (args.isEmpty) return epochNow().floorToDouble();
    if (args.length == 1) {
      final value = args.first;
      if (value is JsDate) return value.millis;
      final primitive = toPrimitive(value, 'default');
      if (primitive is String) return parseDateText(primitive);
      return _timeClip(toNumber(primitive).toDouble());
    }
    final parts = _calendarParts(args, twoDigitYears: true);
    if (parts == null) return double.nan;
    return _calendarTime(parts, inUtc: false);
  }

  /// The time value of calendar [parts], or NaN when it is out of range.
  double _calendarTime(List<int> parts, {required bool inUtc}) {
    final naive = _naiveMillis(parts);
    if (naive.isNaN || naive.abs() > 8.64e15 + 2 * 86400000) {
      return double.nan;
    }
    if (inUtc) return _timeClip(naive);
    if (_localZone.instantOf(naive.toInt()) case final instant?) {
      return _timeClip(instant.toDouble());
    }
    final fields = DateTime.fromMillisecondsSinceEpoch(
      naive.toInt(),
      isUtc: true,
    );
    final local = DateTime(
      fields.year,
      fields.month,
      fields.day,
      fields.hour,
      fields.minute,
      fields.second,
      fields.millisecond,
    );
    return _timeClip(local.millisecondsSinceEpoch.toDouble());
  }

  /// Milliseconds since the epoch of calendar [parts] read as UTC, computed
  /// in doubles so oversized fields cannot wrap.
  double _naiveMillis(List<int> parts) {
    final months = parts[0] * 12.0 + parts[1];
    if (months.abs() > 4e6) return double.nan;
    final year = (months / 12).floor();
    final month = months.toInt() - year * 12 + 1;
    // Days from civil, for the first day of the month.
    final shifted = switch (month <= 2) {
      true => year - 1,
      false => year,
    };
    final era = (shifted / 400).floor();
    final yearOfEra = shifted - era * 400;
    final monthIndex = (month + 9) % 12;
    final dayOfYear = (153 * monthIndex + 2) ~/ 5;
    final dayOfEra =
        yearOfEra * 365 + yearOfEra ~/ 4 - yearOfEra ~/ 100 + dayOfYear;
    final days = era * 146097.0 + dayOfEra - 719468 + (parts[2] - 1);
    return (((days * 24 + parts[3]) * 60 + parts[4]) * 60 + parts[5]) * 1000 +
        parts[6];
  }

  /// Year, zero-based month, day, hour, minute, second and millisecond from
  /// the arguments of `new Date(y, m, ...)` or `Date.UTC`, or `null` when
  /// one of them is not a finite number.
  List<int>? _calendarParts(List<Object?> args, {bool twoDigitYears = true}) {
    final numbers = [for (final part in args) toNumber(part).toDouble()];
    if (numbers.isEmpty) return null;
    final unusable = numbers.any(
      (value) => value.isNaN || value.isInfinite || value.abs() > 1e17,
    );
    if (unusable) return null;
    final parts = [for (final value in numbers) value.truncate()];
    while (parts.length < 7) {
      parts.add(parts.length == 2 ? 1 : 0);
    }
    if (twoDigitYears && parts[0] >= 0 && parts[0] <= 99) parts[0] += 1900;
    return parts;
  }

  /// The time value a JavaScript Date can hold, or NaN.
  double _timeClip(double time) {
    if (time.isNaN || time.isInfinite || time.abs() > 8.64e15) {
      return double.nan;
    }
    return time.truncateToDouble() + 0;
  }

  String _year(int year) => switch (year < 0) {
    true => '-${(-year).toString().padLeft(4, '0')}',
    false => year.toString().padLeft(4, '0'),
  };

  String _isoString(DateTime date) {
    final year = date.year;
    final text = switch (year >= 0 && year <= 9999) {
      true => year.toString().padLeft(4, '0'),
      false =>
        '${year < 0 ? '-' : '+'}${year.abs().toString().padLeft(6, '0')}',
    };
    return '$text-${_two(date.month)}-${_two(date.day)}T${_two(date.hour)}:${_two(date.minute)}:${_two(date.second)}.${date.millisecond.toString().padLeft(3, '0')}Z';
  }

  String _two(int value) => value.toString().padLeft(2, '0');

  String _zone(DateTime date) {
    final offset = date.timeZoneOffset;
    final sign = switch (offset.isNegative) {
      true => '-',
      false => '+',
    };
    final minutes = offset.inMinutes.abs();
    final numeric = 'GMT$sign${_two(minutes ~/ 60)}${_two(minutes % 60)}';
    return '$numeric (${_zoneName(date)})';
  }

  /// The long name of the system zone, as the browsers print after the
  /// offset in `Date.prototype.toString`.
  String _zoneName(DateTime date) {
    final short = date.timeZoneName;
    final key = '$short ${date.timeZoneOffset.inMinutes}';
    return _zoneNames[key] ??= _findZoneName(date, short);
  }

  String _findZoneName(DateTime date, String short) {
    final known = _zoneLongNames[short];
    if (known != null) return known;
    for (final name in Zones.names) {
      final zone = Zones.find(name);
      if (zone == null) continue;
      final isStandard = zone.standardShort == short;
      if (!isStandard && zone.daylightShort != short) continue;
      final longName = Zones.longName(zone, daylight: !isStandard);
      if (longName != null) return longName;
    }
    final offset = date.timeZoneOffset;
    final sign = switch (offset.isNegative) {
      true => '-',
      false => '+',
    };
    final minutes = offset.inMinutes.abs();
    return 'GMT$sign${_two(minutes ~/ 60)}:${_two(minutes % 60)}';
  }

  String _format(DateTime date) =>
      '${_days[date.weekday % 7]} ${_months[date.month - 1]} ${_two(date.day)} ${_year(date.year)} ${_two(date.hour)}:${_two(date.minute)}:${_two(date.second)} ${_zone(date)}';
}
