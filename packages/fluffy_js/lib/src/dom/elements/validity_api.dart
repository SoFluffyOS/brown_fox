import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/elements/element_api_base.dart';
import 'package:fluffy_js/src/dom/elements/input_api.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A control's `validity`, read afresh on every access.
final class _JsValidity extends JsObject {
  _JsValidity(super.proto, this.node);

  final int node;
}

/// Constraint validation: `validity`, `validationMessage`, `willValidate`,
/// `checkValidity()`, `reportValidity()` and `setCustomValidity()` on the
/// controls, fieldsets, outputs and forms.
final class ValidityApi extends ElementApiBase {
  ValidityApi(super.ctx, super.state, this.inputs, this.targets, this.dispatch);

  final InputApi inputs;
  final EventTargets targets;

  /// Delivers a script event along its path.
  final void Function(JsEvent event, int target) dispatch;

  late final JsObject _validityProto;
  final Map<int, _JsValidity> _validities = {};

  late final int _minAtom = atom('min');
  late final int _maxAtom = atom('max');
  late final int _stepAtom = atom('step');

  late final FormValidity _validity = FormValidity(state.forms);

  void install() {
    _validityProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'ValidityState',
      _validityProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    for (final flag in const [
      'valueMissing',
      'typeMismatch',
      'patternMismatch',
      'tooLong',
      'tooShort',
      'rangeUnderflow',
      'rangeOverflow',
      'stepMismatch',
      'badInput',
      'customError',
      'valid',
    ]) {
      vm.accessor(_validityProto, flag, (thisValue, _) {
        if (thisValue is! _JsValidity) {
          vm.throwError('TypeError', 'Illegal invocation');
        }
        final failures = check(thisValue.node);
        return switch (flag) {
          'valueMissing' => failures.valueMissing,
          'typeMismatch' => failures.typeMismatch,
          'patternMismatch' => failures.patternMismatch,
          'rangeUnderflow' => failures.rangeUnderflow,
          'rangeOverflow' => failures.rangeOverflow,
          'stepMismatch' => failures.stepMismatch,
          'customError' => failures.customError,
          'tooLong' => failures.tooLong,
          'tooShort' => failures.tooShort,
          'badInput' => failures.badInput,
          'valid' => _passes(failures),
          _ => false,
        };
      });
    }
    for (final tag in const [
      'input',
      'select',
      'textarea',
      'button',
      'fieldset',
      'output',
      'object',
    ]) {
      if (protoOf(tag) case final proto?) {
        vm.fillOnFirstUse([proto], () => _members(proto));
      }
    }
    if (protoOf('form') case final form?) {
      vm.method(form, 'checkValidity', (thisValue, _) {
        return validateForm(self(thisValue));
      });
      vm.method(form, 'reportValidity', (thisValue, _) {
        return validateForm(self(thisValue));
      });
    }
  }

  /// The `ValidityState` of [node], one object for as long as it lives.
  JsObject validityOf(int node) =>
      _validities[node] ??= _JsValidity(_validityProto, node);

  bool _passes(ValidityFailures failures) => FormValidity.passes(failures);

  void _members(JsObject proto) {
    vm.accessor(proto, 'validity', (thisValue, _) {
      return validityOf(self(thisValue));
    });
    vm.accessor(proto, 'willValidate', (thisValue, _) {
      return willValidate(self(thisValue));
    });
    vm.accessor(proto, 'validationMessage', (thisValue, _) {
      final node = self(thisValue);
      if (!willValidate(node)) return '';
      return message(node);
    });
    vm.method(proto, 'checkValidity', (thisValue, _) {
      return checkValidity(self(thisValue));
    });
    vm.method(proto, 'reportValidity', (thisValue, _) {
      return checkValidity(self(thisValue));
    });
    vm.method(proto, 'setCustomValidity', (thisValue, args) {
      final node = self(thisValue);
      final text = vm.toStringValue(argAt(args, 0));
      state.controls.setCustomValidity(node, text);
      ctx.changed();
      return undefined;
    }, arity: 1);
  }

  /// Whether [node] takes part in constraint validation.
  bool willValidate(int node) => _validity.willValidate(node);

  /// `checkValidity()`: fires `invalid` at a failing control.
  bool checkValidity(int node) {
    final tag = arena.tagAtom[node];
    if (tag == Atoms.fieldset) {
      var valid = true;
      for (final inner in ctx.elementsUnder(node)) {
        // Chrome's fieldset does not ask the custom elements it holds.
        final control =
            state.isListed(inner) &&
            arena.tagAtom[inner] != Atoms.fieldset &&
            !arena.internals.isFormAssociated(inner);
        if (control && !checkValidity(inner)) valid = false;
      }
      return valid;
    }
    if (!willValidate(node) || _passes(check(node))) return true;
    final event = targets.make('invalid', cancelable: true);
    dispatch(event, node);
    return false;
  }

  /// Checks every control of [form], firing `invalid` at each failing one.
  bool validateForm(int form) {
    var valid = true;
    for (final node in state.listedElements(form)) {
      if (arena.tagAtom[node] == Atoms.fieldset) continue;
      if (!checkValidity(node)) valid = false;
    }
    return valid;
  }

  /// The constraints [node] fails right now.
  ValidityFailures check(int node) => _validity.check(node);

  /// The message Chrome shows for the first constraint [node] fails.
  String message(int node) {
    if (arena.internals.isFormAssociated(node)) {
      return arena.internals.validityMessage(node);
    }
    if (state.controls.customValidity(node) case final custom?) return custom;
    final failures = check(node);
    final tag = arena.tagAtom[node];
    final type = switch (tag) {
      Atoms.input => state.inputType(node),
      _ => '',
    };
    if (failures.valueMissing) {
      if (tag == Atoms.select) return 'Please select an item in the list.';
      return switch (type) {
        'checkbox' => 'Please check this box if you want to proceed.',
        'radio' => 'Please select one of these options.',
        'file' => 'Please select a file.',
        _ => 'Please fill out this field.',
      };
    }
    if (failures.typeMismatch) {
      final value = inputs.inputValue(node);
      if (type == 'url') return 'Please enter a URL.';
      final at = value.indexOf('@');
      if (at < 0) {
        return "Please include an '@' in the email address. '$value' is "
            "missing an '@'.";
      }
      if (at == value.length - 1) {
        return "Please enter a part following '@'. '$value' is incomplete.";
      }
      if (at == 0) {
        return "Please enter a part followed by '@'. '$value' is incomplete.";
      }
      return 'Please enter an email address.';
    }
    if (failures.patternMismatch) return 'Please match the requested format.';
    if (failures.rangeOverflow) {
      return 'Value must be less than or equal to '
          '${arena.attribute(node, _maxAtom)}.';
    }
    if (failures.rangeUnderflow) {
      return 'Value must be greater than or equal to '
          '${arena.attribute(node, _minAtom)}.';
    }
    if (failures.stepMismatch) return _stepMessage(node, type);
    return '';
  }

  String _stepMessage(int node, String type) {
    final number = InputValues.toNumber(type, inputs.inputValue(node));
    final raw = (arena.attribute(node, _stepAtom) ?? '').toLowerCase();
    final step = switch (InputValues.toNumber('number', raw)) {
      final double value when value > 0 => value,
      _ => InputValues.defaultStep(type),
    };
    final min = InputValues.toNumber(
      'number',
      arena.attribute(node, _minAtom) ?? '',
    );
    final base = switch (min.isNaN) {
      true => 0.0,
      false => min,
    };
    final below = base + ((number - base) / step).floorToDouble() * step;
    final above = below + step;
    return 'Please enter a valid value. The two nearest valid values are '
        '${InputValues.format(below)} and ${InputValues.format(above)}.';
  }
}
