import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/intl/locale.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Shared plumbing of the `Intl` services: locale lists, option objects and
/// constructors that work with and without `new`.
final class IntlSupport {
  IntlSupport(this.vm, this.intl);

  final Interpreter vm;
  final JsObject intl;

  /// Locales the caller asked for, canonicalized, in order.
  List<String> requested(Object? locales) {
    if (identical(locales, undefined)) return const [];
    final raw = switch (locales) {
      final String text => [text],
      final JsArray array => [
        for (final item in array.list) item,
      ],
      final JsObject object when object is JsLocale => [object.tag],
      null => vm.throwError(
        'TypeError',
        'Cannot convert undefined or null to object',
      ),
      final JsObject object => vm.listFrom(object),
      _ => const <Object?>[],
    };
    final out = <String>[];
    for (final item in raw) {
      final tag = switch (item) {
        final JsLocale locale => locale.tag,
        final String text => text,
        final JsObject _ => vm.toStringValue(item),
        _ => vm.throwError(
          'TypeError',
          'Incorrect locale information provided',
        ),
      };
      final canonical = Locales.canonical(tag);
      if (canonical == null) {
        vm.throwError('RangeError', 'Incorrect locale information provided');
      }
      if (!out.contains(canonical)) out.add(canonical);
    }
    return out;
  }

  /// The locale a service will use for [locales].
  String locale(Object? locales) {
    for (final tag in requested(locales)) {
      if (Locales.isSupported(tag)) return Locales.base(tag);
    }
    return 'en-US';
  }

  /// The `-u-` extension value for [key] in [locales]' first tag, if any.
  String? extension(Object? locales, String key) {
    final list = requested(locales);
    if (list.isEmpty) return null;
    final parts = list.first.split('-');
    final start = parts.indexOf('u');
    if (start < 0) return null;
    for (var index = start + 1; index < parts.length - 1; index++) {
      if (parts[index] == key) return parts[index + 1];
    }
    return null;
  }

  JsObject? options(Object? value) {
    if (identical(value, undefined)) return null;
    if (value == null) {
      vm.throwError('TypeError', 'Cannot convert undefined or null to object');
    }
    if (value is JsObject) return value;
    return null;
  }

  Object? _get(JsObject? options, String name) {
    if (options == null) return undefined;
    return vm.getProp(options, name);
  }

  String? string(
    JsObject? options,
    String name,
    List<String> allowed,
    String service,
  ) {
    final value = _get(options, name);
    if (identical(value, undefined)) return null;
    final text = vm.toStringValue(value);
    if (allowed.isNotEmpty && !allowed.contains(text)) {
      vm.throwError(
        'RangeError',
        'Value $text out of range for Intl.$service options property $name',
      );
    }
    return text;
  }

  bool? boolean(JsObject? options, String name) {
    final value = _get(options, name);
    if (identical(value, undefined)) return null;
    return vm.toBoolean(value);
  }

  int? number(
    JsObject? options,
    String name,
    int minimum,
    int maximum, {
    String? fallbackName,
  }) {
    final value = _get(options, name);
    if (identical(value, undefined)) return null;
    final parsed = vm.toNumber(value);
    if (parsed.isNaN || parsed < minimum || parsed > maximum) {
      vm.throwError('RangeError', '$name value is out of range.');
    }
    return parsed.floor();
  }

  Object? raw(JsObject? options, String name) => _get(options, name);

  /// A constructor on `Intl` that also works as a plain call.
  NativeFunction constructor(
    String name,
    JsObject proto,
    Object? Function(List<Object?> args, JsObject target) build, {
    int arity = 0,
    bool callable = true,
  }) {
    final function = vm.makeNative(
      name,
      (_, args) => switch (callable) {
        true => build(args, proto),
        false => vm.throwError(
          'TypeError',
          "Constructor Intl.$name requires 'new'",
        ),
      },
      arity: arity,
      construct: (args, target) => build(args, target),
    );
    function.put('prototype', proto);
    function.nonEnumerable = prototypeHiddenKeys;
    proto.put('constructor', function);
    proto.put('@@toStringTag', 'Intl.$name');
    proto.nonEnumerable = {
      ...?proto.nonEnumerable,
      'constructor',
      '@@toStringTag',
    };
    intl.put(name, function);
    intl.nonEnumerable = {...?intl.nonEnumerable, name};
    vm.method(function, 'supportedLocalesOf', (_, args) {
      final tags = requested(argAt(args, 0));
      return vm.newArray([
        for (final tag in tags)
          if (Locales.isSupported(tag)) tag,
      ]);
    }, arity: 1);
    function.nonEnumerable = {...?function.nonEnumerable, 'supportedLocalesOf'};
    return function;
  }

  JsObject newProto() => JsObject(vm.objectProto)..hidesFromEnumeration = true;

  /// An object `{type, value}` for `formatToParts`.
  JsObject partObject(String type, String value) {
    final part = vm.newObject()
      ..put('type', type)
      ..put('value', value);
    return part;
  }

  /// A bound function property such as `format`, created once per object.
  void boundGetter(
    JsObject proto,
    String name,
    Expando<JsFunction> cache,
    Object? Function(JsObject self, List<Object?> args) body, {
    int arity = 1,
  }) {
    vm.accessor(proto, name, (thisValue, _) {
      final self = thisValue;
      if (self is! JsObject) {
        vm.throwError(
          'TypeError',
          'Method get $name called on incompatible receiver',
        );
      }
      return cache[self] ??= vm.makeNative(
        '',
        (_, args) => body(self, args),
        arity: arity,
      );
    });
  }
}

/// `Intl.Locale`, which the support code needs to read tags back from.
final class JsLocale extends JsObject {
  JsLocale(super.proto, this.tag);

  final String tag;

  @override
  String get className => 'Intl.Locale';
}
