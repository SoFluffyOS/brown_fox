import 'package:fluffy_js/src/dom/elements/element_api_base.dart';
import 'package:fluffy_js/src/dom/elements/input_values.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The `value` of the elements that are not form controls: `<li>`,
/// `<data>`, `<param>`, `<meter>` and `<progress>`.
final class ValueElementsApi extends ElementApiBase {
  ValueElementsApi(super.ctx, super.state);

  void install() {
    if (protoOf('li') case final li?) {
      reflectInteger(li, 'value', 'value', fallback: 0);
    }
    for (final tag in const ['data', 'param']) {
      if (protoOf(tag) case final proto?) {
        reflectString(proto, 'value', 'value');
      }
    }
    if (protoOf('meter') case final meter?) {
      _number(meter, 'min', 0);
      _number(meter, 'max', 1);
      _number(meter, 'value', 0);
      _number(meter, 'low', 0);
      _number(meter, 'high', 1);
      _number(meter, 'optimum', 0.5);
    }
    if (protoOf('progress') case final progress?) {
      _number(progress, 'max', 1);
      _number(progress, 'value', 0);
      vm.accessor(progress, 'position', (thisValue, _) {
        final node = self(thisValue);
        if (arena.attribute(node, atom('value')) == null) return -1;
        final max = _read(node, 'max', 1);
        final value = _read(node, 'value', 0);
        return value.clamp(0, max) / max;
      });
    }
  }

  double _read(int node, String name, double fallback) {
    final number = InputValues.toNumber(
      'number',
      arena.attribute(node, atom(name)) ?? '',
    );
    return switch (number.isNaN) {
      true => fallback,
      false => number,
    };
  }

  void _number(JsObject proto, String name, double fallback) {
    vm.accessor(
      proto,
      name,
      (thisValue, _) => _read(self(thisValue), name, fallback),
      (thisValue, args) {
        final value = vm.toNumber(arg(args, 0)).toDouble();
        arena.setAttribute(
          self(thisValue),
          atom(name),
          InputValues.format(value),
        );
        ctx.changed();
        return undefined;
      },
    );
  }
}
