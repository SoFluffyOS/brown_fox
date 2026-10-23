import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A script-visible event object.
final class JsEvent extends JsObject {
  JsEvent(
    super.proto,
    this.type, {
    this.bubbles = false,
    this.cancelable = false,
  });

  final String type;
  final bool bubbles;
  final bool cancelable;
  int target = DocumentArena.noNode;
  int currentTarget = DocumentArena.noNode;
  var defaultPrevented = false;
  var propagationStopped = false;
  var immediateStopped = false;
  final double timeStamp = DateTime.now().millisecondsSinceEpoch.toDouble();

  @override
  String get className => 'Event';
}

final class _Listener {
  _Listener(this.id, this.callback, this.once, this.type);

  final int id;
  final Object? callback;
  final bool once;
  final String type;
}

/// Where listeners live: node listeners are ids in the arena; the functions
/// they call are here. Window listeners are kept by event name.
final class ListenerRegistry {
  ListenerRegistry(this.ctx);

  final DomContext ctx;

  /// Id arena entries use for `onclick="..."` attributes.
  static const int inlineAttributeId = -7;

  var _nextId = 1;
  final Map<int, _Listener> _byId = {};
  final Map<String, List<_Listener>> _window = {};
  final Map<(int, String), int> _handlerProperties = {};

  int add(int node, String type, Object? callback, {bool once = false}) {
    final atom = ctx.arena.atoms.intern(type);
    for (final id in ctx.arena.listenersOf(node, atom)) {
      if (identical(_byId[id]?.callback, callback)) return id;
    }
    final id = _nextId++;
    _byId[id] = _Listener(id, callback, once, type);
    ctx.arena.addEventListener(node, atom, id);
    return id;
  }

  void remove(int node, String type, Object? callback) {
    final atom = ctx.arena.atoms.intern(type);
    for (final id in List.of(ctx.arena.listenersOf(node, atom))) {
      if (!identical(_byId[id]?.callback, callback)) continue;
      ctx.arena.removeEventListener(node, atom, id);
      _byId.remove(id);
      return;
    }
  }

  void addWindow(String type, Object? callback, {bool once = false}) {
    final list = _window.putIfAbsent(type, () => []);
    if (list.any((listener) => identical(listener.callback, callback))) return;
    list.add(_Listener(_nextId++, callback, once, type));
  }

  void removeWindow(String type, Object? callback) {
    _window[type]?.removeWhere(
      (listener) => identical(listener.callback, callback),
    );
  }

  /// The callbacks to run for [type] on [node], consuming `once` listeners.
  List<(Object?, bool)> callbacksFor(int node, int typeAtom) {
    final result = <(Object?, bool)>[];
    for (final id in List.of(ctx.arena.listenersOf(node, typeAtom))) {
      if (id == inlineAttributeId) {
        result.add((null, true));
        continue;
      }
      final listener = _byId[id];
      if (listener == null) continue;
      result.add((listener.callback, false));
      if (listener.once) {
        ctx.arena.removeEventListener(node, typeAtom, id);
        _byId.remove(id);
      }
    }
    return result;
  }

  List<Object?> windowCallbacks(String type) {
    final list = _window[type];
    if (list == null) return const [];
    final result = <Object?>[];
    for (final listener in List.of(list)) {
      result.add(listener.callback);
      if (listener.once) list.remove(listener);
    }
    return result;
  }

  /// Sets the `on<type>` handler property of [node].
  void setHandlerProperty(int node, String type, Object? callback) {
    final key = (node, type);
    final previous = _handlerProperties.remove(key);
    if (previous != null) {
      ctx.arena.removeEventListener(
        node,
        ctx.arena.atoms.intern(type),
        previous,
      );
      _byId.remove(previous);
    }
    if (callback is! JsFunction) return;
    _handlerProperties[key] = add(node, type, callback);
  }

  Object? handlerProperty(int node, String type) {
    final id = _handlerProperties[(node, type)];
    if (id == null) return null;
    return _byId[id]?.callback;
  }
}

/// Installs `Event` and its subclasses, `addEventListener` and friends.
final class EventApi {
  EventApi(this.ctx, this.registry);

  final DomContext ctx;
  final ListenerRegistry registry;

  late final JsObject eventProto;
  late final JsObject mouseProto;
  late final JsObject keyboardProto;

  /// Dispatches a synthetic event along its bubbling path.
  void Function(JsEvent event, int target)? dispatchSynthetic;

  Interpreter get vm => ctx.vm;

  static const List<String> _handlerNames = [
    'click',
    'dblclick',
    'mousedown',
    'mouseup',
    'mousemove',
    'mouseover',
    'mouseout',
    'mouseenter',
    'mouseleave',
    'keydown',
    'keyup',
    'keypress',
    'input',
    'change',
    'submit',
    'focus',
    'blur',
    'load',
    'error',
    'scroll',
    'resize',
    'contextmenu',
    'wheel',
    'touchstart',
    'touchend',
    'touchmove',
    'dragstart',
    'drop',
    'pointerdown',
    'pointerup',
    'pointermove',
    'select',
    'reset',
    'animationend',
    'transitionend',
    'toggle',
  ];

  void install() {
    eventProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    final uiProto = JsObject(eventProto)..hidesFromEnumeration = true;
    mouseProto = JsObject(uiProto)..hidesFromEnumeration = true;
    keyboardProto = JsObject(uiProto)..hidesFromEnumeration = true;
    final customProto = JsObject(eventProto)..hidesFromEnumeration = true;
    _eventMembers();
    _constructor('Event', eventProto);
    _constructor('UIEvent', uiProto);
    _constructor('MouseEvent', mouseProto);
    _constructor('PointerEvent', mouseProto);
    _constructor('KeyboardEvent', keyboardProto);
    _constructor('InputEvent', uiProto);
    _constructor('FocusEvent', uiProto);
    _constructor('CustomEvent', customProto);
    for (final proto in [ctx.elementProto, ctx.documentProto]) {
      _targetMethods(proto);
    }
    _targetMethods(vm.globalObject, isWindow: true);
    for (final name in _handlerNames) {
      vm.accessor(
        ctx.documentProto,
        'on$name',
        (_, _) => registry.handlerProperty(0, name),
        (_, args) {
          registry.setHandlerProperty(0, name, argAt(args, 0));
          return undefined;
        },
      );
      vm.accessor(
        ctx.elementProto,
        'on$name',
        (thisValue, _) => registry.handlerProperty(ctx.unwrap(thisValue), name),
        (thisValue, args) {
          registry.setHandlerProperty(
            ctx.unwrap(thisValue),
            name,
            argAt(args, 0),
          );
          return undefined;
        },
      );
    }
    ctx.createEvent = (type) => JsEvent(eventProto, '');
  }

  void _eventMembers() {
    JsEvent self(Object? value) {
      if (value is JsEvent) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.accessor(eventProto, 'type', (thisValue, _) => self(thisValue).type);
    vm.accessor(
      eventProto,
      'target',
      (thisValue, _) => ctx.wrap(self(thisValue).target),
    );
    vm.accessor(
      eventProto,
      'srcElement',
      (thisValue, _) => ctx.wrap(self(thisValue).target),
    );
    vm.accessor(
      eventProto,
      'currentTarget',
      (thisValue, _) => ctx.wrap(self(thisValue).currentTarget),
    );
    vm.accessor(
      eventProto,
      'defaultPrevented',
      (thisValue, _) => self(thisValue).defaultPrevented,
    );
    vm.accessor(
      eventProto,
      'bubbles',
      (thisValue, _) => self(thisValue).bubbles,
    );
    vm.accessor(
      eventProto,
      'cancelable',
      (thisValue, _) => self(thisValue).cancelable,
    );
    vm.accessor(
      eventProto,
      'timeStamp',
      (thisValue, _) => self(thisValue).timeStamp,
    );
    vm.accessor(
      eventProto,
      'isTrusted',
      (thisValue, _) => self(thisValue).lookup('\u0000trusted') == true,
    );
    vm.accessor(eventProto, 'eventPhase', (_, _) => 2);
    vm.method(eventProto, 'preventDefault', (thisValue, _) {
      final event = self(thisValue);
      if (event.cancelable || event.lookup('\u0000trusted') == true) {
        event.defaultPrevented = true;
      }
      return undefined;
    });
    vm.method(eventProto, 'stopPropagation', (thisValue, _) {
      self(thisValue).propagationStopped = true;
      return undefined;
    });
    vm.method(eventProto, 'stopImmediatePropagation', (thisValue, _) {
      self(thisValue)
        ..propagationStopped = true
        ..immediateStopped = true;
      return undefined;
    });
    vm.method(eventProto, 'composedPath', (thisValue, _) {
      final path = <Object?>[];
      var cursor = self(thisValue).target;
      while (cursor != DocumentArena.noNode) {
        path.add(ctx.wrap(cursor));
        cursor = ctx.arena.parentIdx[cursor];
      }
      path.add(vm.globalObject);
      return vm.newArray(path);
    });
  }

  void _constructor(String name, JsObject proto) {
    JsEvent build(List<Object?> args, JsObject target) {
      final type = vm.toStringValue(argAt(args, 0));
      final init = argAt(args, 1);
      var bubbles = false;
      var cancelable = false;
      if (init is JsObject) {
        bubbles = vm.toBoolean(vm.getProp(init, 'bubbles'));
        cancelable = vm.toBoolean(vm.getProp(init, 'cancelable'));
      }
      final event = JsEvent(
        vm.prototypeFor(target, proto),
        type,
        bubbles: bubbles,
        cancelable: cancelable,
      );
      if (init is JsObject) {
        for (final key in init.ownKeys()) {
          if (key == 'bubbles' || key == 'cancelable') continue;
          event.put(key, vm.getProp(init, key));
        }
      }
      return event;
    }

    late final NativeFunction constructor;
    constructor = vm.defineConstructor(
      name,
      proto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct '$name': Please use the 'new' operator.",
      ),
      build,
      arity: 1,
    );
    constructor.put('NONE', 0);
  }

  void _targetMethods(JsObject proto, {bool isWindow = false}) {
    int self(Object? value) => switch (isWindow) {
      true => 0,
      false => ctx.unwrap(value),
    };
    vm.method(proto, 'addEventListener', (thisValue, args) {
      final type = vm.toStringValue(argAt(args, 0));
      final callback = argAt(args, 1);
      if (callback is! JsFunction && callback is! JsObject) return undefined;
      final options = argAt(args, 2);
      final once =
          options is JsObject && vm.toBoolean(vm.getProp(options, 'once'));
      switch (isWindow) {
        case true:
          registry.addWindow(type, callback, once: once);
        case false:
          registry.add(self(thisValue), type, callback, once: once);
      }
      return undefined;
    }, arity: 2);
    vm.method(proto, 'removeEventListener', (thisValue, args) {
      final type = vm.toStringValue(argAt(args, 0));
      switch (isWindow) {
        case true:
          registry.removeWindow(type, argAt(args, 1));
        case false:
          registry.remove(self(thisValue), type, argAt(args, 1));
      }
      return undefined;
    }, arity: 2);
    vm.method(proto, 'dispatchEvent', (thisValue, args) {
      final event = argAt(args, 0);
      if (event is! JsEvent) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'dispatchEvent': parameter 1 is not of type 'Event'.",
        );
      }
      event
        ..target = self(thisValue)
        ..currentTarget = self(thisValue)
        ..defaultPrevented = false
        ..propagationStopped = false
        ..immediateStopped = false;
      dispatchSynthetic?.call(event, self(thisValue));
      return !event.defaultPrevented;
    }, arity: 1);
  }
}
