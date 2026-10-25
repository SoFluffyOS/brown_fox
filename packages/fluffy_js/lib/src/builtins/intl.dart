import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/intl_date.dart';
import 'package:fluffy_js/src/builtins/intl_misc.dart';
import 'package:fluffy_js/src/builtins/intl_number.dart';
import 'package:fluffy_js/src/builtins/intl_support.dart';
import 'package:fluffy_js/src/intl/date_format.dart';
import 'package:fluffy_js/src/intl/number_format.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The `Intl` namespace: locale-aware numbers, dates, plurals, lists,
/// relative times, collation and segmentation.
///
/// Formatting follows ICU's English output exactly and covers the common
/// conventions of other major languages. Time zones are UTC, a table of
/// common named zones, or the device's own.
extension IntlBuiltins on Interpreter {
  void installIntl() {
    final intl = JsObject(objectProto)
      ..put('@@toStringTag', 'Intl')
      ..nonEnumerable = {'@@toStringTag'};
    globalObject.put('Intl', intl);
    globalObject.nonEnumerable = {...?globalObject.nonEnumerable, 'Intl'};
    final support = IntlSupport(this, intl);
    // `localeCompare` makes collators from the start; the other services
    // wait until a script looks at `Intl`.
    final collatorProto = installCollatorService(support);
    fillOnFirstUse([intl], () {
      installNumberFormat(support);
      installDateTimeFormat(support);
      installPluralRules(support);
      installRelativeTimeFormat(support);
      installListFormat(support);
      installSegmenter(support);
      installDisplayNames(support);
      installLocale(support);
      installIntlFunctions(support);
    });
    _installLocaleMethods(support, collatorProto);
  }

  JsObject _prototypeOf(String constructor) {
    final function = globalObject.lookup(constructor);
    if (function is JsObject) {
      final proto = function.lookup('prototype');
      if (proto is JsObject) return proto;
    }
    return objectProto;
  }

  /// `toLocaleString`, `toLocaleDateString`, `toLocaleTimeString` and
  /// `localeCompare` on the built-in types, backed by the `Intl` services.
  void _installLocaleMethods(IntlSupport support, JsObject collatorProto) {
    final numberSpecs = <String, NumberFormatSpec>{};
    final dateSpecs = <String, (DateFormatSpec, String)>{};
    final collators = <String, JsCollator>{};

    String formatNumber(Object? primitive, List<Object?> args) {
      final locales = argAt(args, 0);
      final options = argAt(args, 1);
      final key = switch (locales) {
        final String tag when identical(options, undefined) => tag,
        final Object? none
            when identical(none, undefined) && identical(options, undefined) =>
          '',
        _ => null,
      };
      final spec = switch (key) {
        final String cached => numberSpecs[cached] ??= numberSpec(
          support,
          locales,
          options,
        ),
        _ => numberSpec(support, locales, options),
      };
      return partsToString(formatNumberParts(this, spec, primitive));
    }

    Object? numberValue(Object? thisValue) => switch (thisValue) {
      final JsObject object => toPrimitive(object, 'number'),
      _ => thisValue,
    };

    method(_prototypeOf('Number'), 'toLocaleString', (thisValue, args) {
      final value = numberValue(thisValue);
      if (value is! num) {
        throwError(
          'TypeError',
          'Number.prototype.toLocaleString requires that this be a Number',
        );
      }
      return formatNumber(value, args);
    });
    method(_prototypeOf('BigInt'), 'toLocaleString', (thisValue, args) {
      final value = numberValue(thisValue);
      if (value is! BigInt) {
        throwError(
          'TypeError',
          'BigInt.prototype.toLocaleString requires that this be a BigInt',
        );
      }
      return formatNumber(value, args);
    });

    void dateMethod(
      String name,
      DateRequired required,
      DateDefaults defaults,
    ) {
      method(_prototypeOf('Date'), name, (thisValue, args) {
        if (thisValue is! JsDate) {
          throwError('TypeError', 'this is not a Date object.');
        }
        final millis = thisValue.millis;
        if (millis.isNaN) return 'Invalid Date';
        final locales = argAt(args, 0);
        final options = argAt(args, 1);
        final simple =
            identical(options, undefined) &&
            (identical(locales, undefined) || locales is String);
        final key = switch (simple) {
          true =>
            '$name:${switch (locales) {
              final String tag => tag,
              _ => '',
            }}',
          false => null,
        };
        final entry = switch (key) {
          final String cached => dateSpecs[cached] ??= dateSpec(
            support,
            locales,
            options,
            required,
            defaults,
          ),
          _ => dateSpec(support, locales, options, required, defaults),
        };
        return partsToString(entry.$1.format(dateArgument(this, thisValue)));
      });
    }

    dateMethod('toLocaleString', DateRequired.any, DateDefaults.all);
    dateMethod('toLocaleDateString', DateRequired.date, DateDefaults.date);
    dateMethod('toLocaleTimeString', DateRequired.time, DateDefaults.time);

    method(_prototypeOf('String'), 'localeCompare', (thisValue, args) {
      final that = toStringValue(argAt(args, 0));
      final locales = argAt(args, 1);
      final options = argAt(args, 2);
      final simple =
          identical(options, undefined) &&
          (identical(locales, undefined) || locales is String);
      final JsCollator collator;
      if (simple) {
        final key = switch (locales) {
          final String tag => tag,
          _ => '',
        };
        collator = collators[key] ??= makeCollator(
          support,
          locales,
          options,
          collatorProto,
        );
      } else {
        collator = makeCollator(support, locales, options, collatorProto);
      }
      return collator.collation.compare(toStringValue(thisValue), that);
    }, arity: 1);
  }
}
