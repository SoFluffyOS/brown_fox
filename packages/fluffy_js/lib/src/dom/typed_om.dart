import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A `CSSUnitValue`: a number and its unit, such as the `50%` a scroll
/// timeline's `currentTime` reads.
final class JsUnitValue extends JsObject {
  JsUnitValue(super.proto, this.value, this.unit);

  double value;
  final String unit;

  @override
  String get className => 'CSSUnitValue';

  /// The value as CSS writes it.
  String get css => switch (unit) {
    'number' => _number(value),
    'percent' => '${_number(value)}%',
    _ => '${_number(value)}$unit',
  };

  static String _number(double value) {
    if (value == value.roundToDouble() && value.abs() < 1e15) {
      return '${value.round()}';
    }
    final fixed = value.toStringAsPrecision(6);
    if (!fixed.contains('.') || fixed.contains('e')) return fixed;
    return fixed.replaceFirst(RegExp(r'\.?0+$'), '');
  }
}

/// A `CSSStyleValue` of a value the typed OM has no finer type for, kept
/// as the text it is written as.
final class JsStyleText extends JsObject {
  JsStyleText(super.proto, this.css);

  final String css;

  @override
  String get className => 'CSSStyleValue';
}

/// The CSS Typed OM numbers scripts meet: `CSSStyleValue`,
/// `CSSNumericValue` and `CSSUnitValue`, which `CSS.px()`, `CSS.percent()`
/// and the like make.
final class TypedOm {
  TypedOm(this.vm);

  final Interpreter vm;

  late final JsObject styleValueProto;
  late final JsObject numericProto;
  late final JsObject unitProto;

  /// The units `CSS` has a factory for.
  static const units = [
    'number',
    'percent',
    'px',
    'em',
    'rem',
    'vw',
    'vh',
    's',
    'ms',
    'deg',
  ];

  void install() {
    styleValueProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    numericProto = JsObject(styleValueProto)..hidesFromEnumeration = true;
    unitProto = JsObject(numericProto)..hidesFromEnumeration = true;
    Never illegal(List<Object?> _, Object? _) =>
        vm.throwError('TypeError', 'Illegal constructor');
    vm.defineConstructor(
      'CSSStyleValue',
      styleValueProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      illegal,
    );
    vm.defineConstructor(
      'CSSNumericValue',
      numericProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      illegal,
    );
    vm.defineConstructor(
      'CSSUnitValue',
      unitProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'CSSUnitValue': Please use the 'new' operator.",
      ),
      (args, target) {
        final value = vm.toNumber(argAt(args, 0)).toDouble();
        final unit = vm.toStringValue(argAt(args, 1)).toLowerCase();
        final known = unit == '%' || units.contains(unit);
        if (!known) {
          vm.throwError(
            'TypeError',
            "Failed to construct 'CSSUnitValue': Invalid unit: $unit",
          );
        }
        return JsUnitValue(
          vm.prototypeFor(target, unitProto),
          value,
          switch (unit) {
            '%' => 'percent',
            _ => unit,
          },
        );
      },
      arity: 2,
    );
    vm.fillOnFirstUse([unitProto, numericProto, styleValueProto], () {
      JsUnitValue self(Object? value) {
        if (value is JsUnitValue) return value;
        vm.throwError('TypeError', 'Illegal invocation');
      }

      vm.accessor(
        unitProto,
        'value',
        (thisValue, _) => self(thisValue).value,
        (thisValue, args) {
          self(thisValue).value = vm.toNumber(argAt(args, 0)).toDouble();
          return undefined;
        },
      );
      vm.accessor(unitProto, 'unit', (thisValue, _) => self(thisValue).unit);
      vm.method(
        styleValueProto,
        'toString',
        (thisValue, _) => switch (thisValue) {
          final JsUnitValue unit => unit.css,
          final JsStyleText text => text.css,
          _ => '',
        },
      );
      vm.method(numericProto, 'to', (thisValue, args) {
        final unit = self(thisValue);
        final wanted = vm.toStringValue(argAt(args, 0));
        if (wanted == unit.unit) return make(unit.value, unit.unit);
        vm.throwError('TypeError', 'Cannot convert to $wanted');
      }, arity: 1);
      unitProto.put('@@toStringTag', 'CSSUnitValue');
      styleValueProto.put('@@toStringTag', 'CSSStyleValue');
    });
  }

  /// A `CSSUnitValue` of [value] in [unit].
  JsUnitValue make(double value, String unit) =>
      JsUnitValue(unitProto, value, unit);

  /// A `CSSStyleValue` written as [css].
  JsStyleText text(String css) => JsStyleText(styleValueProto, css);

  /// A `CSSUnitValue` of [value] percent.
  JsUnitValue percent(double value) => make(value, 'percent');
}
