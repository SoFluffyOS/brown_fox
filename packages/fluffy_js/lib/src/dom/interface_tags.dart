import 'package:fluffy_js/src/dom/dom_context.dart';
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

  /// The global names defined before the DOM layer, the language's own.
  static Set<String> namesOf(JsObject global) => {
    ...global.ownKeys(),
    ...?global.nonEnumerable,
  };

  /// Tags every constructor defined since [builtins] were the only globals.
  void install(Set<String> builtins) {
    _window();
    final global = vm.globalObject;
    for (final name in namesOf(global)) {
      if (builtins.contains(name) || !_isInterfaceName(name)) continue;
      final constructor = global.getOwn(name);
      if (constructor is! JsFunction) continue;
      final proto = constructor.getOwn('prototype');
      if (proto is! JsObject || proto.hasOwn('@@toStringTag')) continue;
      // `Image` and `Option` share the prototype of the interface they make.
      if (!identical(proto.getOwn('constructor'), constructor)) continue;
      _tag(proto, name);
    }
  }

  void _window() {
    final proto = JsObject(eventTargetProto)..hidesFromEnumeration = true;
    final constructor = vm.makeNative(
      'Window',
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      construct: (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    constructor.put('prototype', proto);
    constructor.nonEnumerable = {'prototype'};
    proto.put('constructor', constructor);
    proto.nonEnumerable = {'constructor'};
    _tag(proto, 'Window');
    vm.globalObject
      ..put('Window', constructor)
      ..nonEnumerable = {...?vm.globalObject.nonEnumerable, 'Window'}
      ..proto = proto;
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
