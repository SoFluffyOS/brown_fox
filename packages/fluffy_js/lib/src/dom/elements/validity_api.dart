import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/elements/element_api_base.dart';
import 'package:fluffy_js/src/dom/elements/input_api.dart';
import 'package:fluffy_js/src/dom/elements/input_values.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Which constraints a control fails, as `ValidityState` reports them.
typedef _Failures = ({
  bool valueMissing,
  bool typeMismatch,
  bool patternMismatch,
  bool rangeUnderflow,
  bool rangeOverflow,
  bool stepMismatch,
  bool customError,
});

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

  late final int _patternAtom = atom('pattern');
  late final int _minAtom = atom('min');
  late final int _maxAtom = atom('max');
  late final int _stepAtom = atom('step');

  static final _email = RegExp(
    r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}"
    r'[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$',
  );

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
      if (protoOf(tag) case final proto?) _members(proto);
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

  bool _passes(_Failures failures) =>
      !failures.valueMissing &&
      !failures.typeMismatch &&
      !failures.patternMismatch &&
      !failures.rangeUnderflow &&
      !failures.rangeOverflow &&
      !failures.stepMismatch &&
      !failures.customError;

  void _members(JsObject proto) {
    vm.accessor(proto, 'validity', (thisValue, _) {
      final node = self(thisValue);
      return _validities[node] ??= _JsValidity(_validityProto, node);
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
      switch (text.isEmpty) {
        case true:
          state.customValidity.remove(node);
        case false:
          state.customValidity[node] = text;
      }
      ctx.changed();
      return undefined;
    }, arity: 1);
  }

  /// Whether [node] takes part in constraint validation.
  bool willValidate(int node) {
    final tag = arena.tagAtom[node];
    final candidate = switch (tag) {
      Atoms.input => switch (state.inputType(node)) {
        'hidden' || 'reset' || 'button' => false,
        _ => true,
      },
      Atoms.button => state.buttonType(node) == 'submit',
      Atoms.select || Atoms.textarea => true,
      _ => false,
    };
    if (!candidate || state.isDisabled(node)) return false;
    final readOnly =
        (tag == Atoms.input || tag == Atoms.textarea) &&
        arena.hasAttribute(node, state.readonlyAtom);
    if (readOnly) return false;
    var cursor = arena.parentIdx[node];
    while (cursor != DocumentArena.noNode) {
      if (arena.tagAtom[cursor] == state.datalistAtom) return false;
      cursor = arena.parentIdx[cursor];
    }
    return true;
  }

  /// `checkValidity()`: fires `invalid` at a failing control.
  bool checkValidity(int node) {
    final tag = arena.tagAtom[node];
    if (tag == Atoms.fieldset) {
      var valid = true;
      for (final inner in ctx.elementsUnder(node)) {
        final control =
            state.isListed(inner) && arena.tagAtom[inner] != Atoms.fieldset;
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

  bool _isEmptyValue(int node) => switch (arena.tagAtom[node]) {
    Atoms.textarea => state.rawValue(node).isEmpty,
    Atoms.select =>
      state
          .selectedOptions(node)
          .every(
            (option) => state.optionValue(option).isEmpty,
          ),
    _ => inputs.inputValue(node).isEmpty,
  };

  /// The constraints [node] fails right now.
  _Failures check(int node) {
    final custom = state.customValidity.containsKey(node);
    final tag = arena.tagAtom[node];
    final required = arena.hasAttribute(node, state.requiredAtom);
    if (tag == Atoms.select || tag == Atoms.textarea) {
      return _failures(
        valueMissing: required && _isEmptyValue(node),
        customError: custom,
      );
    }
    if (tag != Atoms.input) return _failures(customError: custom);
    final type = state.inputType(node);
    final value = inputs.inputValue(node);
    final missing = switch (type) {
      'checkbox' => required && !arena.hasAttribute(node, Atoms.checked),
      'radio' => _radioMissing(node),
      'file' => required,
      'hidden' ||
      'submit' ||
      'image' ||
      'reset' ||
      'button' ||
      'range' ||
      'color' => false,
      _ => required && value.isEmpty,
    };
    if (value.isEmpty) {
      return _failures(valueMissing: missing, customError: custom);
    }
    final typeMismatch = switch (type) {
      'email' => !_emailsValid(node, value),
      'url' => !_urlValid(value),
      _ => false,
    };
    final pattern = arena.attribute(node, _patternAtom);
    final patternApplies =
        pattern != null &&
        switch (type) {
          'text' || 'search' || 'url' || 'tel' || 'email' || 'password' => true,
          _ => false,
        };
    final patternMismatch = patternApplies && !_matchesPattern(pattern, node);
    var underflow = false;
    var overflow = false;
    var stepMismatch = false;
    if (InputValues.numeric.contains(type)) {
      final number = InputValues.toNumber(type, value);
      final min = InputValues.toNumber(
        type,
        arena.attribute(node, _minAtom) ?? '',
      );
      final max = InputValues.toNumber(
        type,
        arena.attribute(node, _maxAtom) ?? '',
      );
      underflow = !number.isNaN && !min.isNaN && number < min;
      overflow = !number.isNaN && !max.isNaN && number > max;
      stepMismatch = _stepMismatch(node, type, number, min);
    }
    return _failures(
      valueMissing: missing,
      typeMismatch: typeMismatch,
      patternMismatch: patternMismatch,
      rangeUnderflow: underflow,
      rangeOverflow: overflow,
      stepMismatch: stepMismatch,
      customError: custom,
    );
  }

  _Failures _failures({
    bool valueMissing = false,
    bool typeMismatch = false,
    bool patternMismatch = false,
    bool rangeUnderflow = false,
    bool rangeOverflow = false,
    bool stepMismatch = false,
    bool customError = false,
  }) => (
    valueMissing: valueMissing,
    typeMismatch: typeMismatch,
    patternMismatch: patternMismatch,
    rangeUnderflow: rangeUnderflow,
    rangeOverflow: rangeOverflow,
    stepMismatch: stepMismatch,
    customError: customError,
  );

  bool _radioMissing(int radio) {
    final group = state.radioGroup(radio);
    final anyRequired = group.any(
      (node) => arena.hasAttribute(node, state.requiredAtom),
    );
    if (!anyRequired) return false;
    return !group.any((node) => arena.hasAttribute(node, Atoms.checked));
  }

  bool _emailsValid(int node, String value) {
    if (!arena.hasAttribute(node, state.multipleAtom)) {
      return _email.hasMatch(value);
    }
    return value.split(',').every((part) => _email.hasMatch(part.trim()));
  }

  bool _urlValid(String value) {
    final parsed = Uri.tryParse(value);
    return parsed != null && parsed.hasScheme && parsed.scheme.isNotEmpty;
  }

  bool _matchesPattern(String pattern, int node) {
    try {
      final expression = RegExp('^(?:$pattern)\$', unicode: true);
      final value = inputs.inputValue(node);
      if (state.inputType(node) == 'email' &&
          arena.hasAttribute(node, state.multipleAtom)) {
        return value
            .split(',')
            .every((part) => expression.hasMatch(part.trim()));
      }
      return expression.hasMatch(value);
    } on FormatException {
      return true;
    }
  }

  bool _stepMismatch(int node, String type, double number, double min) {
    if (number.isNaN) return false;
    final raw = (arena.attribute(node, _stepAtom) ?? '').toLowerCase();
    if (raw == 'any') return false;
    final step =
        switch (InputValues.toNumber('number', raw)) {
          final double value when value > 0 => value,
          _ => InputValues.defaultStep(type),
        } *
        InputValues.stepScale(type);
    final base = switch (min.isNaN) {
      true => 0.0,
      false => min,
    };
    final offset = (number - base) / step;
    return (offset - offset.roundToDouble()).abs() > 1e-9;
  }

  /// The message Chrome shows for the first constraint [node] fails.
  String message(int node) {
    if (state.customValidity[node] case final custom?) return custom;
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
