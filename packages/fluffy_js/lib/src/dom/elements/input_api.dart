import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/elements/element_api_base.dart';
import 'package:fluffy_js/src/dom/elements/form_state.dart';
import 'package:fluffy_js/src/dom/elements/input_values.dart';
import 'package:fluffy_js/src/dom/url_parts.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `HTMLInputElement`, `HTMLTextAreaElement` and `HTMLButtonElement`: values
/// and their defaults, checked state, number and date conversions, text
/// selection and the reflected attributes with their browser defaults.
final class InputApi extends ElementApiBase {
  InputApi(super.ctx, super.state);

  late final JsObject _fileListProto;
  final Map<int, JsObject> _fileLists = {};

  late final int _minAtom = atom('min');
  late final int _maxAtom = atom('max');
  late final int _stepAtom = atom('step');

  void install() {
    _fileListProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'FileList',
      _fileListProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.accessor(_fileListProto, 'length', (_, _) => 0);
    vm.method(_fileListProto, 'item', (_, _) => null, arity: 1);
    final arrayIterator = vm.arrayProto.lookup('@@iterator');
    vm.method(_fileListProto, '@@iterator', (_, _) {
      if (arrayIterator is! JsFunction) return undefined;
      return vm.callFunction(arrayIterator, vm.newArray(), const []);
    });
    if (protoOf('input') case final input?) _input(input);
    if (protoOf('textarea') case final textarea?) _textarea(textarea);
    if (protoOf('button') case final button?) _button(button);
  }

  String _type(int node) => state.inputType(node);

  ({double min, double max, double? step}) _rangeLimits(int node) {
    double parsed(int name, double fallback) {
      final number = InputValues.toNumber(
        'number',
        arena.attribute(node, name) ?? '',
      );
      return switch (number.isNaN) {
        true => fallback,
        false => number,
      };
    }

    final step = switch ((arena.attribute(node, _stepAtom) ?? '')
        .toLowerCase()) {
      'any' => null,
      final raw => switch (InputValues.toNumber('number', raw)) {
        final double value when value > 0 => value,
        _ => 1.0,
      },
    };
    return (min: parsed(_minAtom, 0), max: parsed(_maxAtom, 100), step: step);
  }

  /// The input's value as script reads it.
  String inputValue(int node) {
    final type = _type(node);
    switch (type) {
      case 'checkbox' || 'radio':
        return arena.attribute(node, Atoms.valueAttr) ?? 'on';
      case 'file':
        return '';
      case 'hidden' || 'submit' || 'image' || 'reset' || 'button':
        return arena.attribute(node, Atoms.valueAttr) ?? '';
    }
    return InputValues.sanitize(
      type,
      arena.attribute(node, Atoms.valueAttr) ?? '',
      range: switch (type) {
        'range' => _rangeLimits(node),
        _ => null,
      },
    );
  }

  void _setInputValue(int node, String value) {
    final type = _type(node);
    switch (type) {
      case 'checkbox' ||
          'radio' ||
          'hidden' ||
          'submit' ||
          'image' ||
          'reset' ||
          'button':
        arena.setAttribute(node, Atoms.valueAttr, value);
        ctx.changed();
        return;
      case 'file':
        if (value.isNotEmpty) {
          vm.throwDomError(
            'InvalidStateError',
            "Failed to set the 'value' property on 'HTMLInputElement': This "
                'input element accepts a filename, which may only be '
                'programmatically set to the empty string.',
          );
        }
        return;
    }
    final clean = InputValues.sanitize(
      type,
      value,
      range: switch (type) {
        'range' => _rangeLimits(node),
        _ => null,
      },
    );
    state.setRawValue(node, clean);
    state.selections[node] = (
      start: clean.length,
      end: clean.length,
      direction: 'none',
    );
  }

  void _input(JsObject proto) {
    vm.accessor(
      proto,
      'type',
      (thisValue, _) => _type(self(thisValue)),
      (thisValue, args) {
        arena.setAttribute(
          self(thisValue),
          Atoms.typeAttr,
          text(arg(args, 0)),
        );
        ctx.changed();
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'value',
      (thisValue, _) => inputValue(self(thisValue)),
      (thisValue, args) {
        final value = switch (arg(args, 0)) {
          null => '',
          final raw => text(raw),
        };
        _setInputValue(self(thisValue), value);
        return undefined;
      },
    );
    _defaultValue(proto);
    vm.accessor(
      proto,
      'checked',
      (thisValue, _) => arena.hasAttribute(self(thisValue), Atoms.checked),
      (thisValue, args) {
        state.setChecked(self(thisValue), vm.toBoolean(arg(args, 0)));
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'defaultChecked',
      (thisValue, _) {
        final node = self(thisValue);
        return state.defaultChecked[node] ??
            arena.hasAttribute(node, Atoms.checked);
      },
      (thisValue, args) {
        final node = self(thisValue);
        final wanted = vm.toBoolean(arg(args, 0));
        if (state.defaultChecked.containsKey(node)) {
          state.defaultChecked[node] = wanted;
          return undefined;
        }
        // An unchanged control follows its default, and a radio that
        // becomes checked that way unchecks the rest of its group.
        state.setChecked(node, wanted);
        state.defaultChecked.remove(node);
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'indeterminate',
      (thisValue, _) => state.indeterminate.contains(self(thisValue)),
      (thisValue, args) {
        final node = self(thisValue);
        switch (vm.toBoolean(arg(args, 0))) {
          case true:
            state.indeterminate.add(node);
          case false:
            state.indeterminate.remove(node);
        }
        ctx.changed();
        return undefined;
      },
    );
    _numbers(proto);
    vm.accessor(proto, 'files', (thisValue, _) {
      final node = self(thisValue);
      if (_type(node) != 'file') return null;
      return _fileLists[node] ??= JsObject(_fileListProto);
    }, (_, _) => undefined);
    vm.accessor(proto, 'list', (thisValue, _) {
      final id = arena.attribute(self(thisValue), state.listAtom);
      if (id == null) return null;
      final target = arena.elementById(atom(id));
      if (target == DocumentArena.noNode ||
          arena.tagAtom[target] != state.datalistAtom) {
        return null;
      }
      return ctx.wrap(target);
    });
    vm.method(proto, 'showPicker', (_, _) => undefined);
    reflectInteger(proto, 'size', 'size', fallback: 20, minimum: 1);
    reflectInteger(proto, 'maxLength', 'maxlength', fallback: -1, minimum: 0);
    reflectInteger(proto, 'minLength', 'minlength', fallback: -1, minimum: 0);
    for (final (property, attribute) in const [
      ('accept', 'accept'),
      ('alt', 'alt'),
      ('dirName', 'dirname'),
      ('formAction', 'formaction'),
      ('formTarget', 'formtarget'),
      ('inputMode', 'inputmode'),
    ]) {
      reflectString(proto, property, attribute);
    }
    reflectBoolean(proto, 'formNoValidate', 'formnovalidate');
    _selection(proto, (node) => InputValues.selectable.contains(_type(node)));
  }

  /// `defaultValue`: the attribute, or the value before script changed it.
  void _defaultValue(JsObject proto) {
    vm.accessor(
      proto,
      'defaultValue',
      (thisValue, _) => state.defaultValue(self(thisValue)) ?? '',
      (thisValue, args) {
        final node = self(thisValue);
        final value = text(arg(args, 0));
        if (state.isDirty(node)) {
          state.defaultValues[node] = value;
          return undefined;
        }
        switch (arena.tagAtom[node]) {
          case Atoms.textarea:
            ctx.setText(node, value);
          default:
            arena.setAttribute(node, Atoms.valueAttr, value);
            ctx.changed();
        }
        return undefined;
      },
    );
  }

  void _numbers(JsObject proto) {
    Never unsupported(String what) => vm.throwDomError(
      'InvalidStateError',
      "Failed to set the '$what' property on 'HTMLInputElement': This input "
          'element does not support ${switch (what) {
            'valueAsDate' => 'Date',
            _ => 'Number',
          }} values.',
    );

    vm.accessor(
      proto,
      'valueAsNumber',
      (thisValue, _) {
        final node = self(thisValue);
        final type = _type(node);
        if (!InputValues.numeric.contains(type)) return double.nan;
        return InputValues.toNumber(type, inputValue(node));
      },
      (thisValue, args) {
        final node = self(thisValue);
        final type = _type(node);
        if (!InputValues.numeric.contains(type)) unsupported('valueAsNumber');
        final number = vm.toNumber(arg(args, 0)).toDouble();
        _setInputValue(node, InputValues.fromNumber(type, number));
        return undefined;
      },
    );
    final dateConstructor = vm.globalObject.lookup('Date');
    final dateProto = switch (dateConstructor) {
      final JsObject constructor => switch (constructor.lookup('prototype')) {
        final JsObject found => found,
        _ => vm.objectProto,
      },
      _ => vm.objectProto,
    };
    vm.accessor(
      proto,
      'valueAsDate',
      (thisValue, _) {
        final node = self(thisValue);
        final type = _type(node);
        if (!InputValues.dated.contains(type)) return null;
        final number = InputValues.toNumber(type, inputValue(node));
        if (number.isNaN) return null;
        final millis = switch (type) {
          'month' => DateTime.utc(
            1970 + number ~/ 12,
            number.toInt() % 12 + 1,
          ).millisecondsSinceEpoch.toDouble(),
          _ => number,
        };
        return JsDate(dateProto, millis);
      },
      (thisValue, args) {
        final node = self(thisValue);
        final type = _type(node);
        if (!InputValues.dated.contains(type)) unsupported('valueAsDate');
        final given = arg(args, 0);
        if (given == null) {
          _setInputValue(node, '');
          return undefined;
        }
        if (given is! JsDate) {
          vm.throwError(
            'TypeError',
            "Failed to set the 'valueAsDate' property on 'HTMLInputElement': "
                "The provided value is not a 'Date'.",
          );
        }
        final millis = given.millis.toDouble();
        final number = switch (type) {
          'month' => _monthsSinceEpoch(millis),
          _ => millis,
        };
        _setInputValue(node, InputValues.fromNumber(type, number));
        return undefined;
      },
    );
    for (final (name, sign) in const [('stepUp', 1), ('stepDown', -1)]) {
      vm.method(proto, name, (thisValue, args) {
        final steps = switch (arg(args, 0)) {
          final value when identical(value, undefined) => 1,
          final value => vm.toInteger(value),
        };
        _step(self(thisValue), name, sign * steps);
        return undefined;
      });
    }
  }

  double _monthsSinceEpoch(double millis) {
    final date = DateTime.fromMillisecondsSinceEpoch(
      millis.floor(),
      isUtc: true,
    );
    return ((date.year - 1970) * 12 + date.month - 1).toDouble();
  }

  /// `stepUp(n)` and `stepDown(n)`.
  void _step(int node, String method, int steps) {
    final type = _type(node);
    Never invalid(String why) => vm.throwDomError(
      'InvalidStateError',
      "Failed to execute '$method' on 'HTMLInputElement': $why",
    );
    if (!InputValues.numeric.contains(type)) {
      invalid('This form element is not allowed to have its value stepped.');
    }
    final rawStep = (arena.attribute(node, _stepAtom) ?? '').toLowerCase();
    if (rawStep == 'any') {
      invalid('This form element does not have an allowed value step.');
    }
    final scale = InputValues.stepScale(type);
    final step =
        switch (InputValues.toNumber('number', rawStep)) {
          final double value when value > 0 => value,
          _ => InputValues.defaultStep(type),
        } *
        scale;
    final min = InputValues.toNumber(
      type,
      arena.attribute(node, _minAtom) ?? '',
    );
    final max = InputValues.toNumber(
      type,
      arena.attribute(node, _maxAtom) ?? '',
    );
    final base = switch (min.isNaN) {
      true => switch (InputValues.toNumber(
        type,
        arena.attribute(node, Atoms.valueAttr) ?? '',
      )) {
        final double value when !value.isNaN && type != 'range' => value,
        _ => 0.0,
      },
      false => min,
    };
    var value = switch (InputValues.toNumber(type, inputValue(node))) {
      final double current when current.isNaN => 0.0,
      final double current => current,
    };
    final offset = (value - base) / step;
    final aligned = (offset - offset.roundToDouble()).abs() < 1e-9;
    // A value off the step grid moves to the next grid point in the
    // direction asked, however many steps were asked for.
    value = switch ((aligned, steps > 0)) {
      (true, _) => value + steps * step,
      (false, true) => base + offset.ceilToDouble() * step,
      (false, false) => base + offset.floorToDouble() * step,
    };
    if (!min.isNaN && value < min) value = min;
    if (!max.isNaN && value > max) value = max;
    _setInputValue(node, InputValues.fromNumber(type, value));
  }

  /// `select()`, `selectionStart`, `selectionEnd`, `selectionDirection`,
  /// `setSelectionRange()` and `setRangeText()` for the controls [applies]
  /// accepts; others read `null` and throw on writes.
  void _selection(JsObject proto, bool Function(int node) applies) {
    final interface = switch (identical(proto, protoOf('textarea'))) {
      true => 'HTMLTextAreaElement',
      false => 'HTMLInputElement',
    };
    String valueOf(int node) => switch (arena.tagAtom[node]) {
      Atoms.textarea => state.rawValue(node),
      _ => inputValue(node),
    };
    TextSelection current(int node) {
      final length = valueOf(node).length;
      final stored =
          state.selections[node] ?? (start: 0, end: 0, direction: 'none');
      final end = stored.end.clamp(0, length);
      return (
        start: stored.start.clamp(0, end),
        end: end,
        direction: stored.direction,
      );
    }

    int checked(Object? thisValue, String what) {
      final node = self(thisValue);
      if (applies(node)) return node;
      vm.throwDomError(
        'InvalidStateError',
        "Failed to execute '$what' on '$interface': The input element's type "
            "('${_type(node)}') does not support selection.",
      );
    }

    void store(int node, int start, int end, String direction) {
      final length = valueOf(node).length;
      final clampedEnd = end.clamp(0, length);
      state.selections[node] = (
        start: start.clamp(0, clampedEnd),
        end: clampedEnd,
        direction: direction,
      );
    }

    vm.method(proto, 'select', (thisValue, _) {
      final node = self(thisValue);
      final kind = _type(node);
      final textLike =
          arena.tagAtom[node] == Atoms.textarea ||
          applies(node) ||
          kind == 'email' ||
          kind == 'number';
      if (!textLike) return undefined;
      state.selections[node] = (
        start: 0,
        end: valueOf(node).length,
        direction: 'none',
      );
      return undefined;
    });
    vm.accessor(
      proto,
      'selectionStart',
      (thisValue, _) {
        final node = self(thisValue);
        if (!applies(node)) return null;
        return current(node).start;
      },
      (thisValue, args) {
        final node = checked(thisValue, 'selectionStart');
        final start = vm.toInteger(arg(args, 0));
        final now = current(node);
        final end = switch (now.end < start) {
          true => start,
          false => now.end,
        };
        store(node, start, end, now.direction);
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'selectionEnd',
      (thisValue, _) {
        final node = self(thisValue);
        if (!applies(node)) return null;
        return current(node).end;
      },
      (thisValue, args) {
        final node = checked(thisValue, 'selectionEnd');
        final now = current(node);
        store(node, now.start, vm.toInteger(arg(args, 0)), now.direction);
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'selectionDirection',
      (thisValue, _) {
        final node = self(thisValue);
        if (!applies(node)) return null;
        return switch (current(node).direction) {
          'backward' => 'backward',
          _ => 'forward',
        };
      },
      (thisValue, args) {
        final node = checked(thisValue, 'selectionDirection');
        final now = current(node);
        store(node, now.start, now.end, _direction(arg(args, 0)));
        return undefined;
      },
    );
    vm.method(proto, 'setSelectionRange', (thisValue, args) {
      final node = checked(thisValue, 'setSelectionRange');
      store(
        node,
        vm.toInteger(arg(args, 0)),
        vm.toInteger(arg(args, 1)),
        _direction(arg(args, 2)),
      );
      return undefined;
    }, arity: 2);
    vm.method(proto, 'setRangeText', (thisValue, args) {
      final node = checked(thisValue, 'setRangeText');
      final replacement = text(arg(args, 0));
      final now = current(node);
      final value = valueOf(node);
      var start = now.start;
      var end = now.end;
      if (args.length >= 3) {
        start = vm.toInteger(args[1]);
        end = vm.toInteger(args[2]);
        if (start > end) {
          vm.throwDomError(
            'IndexSizeError',
            "Failed to execute 'setRangeText' on '$interface': The provided "
                'start value ($start) is larger than the provided end value '
                '($end).',
          );
        }
      }
      start = start.clamp(0, value.length);
      end = end.clamp(0, value.length);
      final updated =
          value.substring(0, start) + replacement + value.substring(end);
      final mode = switch (args.length >= 4) {
        true => text(args[3]),
        false => 'preserve',
      };
      final newEnd = start + replacement.length;
      final delta = replacement.length - (end - start);
      final selection = switch (mode) {
        'select' => (start: start, end: newEnd),
        'start' => (start: start, end: start),
        'end' => (start: newEnd, end: newEnd),
        _ => (
          start: switch (now.start) {
            final at when at > end => at + delta,
            final at when at > start => start,
            final at => at,
          },
          end: switch (now.end) {
            final at when at > end => at + delta,
            final at when at > start => newEnd,
            final at => at,
          },
        ),
      };
      state.setRawValue(node, updated);
      store(node, selection.start, selection.end, now.direction);
      return undefined;
    }, arity: 1);
  }

  String _direction(Object? value) => switch (value) {
    final String text when text == 'forward' || text == 'backward' => text,
    _ => 'none',
  };

  void _textarea(JsObject proto) {
    vm.accessor(proto, 'type', (_, _) => 'textarea');
    vm.accessor(
      proto,
      'value',
      (thisValue, _) => state.rawValue(self(thisValue)),
      (thisValue, args) {
        final node = self(thisValue);
        final value = switch (arg(args, 0)) {
          null => '',
          final raw => text(
            raw,
          ).replaceAll('\r\n', '\n').replaceAll('\r', '\n'),
        };
        state.setRawValue(node, value);
        state.selections[node] = (
          start: value.length,
          end: value.length,
          direction: 'none',
        );
        return undefined;
      },
    );
    _defaultValue(proto);
    vm.accessor(
      proto,
      'textLength',
      (thisValue, _) => state.rawValue(self(thisValue)).length,
    );
    reflectInteger(proto, 'rows', 'rows', fallback: 2, minimum: 1);
    reflectInteger(proto, 'cols', 'cols', fallback: 20, minimum: 1);
    reflectInteger(proto, 'maxLength', 'maxlength', fallback: -1, minimum: 0);
    reflectInteger(proto, 'minLength', 'minlength', fallback: -1, minimum: 0);
    reflectString(proto, 'wrap', 'wrap');
    reflectString(proto, 'dirName', 'dirname');
    reflectString(proto, 'inputMode', 'inputmode');
    _selection(proto, (_) => true);
  }

  void _button(JsObject proto) {
    vm.accessor(
      proto,
      'type',
      (thisValue, _) => state.buttonType(self(thisValue)),
      (thisValue, args) {
        arena.setAttribute(
          self(thisValue),
          Atoms.typeAttr,
          text(arg(args, 0)),
        );
        ctx.changed();
        return undefined;
      },
    );
    reflectString(proto, 'value', 'value');
    vm.accessor(proto, 'formAction', (thisValue, _) {
      final node = self(thisValue);
      final raw = arena.attribute(node, atom('formaction')) ?? '';
      final form = state.formOwner(node);
      if (raw.isEmpty && form != DocumentArena.noNode) {
        final action = arena.attribute(form, atom('action')) ?? '';
        if (action.isNotEmpty) return UrlParts.resolve(ctx.baseUrl, action);
      }
      if (raw.isEmpty) return ctx.baseUrl;
      return UrlParts.resolve(ctx.baseUrl, raw);
    });
    reflectKeyword(
      proto,
      'formMethod',
      'formmethod',
      const {'get', 'post', 'dialog'},
      missing: '',
      invalid: 'get',
    );
    reflectKeyword(
      proto,
      'formEnctype',
      'formenctype',
      const {
        'application/x-www-form-urlencoded',
        'multipart/form-data',
        'text/plain',
      },
      missing: '',
      invalid: 'application/x-www-form-urlencoded',
    );
    reflectString(proto, 'formTarget', 'formtarget');
    reflectBoolean(proto, 'formNoValidate', 'formnovalidate');
  }
}
