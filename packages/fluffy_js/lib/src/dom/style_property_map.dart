import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/typed_om.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A `StylePropertyMap` over a `CSSStyleDeclaration`, as a style rule's
/// `styleMap` is: it reads and writes the declarations of that object.
final class JsStylePropertyMap extends JsObject {
  JsStylePropertyMap(super.proto, this.declaration);

  /// The `CSSStyleDeclaration` the map reads, made anew on each read, as a
  /// rule's `style` is.
  final Object? Function() declaration;

  @override
  String get className => 'StylePropertyMap';
}

/// `StylePropertyMapReadOnly` and `StylePropertyMap`.
final class StylePropertyMaps {
  StylePropertyMaps(this.vm, this.typedOm);

  final Interpreter vm;
  final TypedOm typedOm;

  late final JsObject readOnlyProto;
  late final JsObject proto;

  /// A map over the declaration [declaration] gives.
  JsStylePropertyMap mapOf(Object? Function() declaration) =>
      JsStylePropertyMap(proto, declaration);

  static final RegExp _unitValue = RegExp(
    r'^(-?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?)([a-z%]*)$',
  );

  /// A value as a `CSSStyleValue`: a number with a unit `CSS` knows as a
  /// `CSSUnitValue`, anything else as the text it is written as.
  JsObject _value(String text) {
    if (_unitValue.firstMatch(text) case final match?) {
      final unit = switch (match.group(2) ?? '') {
        '' => 'number',
        '%' => 'percent',
        final written => written,
      };
      final number = double.tryParse(match.group(1) ?? '');
      if (number != null && TypedOm.units.contains(unit)) {
        return typedOm.make(number, unit);
      }
    }
    return typedOm.text(text);
  }

  void install() {
    readOnlyProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    proto = JsObject(readOnlyProto)..hidesFromEnumeration = true;
    for (final (name, prototype) in [
      ('StylePropertyMapReadOnly', readOnlyProto),
      ('StylePropertyMap', proto),
    ]) {
      vm.defineConstructor(
        name,
        prototype,
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
        (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      );
    }
    vm.fillOnFirstUse([readOnlyProto, proto], _members);
  }

  JsStylePropertyMap _self(Object? value) {
    if (value is JsStylePropertyMap) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  Object? _call(Object? target, String method, List<Object?> args) =>
      vm.callFunction(vm.getProp(target, method), target, args);

  String _read(JsStylePropertyMap map, String property) => vm.toStringValue(
    _call(map.declaration(), 'getPropertyValue', [property]),
  );

  List<String> _names(JsStylePropertyMap map) {
    final declaration = map.declaration();
    final length = vm.toNumber(vm.getProp(declaration, 'length')).toInt();
    return [
      for (var index = 0; index < length; index++)
        vm.toStringValue(_call(declaration, 'item', [index])),
    ];
  }

  JsArray _entries(JsStylePropertyMap map) => vm.newArray([
    for (final name in _names(map))
      vm.newArray([
        name,
        vm.newArray([_value(_read(map, name))]),
      ]),
  ]);

  void _members() {
    vm.method1(readOnlyProto, 'get', (thisValue, first) {
      final text = _read(_self(thisValue), vm.toStringValue(first));
      if (text.isEmpty) return undefined;
      return _value(text);
    }, arity: 1);
    vm.method1(readOnlyProto, 'getAll', (thisValue, first) {
      final text = _read(_self(thisValue), vm.toStringValue(first));
      return vm.newArray([if (text.isNotEmpty) _value(text)]);
    }, arity: 1);
    vm.method1(
      readOnlyProto,
      'has',
      (thisValue, first) =>
          _read(_self(thisValue), vm.toStringValue(first)).isNotEmpty,
      arity: 1,
    );
    vm.accessor(
      readOnlyProto,
      'size',
      (thisValue, _) => _names(_self(thisValue)).length,
    );
    for (final name in const ['entries', 'keys', 'values']) {
      vm.method(readOnlyProto, name, (thisValue, _) {
        final entries = _entries(_self(thisValue));
        final listed = switch (name) {
          'keys' => vm.newArray([
            for (final entry in entries.list)
              if (entry is JsArray) entry.list.first,
          ]),
          'values' => vm.newArray([
            for (final entry in entries.list)
              if (entry is JsArray) entry.list.last,
          ]),
          _ => entries,
        };
        return _call(listed, 'values', const []);
      });
    }
    readOnlyProto.put('@@iterator', readOnlyProto.lookup('entries'));
    vm.method(readOnlyProto, 'forEach', (thisValue, args) {
      final callback = argAt(args, 0);
      for (final entry in _entries(_self(thisValue)).list) {
        if (entry is! JsArray) continue;
        vm.call3(
          callback,
          argAt(args, 1),
          entry.list.last,
          entry.list.first,
          thisValue,
        );
      }
      return undefined;
    }, arity: 1);
    vm.method(proto, 'set', (thisValue, args) {
      final map = _self(thisValue);
      final property = vm.toStringValue(argAt(args, 0));
      final value = [
        for (final item in args.skip(1)) vm.toStringValue(item),
      ].join(' ');
      _call(map.declaration(), 'setProperty', [property, value]);
      return undefined;
    }, arity: 2);
    vm.method1(proto, 'delete', (thisValue, first) {
      final map = _self(thisValue);
      _call(map.declaration(), 'removeProperty', [vm.toStringValue(first)]);
      return undefined;
    }, arity: 1);
    vm.method(proto, 'clear', (thisValue, _) {
      vm.setProp(_self(thisValue).declaration(), 'cssText', '');
      return undefined;
    });
    readOnlyProto.put('@@toStringTag', 'StylePropertyMapReadOnly');
    proto.put('@@toStringTag', 'StylePropertyMap');
  }
}
