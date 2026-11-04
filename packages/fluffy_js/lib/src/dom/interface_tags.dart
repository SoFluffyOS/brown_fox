import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/window_named_properties.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `Symbol.toStringTag` on each interface prototype the DOM layer defines, and
/// `Window.prototype` under the global object, so `Object.prototype.toString`
/// names a host object's interface the way browsers do.
///
/// Libraries tell plain objects from host objects by that name: jQuery's
/// `isPlainObject` took `window` for a plain object and deep-copied it
/// without end.
final class InterfaceTags {
  InterfaceTags(this.ctx, this.eventTargetProto);

  final DomContext ctx;
  final JsObject eventTargetProto;

  Interpreter get vm => ctx.vm;

  static Set<String>? _builtins;

  /// The global names defined before the DOM layer, the language's own. They
  /// are the same in every script world, so they are listed once.
  static Set<String> namesOf(JsObject global) =>
      _builtins ??= global.rawKeys.toSet();

  /// Tags every constructor defined since [builtins] were the only globals.
  void install(Set<String> builtins) {
    _window();
    final global = vm.globalObject;
    for (final name in global.rawKeys.toList()) {
      if (!_isInterfaceName(name) || builtins.contains(name)) continue;
      final constructor = global.getOwn(name);
      if (constructor is! JsFunction) continue;
      final proto = constructor.getOwn('prototype');
      if (proto is! JsObject) continue;
      // Tags a waiting prototype once it is filled, so tagging makes none
      // of its methods.
      vm.afterFill(proto, () {
        if (proto.hasOwn('@@toStringTag')) return;
        // `Image` and `Option` share the prototype of the interface they
        // make.
        if (!identical(proto.getOwn('constructor'), constructor)) return;
        _tag(proto, name);
      });
    }
  }

  void _window() {
    final named = WindowNamedProperties(eventTargetProto, ctx);
    _tag(named, 'WindowProperties');
    final proto = JsObject(named)..hidesFromEnumeration = true;
    final constructor = vm.makeNative(
      'Window',
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      construct: (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    constructor.put('prototype', proto);
    constructor.nonEnumerable = prototypeHiddenKeys;
    proto.put('constructor', constructor);
    proto.nonEnumerable = constructorHiddenKeys;
    _tag(proto, 'Window');
    vm.globalObject
      ..put('Window', constructor)
      ..nonEnumerable = {...?vm.globalObject.nonEnumerable, 'Window'}
      ..proto = proto
      ..namedProperty = named.named;
  }

  void _tag(JsObject proto, String name) {
    proto
      ..put('@@toStringTag', name)
      ..nonEnumerable = {...?proto.nonEnumerable, '@@toStringTag'};
  }

  static bool _isInterfaceName(String name) {
    if (name.isEmpty) return false;
    final first = name.codeUnitAt(0);
    return first >= 0x41 && first <= 0x5a;
  }
}
