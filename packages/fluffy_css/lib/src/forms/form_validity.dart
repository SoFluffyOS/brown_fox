import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/forms/form_controls.dart';
import 'package:fluffy_css/src/forms/input_values.dart';

/// Which constraints a control fails, as `ValidityState` reports them.
typedef ValidityFailures = ({
  bool valueMissing,
  bool typeMismatch,
  bool patternMismatch,
  bool rangeUnderflow,
  bool rangeOverflow,
  bool stepMismatch,
  bool customError,
  bool tooLong,
  bool tooShort,
  bool badInput,
});

/// Constraint validation of form controls, for `:valid`, `:invalid`,
/// `:in-range` and `:out-of-range` and for script's `validity`.
final class FormValidity {
  FormValidity(this.controls);

  final FormControls controls;

  DocumentArena get arena => controls.arena;

  late final int _patternAtom = arena.atoms.intern('pattern');

  static final _email = RegExp(
    r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}"
    r'[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$',
  );

  /// Compiled `pattern` attributes, `null` for one that does not compile.
  final Map<String, RegExp?> _patterns = {};

  static const ValidityFailures _none = (
    valueMissing: false,
    typeMismatch: false,
    patternMismatch: false,
    rangeUnderflow: false,
    rangeOverflow: false,
    stepMismatch: false,
    customError: false,
    tooLong: false,
    tooShort: false,
    badInput: false,
  );

  /// Whether [node] takes part in constraint validation.
  bool willValidate(int node) {
    final tag = arena.tagAtom[node];
    final custom = arena.internals.isFormAssociated(node);
    final candidate =
        custom ||
        switch (tag) {
          Atoms.input => switch (controls.inputType(node)) {
            'hidden' || 'reset' || 'button' => false,
            _ => true,
          },
          Atoms.button => controls.buttonType(node) == 'submit',
          Atoms.select || Atoms.textarea => true,
          _ => false,
        };
    if (!candidate || controls.isDisabled(node)) return false;
    final readOnly =
        (custom || tag == Atoms.input || tag == Atoms.textarea) &&
        arena.hasAttribute(node, controls.readonlyAtom);
    if (readOnly) return false;
    var cursor = arena.parentIdx[node];
    while (cursor != DocumentArena.noNode) {
      if (arena.tagAtom[cursor] == controls.datalistAtom) return false;
      cursor = arena.parentIdx[cursor];
    }
    return true;
  }

  /// Whether [failures] holds no failure.
  static bool passes(ValidityFailures failures) =>
      !failures.valueMissing &&
      !failures.typeMismatch &&
      !failures.patternMismatch &&
      !failures.rangeUnderflow &&
      !failures.rangeOverflow &&
      !failures.stepMismatch &&
      !failures.customError &&
      !failures.tooLong &&
      !failures.tooShort &&
      !failures.badInput;

  /// Whether [node] takes part in validation and satisfies it.
  bool isValid(int node) => willValidate(node) && passes(check(node));

  /// Whether [node] takes part in validation and fails it.
  bool isInvalid(int node) => willValidate(node) && !passes(check(node));

  /// Whether some control in the form or fieldset [group] fails validation.
  bool groupIsInvalid(int group) {
    var invalid = false;
    bool visit(int node) {
      final counts =
          controls.isListed(node) &&
          arena.tagAtom[node] != Atoms.fieldset &&
          isInvalid(node);
      if (counts) invalid = true;
      return !invalid;
    }

    controls.forEachUnder(group, visit);
    final isForm = arena.tagAtom[group] == Atoms.form;
    if (invalid || !isForm || !arena.hasAttribute(group, Atoms.idAttr)) {
      return invalid;
    }
    // Controls outside the form name it through their `form` attribute.
    var root = group;
    while (arena.parentIdx[root] != DocumentArena.noNode) {
      root = arena.parentIdx[root];
    }
    controls.forEachUnder(root, (node) {
      if (arena.isInside(node, group)) return true;
      if (controls.formOwner(node) != group) return true;
      return visit(node);
    });
    return invalid;
  }

  /// Whether the number, range or date input [node] has a minimum or
  /// maximum to be in or out of.
  bool hasRange(int node) {
    if (arena.tagAtom[node] != Atoms.input) return false;
    final type = controls.inputType(node);
    if (type == 'range') return true;
    if (!InputValues.numeric.contains(type)) return false;
    double limit(int name) =>
        InputValues.toNumber(type, arena.attribute(node, name) ?? '');
    return !limit(controls.minAtom).isNaN || !limit(controls.maxAtom).isNaN;
  }

  bool _isEmptyValue(int node) => switch (arena.tagAtom[node]) {
    Atoms.textarea => arena.controls.value(node).isEmpty,
    Atoms.select =>
      controls
          .selectedOptions(node)
          .every((option) => controls.optionValue(option).isEmpty),
    _ => controls.inputValue(node).isEmpty,
  };

  ValidityFailures _failures({
    bool valueMissing = false,
    bool typeMismatch = false,
    bool patternMismatch = false,
    bool rangeUnderflow = false,
    bool rangeOverflow = false,
    bool stepMismatch = false,
    bool customError = false,
    bool tooLong = false,
    bool tooShort = false,
    bool badInput = false,
  }) => (
    valueMissing: valueMissing,
    typeMismatch: typeMismatch,
    patternMismatch: patternMismatch,
    rangeUnderflow: rangeUnderflow,
    rangeOverflow: rangeOverflow,
    stepMismatch: stepMismatch,
    customError: customError,
    tooLong: tooLong,
    tooShort: tooShort,
    badInput: badInput,
  );

  /// The constraints [node] fails right now.
  ValidityFailures check(int node) {
    if (arena.internals.isFormAssociated(node)) return _internals(node);
    final custom = arena.controls.customValidity(node) != null;
    final tag = arena.tagAtom[node];
    final required = arena.hasAttribute(node, controls.requiredAtom);
    if (tag == Atoms.select || tag == Atoms.textarea) {
      return _failures(
        valueMissing: required && _isEmptyValue(node),
        customError: custom,
      );
    }
    if (tag != Atoms.input) {
      if (!custom) return _none;
      return _failures(customError: true);
    }
    final type = controls.inputType(node);
    final value = controls.inputValue(node);
    final missing = switch (type) {
      'checkbox' => required && !arena.controls.isChecked(node),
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
    final patternMismatch =
        patternApplies && !_matchesPattern(pattern, node, type, value);
    var underflow = false;
    var overflow = false;
    var stepMismatch = false;
    if (InputValues.numeric.contains(type)) {
      final number = InputValues.toNumber(type, value);
      final min = InputValues.toNumber(
        type,
        arena.attribute(node, controls.minAtom) ?? '',
      );
      final max = InputValues.toNumber(
        type,
        arena.attribute(node, controls.maxAtom) ?? '',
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

  /// The constraints a form-associated custom element set for itself.
  ValidityFailures _internals(int node) {
    final flags = arena.internals.validityFlags(node);
    bool has(int flag) => flags & flag != 0;
    return _failures(
      valueMissing: has(ValidityFlag.valueMissing),
      typeMismatch: has(ValidityFlag.typeMismatch),
      patternMismatch: has(ValidityFlag.patternMismatch),
      rangeUnderflow: has(ValidityFlag.rangeUnderflow),
      rangeOverflow: has(ValidityFlag.rangeOverflow),
      stepMismatch: has(ValidityFlag.stepMismatch),
      customError: has(ValidityFlag.customError),
      tooLong: has(ValidityFlag.tooLong),
      tooShort: has(ValidityFlag.tooShort),
      badInput: has(ValidityFlag.badInput),
    );
  }

  bool _radioMissing(int radio) {
    final group = controls.radioGroup(radio);
    final anyRequired = group.any(
      (node) => arena.hasAttribute(node, controls.requiredAtom),
    );
    if (!anyRequired) return false;
    return !group.any(arena.controls.isChecked);
  }

  bool _emailsValid(int node, String value) {
    if (!arena.hasAttribute(node, controls.multipleAtom)) {
      return _email.hasMatch(value);
    }
    return value.split(',').every((part) => _email.hasMatch(part.trim()));
  }

  bool _urlValid(String value) {
    final parsed = Uri.tryParse(value);
    return parsed != null && parsed.hasScheme && parsed.scheme.isNotEmpty;
  }

  bool _matchesPattern(String pattern, int node, String type, String value) {
    if (_patterns.length > 256) _patterns.clear();
    final expression = _patterns.putIfAbsent(pattern, () {
      try {
        return RegExp('^(?:$pattern)\$', unicode: true);
      } on FormatException {
        return null;
      }
    });
    if (expression == null) return true;
    if (type == 'email' && arena.hasAttribute(node, controls.multipleAtom)) {
      return value.split(',').every((part) => expression.hasMatch(part.trim()));
    }
    return expression.hasMatch(value);
  }

  bool _stepMismatch(int node, String type, double number, double min) {
    if (number.isNaN) return false;
    final raw = (arena.attribute(node, controls.stepAtom) ?? '').toLowerCase();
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
}
