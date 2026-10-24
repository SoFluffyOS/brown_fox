import 'dart:math' as math;

import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/intl_support.dart';
import 'package:fluffy_js/src/intl/decimal.dart';
import 'package:fluffy_js/src/intl/number_format.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// An `Intl.NumberFormat` instance.
final class JsNumberFormat extends JsObject {
  JsNumberFormat(super.proto, this.spec, this.requestedLocale);

  final NumberFormatSpec spec;
  final String requestedLocale;

  @override
  String get className => 'Intl.NumberFormat';
}

/// Builds the spec for the `locales` and `options` arguments, as the
/// constructor and `Number.prototype.toLocaleString` both need.
NumberFormatSpec numberSpec(IntlSupport support, Object? locales, Object? raw) {
  final vm = support.vm;
  final options = support.options(raw);
  final locale = support.locale(locales);
  const service = 'NumberFormat';
  final style =
      support.string(options, 'style', const [
        'decimal',
        'percent',
        'currency',
        'unit',
      ], service) ??
      'decimal';
  var currency = support.string(options, 'currency', const [], service);
  if (currency != null && !RegExp(r'^[A-Za-z]{3}$').hasMatch(currency)) {
    vm.throwError('RangeError', 'Invalid currency code : $currency');
  }
  currency = currency?.toUpperCase();
  final currencyDisplay =
      support.string(options, 'currencyDisplay', const [
        'code',
        'symbol',
        'narrowSymbol',
        'name',
      ], service) ??
      'symbol';
  final currencySign =
      support.string(options, 'currencySign', const [
        'standard',
        'accounting',
      ], service) ??
      'standard';
  final unit = support.string(options, 'unit', const [], service);
  final unitDisplay =
      support.string(options, 'unitDisplay', const [
        'short',
        'narrow',
        'long',
      ], service) ??
      'short';
  if (style == 'currency' && currency == null) {
    vm.throwError(
      'TypeError',
      'Currency code is required with currency style.',
    );
  }
  if (style == 'unit' && unit == null) {
    vm.throwError('TypeError', 'Unit is required with unit style.');
  }
  final notation =
      support.string(options, 'notation', const [
        'standard',
        'scientific',
        'engineering',
        'compact',
      ], service) ??
      'standard';
  final (defaultMin, defaultMax) = NumberFormatSpec.defaultFraction(
    style: style,
    currency: currency ?? '',
    notation: notation,
  );
  final minInteger =
      support.number(options, 'minimumIntegerDigits', 1, 21) ?? 1;
  final minFractionOption = support.number(
    options,
    'minimumFractionDigits',
    0,
    100,
  );
  final maxFractionOption = support.number(
    options,
    'maximumFractionDigits',
    0,
    100,
  );
  final minSignificant = support.number(
    options,
    'minimumSignificantDigits',
    1,
    21,
  );
  final maxSignificant = support.number(
    options,
    'maximumSignificantDigits',
    1,
    21,
  );
  var minFraction = defaultMin;
  var maxFraction = defaultMax;
  if (minFractionOption != null || maxFractionOption != null) {
    minFraction =
        minFractionOption ??
        math.min(defaultMin, maxFractionOption ?? defaultMin);
    maxFraction = maxFractionOption ?? math.max(defaultMax, minFraction);
    if (minFraction > maxFraction) {
      vm.throwError(
        'RangeError',
        'maximumFractionDigits value is out of range.',
      );
    }
  }
  int? minSig;
  int? maxSig;
  if (minSignificant != null || maxSignificant != null) {
    minSig = minSignificant ?? 1;
    maxSig = maxSignificant ?? 21;
    if (minSig > maxSig) {
      vm.throwError(
        'RangeError',
        'maximumSignificantDigits value is out of range.',
      );
    }
  }
  final compactDisplay =
      support.string(options, 'compactDisplay', const [
        'short',
        'long',
      ], service) ??
      'short';
  final groupingRaw = support.raw(options, 'useGrouping');
  final grouping = switch (groupingRaw) {
    final bool value => switch (value) {
      true => 'always',
      false => 'false',
    },
    final String text
        when text == 'always' || text == 'auto' || text == 'min2' =>
      text,
    final String text when text == 'true' || text == 'false' => switch (text) {
      'true' => 'auto',
      _ => 'false',
    },
    _ when identical(groupingRaw, undefined) => switch (notation) {
      'compact' => 'min2',
      _ => 'auto',
    },
    null => 'false',
    _ => 'auto',
  };
  final signDisplay =
      support.string(options, 'signDisplay', const [
        'auto',
        'never',
        'always',
        'exceptZero',
        'negative',
      ], service) ??
      'auto';
  return NumberFormatSpec(
    locale: locale,
    style: style,
    currency: currency ?? '',
    currencyDisplay: currencyDisplay,
    currencySign: currencySign,
    unit: unit ?? '',
    unitDisplay: unitDisplay,
    notation: notation,
    compactDisplay: compactDisplay,
    signDisplay: signDisplay,
    grouping: grouping,
    minInteger: minInteger,
    minFraction: minFraction,
    maxFraction: maxFraction,
    minSignificant: minSig,
    maxSignificant: maxSig,
    explicitDigits: minFractionOption != null || maxFractionOption != null,
  );
}

/// The parts of [value] written by [spec].
List<Part> formatNumberParts(
  Interpreter vm,
  NumberFormatSpec spec,
  Object? value,
) {
  final primitive = switch (value) {
    final JsObject object => vm.toPrimitive(object, 'number'),
    _ => value,
  };
  if (primitive is BigInt) {
    return spec.format(
      Decimal.fromBigInt(primitive),
      negative: primitive.isNegative,
    );
  }
  final number = vm.toNumber(primitive).toDouble();
  if (number.isNaN || number.isInfinite) return spec.special(number);
  return spec.format(Decimal.fromDouble(number), negative: number.isNegative);
}

void installNumberFormat(IntlSupport support) {
  final vm = support.vm;
  final proto = support.newProto();
  final bound = Expando<JsFunction>();
  support.constructor('NumberFormat', proto, (args, target) {
    final spec = numberSpec(support, argAt(args, 0), argAt(args, 1));
    return JsNumberFormat(
      vm.prototypeFor(target, proto),
      spec,
      spec.locale,
    );
  });
  JsNumberFormat self(Object? value) {
    if (value is JsNumberFormat) return value;
    vm.throwError('TypeError', 'Method called on incompatible receiver');
  }

  support.boundGetter(
    proto,
    'format',
    bound,
    (object, args) => partsToString(
      formatNumberParts(vm, self(object).spec, argAt(args, 0)),
    ),
  );
  vm.method(proto, 'formatToParts', (thisValue, args) {
    final parts = formatNumberParts(vm, self(thisValue).spec, argAt(args, 0));
    return vm.newArray([
      for (final part in parts) support.partObject(part.type, part.value),
    ]);
  }, arity: 1);
  vm.method(proto, 'formatRange', (thisValue, args) {
    final spec = self(thisValue).spec;
    final start = partsToString(formatNumberParts(vm, spec, argAt(args, 0)));
    final end = partsToString(formatNumberParts(vm, spec, argAt(args, 1)));
    if (start == end) return '~$start';
    return '$start–$end';
  }, arity: 2);
  vm.method(proto, 'resolvedOptions', (thisValue, _) {
    final spec = self(thisValue).spec;
    final result = vm.newObject()
      ..put('locale', spec.locale)
      ..put('numberingSystem', 'latn')
      ..put('style', spec.style);
    if (spec.style == 'currency') {
      result
        ..put('currency', spec.currency)
        ..put('currencyDisplay', spec.currencyDisplay)
        ..put('currencySign', spec.currencySign);
    }
    if (spec.style == 'unit') {
      result
        ..put('unit', spec.unit)
        ..put('unitDisplay', spec.unitDisplay);
    }
    result.put('minimumIntegerDigits', spec.minInteger);
    if (spec.maxSignificant == null || spec.explicitDigits) {
      result
        ..put('minimumFractionDigits', spec.minFraction)
        ..put('maximumFractionDigits', spec.maxFraction);
    }
    if (spec.maxSignificant != null) {
      result
        ..put('minimumSignificantDigits', spec.minSignificant ?? 1)
        ..put('maximumSignificantDigits', spec.maxSignificant);
    }
    result
      ..put('useGrouping', switch (spec.grouping) {
        'false' => false,
        final String other => other,
      })
      ..put('notation', spec.notation);
    if (spec.notation == 'compact') {
      result.put('compactDisplay', spec.compactDisplay);
    }
    result
      ..put('signDisplay', spec.signDisplay)
      ..put('roundingIncrement', 1)
      ..put('roundingMode', 'halfExpand')
      ..put('roundingPriority', 'auto')
      ..put('trailingZeroDisplay', 'auto');
    return result;
  });
}
