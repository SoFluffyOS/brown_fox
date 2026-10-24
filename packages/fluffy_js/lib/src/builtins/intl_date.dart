import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/intl_support.dart';
import 'package:fluffy_js/src/intl/date_format.dart';
import 'package:fluffy_js/src/intl/number_format.dart';
import 'package:fluffy_js/src/intl/zones.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// An `Intl.DateTimeFormat` instance.
final class JsDateTimeFormat extends JsObject {
  JsDateTimeFormat(super.proto, this.spec, this.zoneName);

  final DateFormatSpec spec;

  /// The zone id `resolvedOptions` reports.
  final String zoneName;

  @override
  String get className => 'Intl.DateTimeFormat';
}

/// Name of the device's time zone, for `resolvedOptions().timeZone`.
String localZoneName() {
  final offset = DateTime.now().timeZoneOffset.inMinutes;
  if (offset == 0) return 'UTC';
  if (offset % 60 != 0) return 'UTC';
  final hours = -offset ~/ 60;
  return switch (hours < 0) {
    true => 'Etc/GMT$hours',
    false => 'Etc/GMT+$hours',
  };
}

enum DateRequired { date, time, any }

enum DateDefaults { date, time, all }

/// Settles the options for `DateTimeFormat`, `toLocaleDateString` and
/// friends, applying defaults the way the specification's
/// `ToDateTimeOptions` does.
(DateFormatSpec, String) dateSpec(
  IntlSupport support,
  Object? locales,
  Object? raw,
  DateRequired required,
  DateDefaults defaults,
) {
  final vm = support.vm;
  final options = support.options(raw);
  final locale = support.locale(locales);
  const service = 'DateTimeFormat';
  final hour12 = support.boolean(options, 'hour12');
  final hourCycleOption = support.string(options, 'hourCycle', const [
    'h11',
    'h12',
    'h23',
    'h24',
  ], service);
  final zoneText = switch (support.raw(options, 'timeZone')) {
    final value when identical(value, undefined) => null,
    final value => vm.toStringValue(value),
  };
  Zone? zone;
  var zoneName = localZoneName();
  if (zoneText != null) {
    zone = Zones.find(zoneText);
    if (zone == null) {
      vm.throwError('RangeError', 'Invalid time zone specified: $zoneText');
    }
    zoneName = zone.id;
  }
  var weekday = support.string(options, 'weekday', const [
    'narrow',
    'short',
    'long',
  ], service);
  final era = support.string(options, 'era', const [
    'narrow',
    'short',
    'long',
  ], service);
  var year = support.string(options, 'year', const [
    '2-digit',
    'numeric',
  ], service);
  var month = support.string(options, 'month', const [
    '2-digit',
    'numeric',
    'narrow',
    'short',
    'long',
  ], service);
  var day = support.string(options, 'day', const [
    '2-digit',
    'numeric',
  ], service);
  final dayPeriod = support.string(options, 'dayPeriod', const [
    'narrow',
    'short',
    'long',
  ], service);
  var hour = support.string(options, 'hour', const [
    '2-digit',
    'numeric',
  ], service);
  var minute = support.string(options, 'minute', const [
    '2-digit',
    'numeric',
  ], service);
  var second = support.string(options, 'second', const [
    '2-digit',
    'numeric',
  ], service);
  var fractional = support.number(options, 'fractionalSecondDigits', 1, 3);
  final zoneName2 = support.string(options, 'timeZoneName', const [
    'short',
    'long',
    'shortOffset',
    'longOffset',
    'shortGeneric',
    'longGeneric',
  ], service);
  final dateStyle = support.string(options, 'dateStyle', const [
    'full',
    'long',
    'medium',
    'short',
  ], service);
  final timeStyle = support.string(options, 'timeStyle', const [
    'full',
    'long',
    'medium',
    'short',
  ], service);

  if (dateStyle != null || timeStyle != null) {
    final clash = <String, Object?>{
      'weekday': weekday,
      'era': era,
      'year': year,
      'month': month,
      'day': day,
      'dayPeriod': dayPeriod,
      'hour': hour,
      'minute': minute,
      'second': second,
      'fractionalSecondDigits': fractional,
      'timeZoneName': zoneName2,
    };
    for (final entry in clash.entries) {
      if (entry.value != null) {
        vm.throwError(
          'TypeError',
          "Can't set option ${entry.key} when ${switch (dateStyle) {
            null => 'timeStyle',
            _ => 'dateStyle',
          }} is used",
        );
      }
    }
    if (required == DateRequired.date && timeStyle != null) {
      vm.throwError('TypeError', 'Invalid option : timeStyle');
    }
    if (required == DateRequired.time && dateStyle != null) {
      vm.throwError('TypeError', 'Invalid option : dateStyle');
    }
  } else {
    var need = true;
    if (required != DateRequired.time) {
      if (weekday != null || year != null || month != null || day != null) {
        need = false;
      }
    }
    if (required != DateRequired.date) {
      if (dayPeriod != null ||
          hour != null ||
          minute != null ||
          second != null ||
          fractional != null) {
        need = false;
      }
    }
    if (need && defaults != DateDefaults.time) {
      year = month = day = 'numeric';
    }
    if (need && defaults != DateDefaults.date) {
      hour = minute = second = 'numeric';
    }
  }
  final hasHour = hour != null || timeStyle != null;
  String? cycle;
  if (hasHour) {
    if (hour12 != null) {
      cycle = switch (hour12) {
        true => 'h12',
        false => 'h23',
      };
    } else {
      cycle = hourCycleOption;
    }
  }
  final spec = DateFormatSpec(
    locale: locale,
    zone: zone,
    weekday: weekday,
    era: era,
    year: year,
    month: month,
    day: day,
    hour: hour,
    minute: minute,
    second: second,
    fractionalDigits: fractional,
    zoneName: zoneName2,
    hourCycle: cycle,
    dayPeriod: dayPeriod,
    dateStyle: dateStyle,
    timeStyle: timeStyle,
  );
  return (spec, zoneName);
}

/// Milliseconds since the epoch for the `date` argument.
int dateArgument(Interpreter vm, Object? value) {
  final millis = switch (value) {
    final JsDate date => date.millis,
    final v when identical(v, undefined) =>
      DateTime.now().millisecondsSinceEpoch.toDouble(),
    final v => vm.toNumber(vm.toPrimitive(v, 'number')).toDouble(),
  };
  if (millis.isNaN || millis.isInfinite || millis.abs() > 8.64e15) {
    vm.throwError('RangeError', 'Invalid time value');
  }
  return millis.truncate();
}

void installDateTimeFormat(IntlSupport support) {
  final vm = support.vm;
  final proto = support.newProto();
  final bound = Expando<JsFunction>();
  support.constructor('DateTimeFormat', proto, (args, target) {
    final (spec, zone) = dateSpec(
      support,
      argAt(args, 0),
      argAt(args, 1),
      DateRequired.any,
      DateDefaults.date,
    );
    return JsDateTimeFormat(vm.prototypeFor(target, proto), spec, zone);
  });
  JsDateTimeFormat self(Object? value) {
    if (value is JsDateTimeFormat) return value;
    vm.throwError('TypeError', 'Method called on incompatible receiver');
  }

  support.boundGetter(
    proto,
    'format',
    bound,
    (object, args) => partsToString(
      self(object).spec.format(dateArgument(vm, argAt(args, 0))),
    ),
  );
  vm.method(proto, 'formatToParts', (thisValue, args) {
    final parts = self(thisValue).spec.format(dateArgument(vm, argAt(args, 0)));
    return vm.newArray([
      for (final part in parts) support.partObject(part.type, part.value),
    ]);
  }, arity: 1);
  vm.method(proto, 'formatRange', (thisValue, args) {
    final spec = self(thisValue).spec;
    final start = partsToString(spec.format(dateArgument(vm, argAt(args, 0))));
    final end = partsToString(spec.format(dateArgument(vm, argAt(args, 1))));
    if (start == end) return start;
    return '$start – $end';
  }, arity: 2);
  vm.method(proto, 'resolvedOptions', (thisValue, _) {
    final object = self(thisValue);
    final spec = object.spec;
    final result = vm.newObject()
      ..put('locale', spec.locale)
      ..put('calendar', 'gregory')
      ..put('numberingSystem', 'latn')
      ..put('timeZone', object.zoneName);
    final showsHour = spec.hour != null || spec.timeStyle != null;
    if (showsHour) {
      final cycle = spec.cycle;
      result
        ..put('hourCycle', cycle)
        ..put('hour12', cycle == 'h11' || cycle == 'h12');
    }
    if (spec.dateStyle == null && spec.timeStyle == null) {
      void put(String name, Object? value) {
        if (value != null) result.put(name, value);
      }

      put('weekday', spec.weekday);
      put('era', spec.era);
      put('year', spec.year);
      put('month', spec.month);
      put('day', spec.day);
      put('hour', spec.hour);
      put(
        'minute',
        switch (spec.minute != null && spec.hour != null) {
          true => '2-digit',
          false => spec.minute,
        },
      );
      put(
        'second',
        switch (spec.second != null && spec.minute != null) {
          true => '2-digit',
          false => spec.second,
        },
      );
      put('fractionalSecondDigits', spec.fractionalDigits);
      put('timeZoneName', spec.zoneName);
    }
    if (spec.dateStyle != null) result.put('dateStyle', spec.dateStyle);
    if (spec.timeStyle != null) result.put('timeStyle', spec.timeStyle);
    return result;
  });
}
