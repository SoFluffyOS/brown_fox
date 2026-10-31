import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/aria_reflection.dart';
import 'package:fluffy_js/src/dom/custom_elements.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/elements/element_api_base.dart';
import 'package:fluffy_js/src/dom/elements/validity_api.dart';
import 'package:fluffy_js/src/dom/network_data.dart';
import 'package:fluffy_js/src/dom/string_set.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// An `ElementInternals`: the handle `attachInternals()` gives a custom
/// element for its own use.
final class JsElementInternals extends JsObject implements AriaStore {
  JsElementInternals(super.proto, this.node, this.formAssociated);

  final int node;
  final bool formAssociated;

  final Map<String, String> _strings = {};
  final Map<String, List<int>> _nodes = {};
  final Map<String, JsArray> _arrays = {};
  JsObject? states;
  JsObject? labels;

  @override
  String get className => 'ElementInternals';

  @override
  String? read(String attribute) => _strings[attribute];

  @override
  void write(String attribute, String? value) {
    switch (value) {
      case final String text:
        _strings[attribute] = text;
      case null:
        _strings.remove(attribute);
    }
  }

  @override
  List<int>? elements(String attribute) => _nodes[attribute];

  @override
  void setElements(String attribute, List<int>? nodes) {
    _arrays.remove(attribute);
    switch (nodes) {
      case final List<int> held:
        _nodes[attribute] = held;
      case null:
        _nodes.remove(attribute);
    }
  }

  @override
  JsArray? cachedArray(String attribute) => _arrays[attribute];

  @override
  void cacheArray(String attribute, JsArray array) =>
      _arrays[attribute] = array;
}

/// `ElementInternals`, `attachInternals()` and `CustomStateSet`: what form
/// associated custom elements use to take part in forms, report validity
/// and expose states to `:state()` and default semantics to ARIA.
final class ElementInternalsApi extends ElementApiBase {
  ElementInternalsApi(
    super.ctx,
    super.state,
    this.exceptions,
    this.customElements,
    this.validity,
  );

  final DomExceptionApi exceptions;
  final CustomElementsApi customElements;
  final ValidityApi validity;

  late final JsObject _proto;
  late final JsObject _statesProto;
  final Map<int, JsElementInternals> _attached = {};
  final Map<int, Map<String, ({List<int> nodes, JsArray? array})>>
  _explicitElements = {};

  void install() {
    _proto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    _statesProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    for (final (name, proto) in [
      ('ElementInternals', _proto),
      ('CustomStateSet', _statesProto),
    ]) {
      vm.defineConstructor(
        name,
        proto,
        (_, _) => vm.throwError(
          'TypeError',
          "Failed to construct '$name': Illegal constructor",
        ),
        (_, _) => vm.throwError(
          'TypeError',
          "Failed to construct '$name': Illegal constructor",
        ),
      );
      proto.put('@@toStringTag', name);
      proto.nonEnumerable = {...?proto.nonEnumerable, '@@toStringTag'};
    }
    vm.method(ctx.htmlElementProto, 'attachInternals', (thisValue, _) {
      return _attach(self(thisValue));
    });
    _members();
    installStringSetMembers(vm, _statesProto, 'CustomStateSet');
    AriaReflection(ctx)
      ..install(_proto, store: _internals)
      ..install(
        ctx.elementProto,
        store: (thisValue) =>
            ElementAriaStore(ctx, self(thisValue), _explicitElements),
      );
  }

  JsElementInternals _internals(Object? thisValue) {
    if (thisValue is JsElementInternals) return thisValue;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  Never _fail(String name, String message) =>
      throw JsThrow(exceptions.make(name, message));

  JsElementInternals _attach(int node) {
    const where = "Failed to execute 'attachInternals' on 'HTMLElement'";
    final info = customElements.internalsInfo(node);
    if (info == null) {
      _fail(
        'NotSupportedError',
        '$where: Unable to attach ElementInternals to non-custom elements.',
      );
    }
    if (info.internalsDisabled) {
      _fail(
        'NotSupportedError',
        '$where: ElementInternals is disabled by disabledFeature static field.',
      );
    }
    if (_attached.containsKey(node)) {
      _fail(
        'NotSupportedError',
        '$where: ElementInternals for the specified element was already '
            'attached.',
      );
    }
    return _attached[node] = JsElementInternals(
      _proto,
      node,
      info.formAssociated,
    );
  }

  /// The node behind [internals] when it belongs to a form-associated
  /// element; other elements throw, as Chrome's form members do.
  int _formNode(Object? thisValue, String what, {bool property = false}) {
    final internals = _internals(thisValue);
    if (internals.formAssociated) return internals.node;
    final prefix = switch (property) {
      true => "Failed to read the '$what' property from 'ElementInternals'",
      false => "Failed to execute '$what' on 'ElementInternals'",
    };
    _fail(
      'NotSupportedError',
      '$prefix: The target element is not a form-associated custom element.',
    );
  }

  void _members() {
    vm.accessor(_proto, 'shadowRoot', (thisValue, _) {
      final root = arena.shadow.rootOf(_internals(thisValue).node);
      if (root == DocumentArena.noNode) return null;
      return ctx.wrap(root);
    });
    vm.accessor(_proto, 'form', (thisValue, _) {
      final node = _formNode(thisValue, 'form', property: true);
      return ctx.wrap(state.formOwner(node));
    });
    vm.accessor(_proto, 'labels', (thisValue, _) {
      final internals = _internals(thisValue);
      final node = _formNode(thisValue, 'labels', property: true);
      return internals.labels ??= ctx.liveNodeList(() => state.labelsOf(node));
    });
    vm.accessor(_proto, 'willValidate', (thisValue, _) {
      final node = _formNode(thisValue, 'willValidate', property: true);
      return validity.willValidate(node);
    });
    vm.accessor(_proto, 'validity', (thisValue, _) {
      final node = _formNode(thisValue, 'validity', property: true);
      return validity.validityOf(node);
    });
    vm.accessor(_proto, 'validationMessage', (thisValue, _) {
      final node = _formNode(thisValue, 'validationMessage', property: true);
      return arena.internals.validityMessage(node);
    });
    vm.accessor(_proto, 'states', (thisValue, _) {
      final internals = _internals(thisValue);
      final node = internals.node;
      return internals.states ??= JsStringSet(
        _statesProto,
        arena.internals.statesFor(node),
        'CustomStateSet',
        () {
          arena.internals.statesChanged(node);
          ctx.changed();
        },
      );
    });
    vm.method(_proto, 'checkValidity', (thisValue, _) {
      return validity.checkValidity(_formNode(thisValue, 'checkValidity'));
    });
    vm.method(_proto, 'reportValidity', (thisValue, _) {
      return validity.checkValidity(_formNode(thisValue, 'reportValidity'));
    });
    vm.method(_proto, 'setFormValue', _setFormValue, arity: 1);
    vm.method(_proto, 'setValidity', _setValidity, arity: 1);
  }

  Object? _setFormValue(Object? thisValue, List<Object?> args) {
    final node = _formNode(thisValue, 'setFormValue');
    if (args.isEmpty) {
      vm.throwError(
        'TypeError',
        "Failed to execute 'setFormValue' on 'ElementInternals': "
            '1 argument required, but only 0 present.',
      );
    }
    final value = args.first;
    arena.internals.setFormValue(node, switch (value) {
      null => null,
      JsUndefined() => 'undefined',
      final JsFile file => file,
      final JsFormData form => List<(String, Object)>.of(form.entries),
      _ => vm.toStringValue(value),
    });
    return undefined;
  }

  static const _flagBits = {
    'valueMissing': ValidityFlag.valueMissing,
    'typeMismatch': ValidityFlag.typeMismatch,
    'patternMismatch': ValidityFlag.patternMismatch,
    'tooLong': ValidityFlag.tooLong,
    'tooShort': ValidityFlag.tooShort,
    'rangeUnderflow': ValidityFlag.rangeUnderflow,
    'rangeOverflow': ValidityFlag.rangeOverflow,
    'stepMismatch': ValidityFlag.stepMismatch,
    'badInput': ValidityFlag.badInput,
    'customError': ValidityFlag.customError,
  };

  Object? _setValidity(Object? thisValue, List<Object?> args) {
    const where = "Failed to execute 'setValidity' on 'ElementInternals'";
    final node = _formNode(thisValue, 'setValidity');
    if (args.isEmpty) {
      vm.throwError(
        'TypeError',
        '$where: 1 argument required, but only 0 present.',
      );
    }
    final dictionary = args.first;
    var flags = 0;
    switch (dictionary) {
      case final JsObject object:
        for (final MapEntry(key: name, value: bit) in _flagBits.entries) {
          if (vm.toBoolean(vm.getProp(object, name))) flags |= bit;
        }
      case null || JsUndefined():
        break;
      default:
        vm.throwError(
          'TypeError',
          "$where: The provided value is not of type 'ValidityStateFlags'.",
        );
    }
    if (flags == 0) {
      arena.internals.setValidity(node, 0, '');
      ctx.changed();
      return undefined;
    }
    final message = switch (argAt(args, 1)) {
      JsUndefined() => '',
      final Object? value => vm.toStringValue(value),
    };
    if (message.isEmpty) {
      vm.throwError(
        'TypeError',
        '$where: The second argument should not be empty if one or more '
            'flags in the first argument are true.',
      );
    }
    final anchor = argAt(args, 2);
    if (anchor != null && anchor is! JsUndefined) {
      final target = ctx.unwrap(anchor);
      if (target == DocumentArena.noNode || !arena.isElement(target)) {
        vm.throwError(
          'TypeError',
          "$where: parameter 3 is not of type 'HTMLElement'.",
        );
      }
      if (!_isShadowIncludingDescendant(target, node)) {
        _fail(
          'NotFoundError',
          '$where: The Element argument should be a shadow-including '
              'inclusive descendant of the target element.',
        );
      }
    }
    arena.internals.setValidity(node, flags, message);
    ctx.changed();
    return undefined;
  }

  bool _isShadowIncludingDescendant(int node, int host) {
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      if (cursor == host) return true;
      cursor = arena.eventParent(cursor);
    }
    return false;
  }
}
