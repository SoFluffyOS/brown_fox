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

  String type;
  bool bubbles;
  bool cancelable;
  int target = DocumentArena.noNode;
  int currentTarget = DocumentArena.noNode;

  /// The node the event began at, before retargeting for each listener.
  int origin = DocumentArena.noNode;

  /// Whether the event leaves shadow trees on its way up.
  bool composed = false;

  /// The target when it is a script object rather than a document node.
  Object? targetObject;
  Object? currentTargetObject;
  var dispatching = false;

  /// One of [EventPhase] while the event is being delivered.
  var phase = EventPhase.none;

  /// Whether the running listener is passive, so it cannot cancel.
  var inPassiveListener = false;
  var defaultPrevented = false;
  var propagationStopped = false;
  var immediateStopped = false;
  final double timeStamp = DateTime.now().millisecondsSinceEpoch.toDouble();

  @override
  String get className => 'Event';
}

/// One registered listener of a node or of the window.
final class Listener {
  Listener(
    this.id,
    this.callback,
    this.type, {
    this.once = false,
    this.capture = false,
    this.passive = false,
  });

  final int id;
  final Object? callback;
  final String type;
  final bool once;
  final bool capture;
  final bool passive;

  /// Set when it is removed, so a listener that an earlier one removed
  /// during the same dispatch does not run.
  var removed = false;

  bool get isInline => id == ListenerRegistry.inlineAttributeId;
}

/// The phases of an event's trip through the tree.
abstract final class EventPhase {
  static const int none = 0;
  static const int capturing = 1;
  static const int atTarget = 2;
  static const int bubbling = 3;
}

/// Where listeners live: node listeners are ids in the arena; the functions
/// they call are here. Window listeners are kept by event name.
final class ListenerRegistry {
  ListenerRegistry(this.ctx);

  final DomContext ctx;

  /// Id arena entries use for `onclick="..."` attributes.
  static const int inlineAttributeId = -7;

  var _nextId = 1;
  final Map<int, Listener> _byId = {};
  final Map<String, List<Listener>> _window = {};
  final Map<(int, String), int> _handlerProperties = {};
  final Listener _inline = Listener(inlineAttributeId, null, '');

  /// How many capturing listeners exist, so a dispatch with none skips the
  /// capture walk.
  var captureCount = 0;

  /// Registers a listener; returns the existing one for the same callback and
  /// phase, as `addEventListener` ignores a duplicate.
  Listener? add(
    int node,
    String type,
    Object? callback, {
    bool once = false,
    bool capture = false,
    bool passive = false,
  }) {
    final atom = ctx.arena.atoms.intern(type);
    for (final id in ctx.arena.listenersOf(node, atom)) {
      final known = _byId[id];
      if (known != null &&
          identical(known.callback, callback) &&
          known.capture == capture) {
        return null;
      }
    }
    final listener = Listener(
      _nextId++,
      callback,
      type,
      once: once,
      capture: capture,
      passive: passive,
    );
    _byId[listener.id] = listener;
    if (capture) captureCount++;
    ctx.arena.addEventListener(node, atom, listener.id);
    return listener;
  }

  void remove(int node, String type, Object? callback, {bool capture = false}) {
    final atom = ctx.arena.atoms.intern(type);
    for (final id in List.of(ctx.arena.listenersOf(node, atom))) {
      final listener = _byId[id];
      if (listener == null ||
          !identical(listener.callback, callback) ||
          listener.capture != capture) {
        continue;
      }
      ctx.arena.removeEventListener(node, atom, id);
      _forget(listener);
      return;
    }
  }

  void _forget(Listener listener) {
    listener.removed = true;
    _consume(listener);
  }

  /// Drops a `once` listener that is about to run its only time.
  void _consume(Listener listener) {
    _byId.remove(listener.id);
    if (listener.capture) captureCount--;
  }

  Listener? addWindow(
    String type,
    Object? callback, {
    bool once = false,
    bool capture = false,
    bool passive = false,
  }) {
    final list = _window.putIfAbsent(type, () => []);
    final known = list.any(
      (listener) =>
          identical(listener.callback, callback) && listener.capture == capture,
    );
    if (known) return null;
    final listener = Listener(
      _nextId++,
      callback,
      type,
      once: once,
      capture: capture,
      passive: passive,
    );
    if (capture) captureCount++;
    list.add(listener);
    return listener;
  }

  void removeWindow(String type, Object? callback, {bool capture = false}) {
    final list = _window[type];
    if (list == null) return;
    for (final listener in List.of(list)) {
      if (!identical(listener.callback, callback) ||
          listener.capture != capture) {
        continue;
      }
      list.remove(listener);
      listener.removed = true;
      if (listener.capture) captureCount--;
    }
  }

  /// Takes [listener] out wherever it was registered, for an abort signal.
  void dropNodeListener(int node, Listener listener) {
    final atom = ctx.arena.atoms.intern(listener.type);
    ctx.arena.removeEventListener(node, atom, listener.id);
    if (!listener.removed) _forget(listener);
  }

  void dropWindowListener(Listener listener) {
    final list = _window[listener.type];
    if (list == null || !list.remove(listener)) return;
    listener.removed = true;
    if (listener.capture) captureCount--;
  }

  static bool _takesPhase(Listener listener, int phase) => switch (phase) {
    EventPhase.capturing => listener.capture,
    EventPhase.bubbling => !listener.capture,
    _ => true,
  };

  /// The listeners to run for [type] on [node] in [phase], in order,
  /// consuming `once` listeners. At the target the capturing ones go first.
  List<Listener> callbacksFor(int node, int typeAtom, int phase) {
    final result = <Listener>[];
    for (final id in List.of(ctx.arena.listenersOf(node, typeAtom))) {
      if (id == inlineAttributeId) {
        if (phase != EventPhase.capturing) result.add(_inline);
        continue;
      }
      final listener = _byId[id];
      if (listener == null || !_takesPhase(listener, phase)) continue;
      result.add(listener);
    }
    if (phase == EventPhase.atTarget) _capturingFirst(result);
    for (final listener in result) {
      if (!listener.once) continue;
      ctx.arena.removeEventListener(node, typeAtom, listener.id);
      _consume(listener);
    }
    return result;
  }

  List<Listener> windowCallbacks(String type, int phase) {
    final list = _window[type];
    if (list == null) return const [];
    final result = [
      for (final listener in list)
        if (_takesPhase(listener, phase)) listener,
    ];
    if (phase == EventPhase.atTarget) _capturingFirst(result);
    for (final listener in result) {
      if (!listener.once) continue;
      list.remove(listener);
      if (listener.capture) captureCount--;
    }
    return result;
  }

  void _capturingFirst(List<Listener> listeners) {
    final capturing = [
      for (final listener in listeners)
        if (listener.capture) listener,
    ];
    if (capturing.isEmpty) return;
    listeners
      ..removeWhere((listener) => listener.capture)
      ..insertAll(0, capturing);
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
      final old = _byId[previous];
      if (old != null) _forget(old);
    }
    if (callback is! JsFunction) return;
    final added = add(node, type, callback);
    if (added != null) _handlerProperties[key] = added.id;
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

  /// Dispatches an event whose target is the window: only window listeners
  /// see it.
  void Function(JsEvent event)? dispatchWindow;

  Interpreter get vm => ctx.vm;

  static const Map<String, Object?> _mouseDefaults = {
    'screenX': 0,
    'screenY': 0,
    'clientX': 0,
    'clientY': 0,
    'pageX': 0,
    'pageY': 0,
    'offsetX': 0,
    'offsetY': 0,
    'movementX': 0,
    'movementY': 0,
    'button': 0,
    'buttons': 0,
    'ctrlKey': false,
    'shiftKey': false,
    'altKey': false,
    'metaKey': false,
    'relatedTarget': null,
  };

  /// A `MouseEvent` of [type] with every property at its default, for the
  /// engine to fire itself. Not trusted, as a script's own `click()` is not.
  JsEvent makeMouseEvent(
    String type, {
    bool cancelable = true,
    int detail = 0,
  }) {
    final event = JsEvent(
      mouseProto,
      type,
      bubbles: true,
      cancelable: cancelable,
    )..composed = true;
    _mouseDefaults.forEach(event.put);
    event
      ..put('detail', detail)
      ..put('view', vm.globalObject);
    return event;
  }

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
    'auxclick',
    'beforeinput',
    'cancel',
    'canplay',
    'canplaythrough',
    'close',
    'compositionend',
    'compositionstart',
    'compositionupdate',
    'copy',
    'cut',
    'drag',
    'dragend',
    'dragenter',
    'dragleave',
    'dragover',
    'durationchange',
    'ended',
    'focusin',
    'focusout',
    'formdata',
    'fullscreenchange',
    'gotpointercapture',
    'invalid',
    'loadeddata',
    'loadedmetadata',
    'loadstart',
    'lostpointercapture',
    'paste',
    'pause',
    'play',
    'playing',
    'pointercancel',
    'pointerenter',
    'pointerleave',
    'pointerout',
    'pointerover',
    'progress',
    'ratechange',
    'readystatechange',
    'seeked',
    'seeking',
    'selectionchange',
    'selectstart',
    'slotchange',
    'stalled',
    'suspend',
    'timeupdate',
    'touchcancel',
    'transitioncancel',
    'transitionrun',
    'transitionstart',
    'animationcancel',
    'animationiteration',
    'animationstart',
    'volumechange',
    'waiting',
  ];

  void install() {
    eventProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    final uiProto = JsObject(eventProto)..hidesFromEnumeration = true;
    mouseProto = JsObject(uiProto)..hidesFromEnumeration = true;
    keyboardProto = JsObject(uiProto)..hidesFromEnumeration = true;
    final customProto = JsObject(eventProto)..hidesFromEnumeration = true;
    _eventMembers();
    _constructor('Event', eventProto);
    _constructor(
      'UIEvent',
      uiProto,
      defaults: const {'detail': 0, 'view': null},
    );
    _constructor(
      'MouseEvent',
      mouseProto,
      defaults: _mouseDefaults,
    );
    final pointerProto = JsObject(mouseProto)..hidesFromEnumeration = true;
    _constructor(
      'PointerEvent',
      pointerProto,
      defaults: const {
        'pointerId': 0,
        'width': 1,
        'height': 1,
        'pressure': 0,
        'tangentialPressure': 0,
        'tiltX': 0,
        'tiltY': 0,
        'twist': 0,
        'pointerType': '',
        'isPrimary': false,
      },
    );
    _constructor(
      'KeyboardEvent',
      keyboardProto,
      defaults: const {
        'key': '',
        'code': '',
        'location': 0,
        'repeat': false,
        'isComposing': false,
        'ctrlKey': false,
        'shiftKey': false,
        'altKey': false,
        'metaKey': false,
        'keyCode': 0,
        'charCode': 0,
        'which': 0,
      },
    );
    _constructor(
      'InputEvent',
      uiProto,
      defaults: const {'data': null, 'inputType': '', 'isComposing': false},
    );
    _constructor(
      'FocusEvent',
      uiProto,
      defaults: const {'relatedTarget': null},
    );
    _constructor('CustomEvent', customProto, defaults: const {'detail': null});
    final wheelProto = JsObject(mouseProto)..hidesFromEnumeration = true;
    _constructor(
      'WheelEvent',
      wheelProto,
      defaults: const {
        'deltaX': 0,
        'deltaY': 0,
        'deltaZ': 0,
        'deltaMode': 0,
      },
    );
    final dragProto = JsObject(mouseProto)..hidesFromEnumeration = true;
    _constructor(
      'DragEvent',
      dragProto,
      defaults: const {'dataTransfer': null},
    );
    final plain = <String, Map<String, Object?>>{
      'ErrorEvent': {
        'message': '',
        'filename': '',
        'lineno': 0,
        'colno': 0,
        'error': null,
      },
      'ProgressEvent': {'lengthComputable': false, 'loaded': 0, 'total': 0},
      'MessageEvent': {
        'data': null,
        'origin': '',
        'lastEventId': '',
        'source': null,
      },
      'IDBVersionChangeEvent': {'oldVersion': 0, 'newVersion': null},
      'HashChangeEvent': {'oldURL': '', 'newURL': ''},
      'PopStateEvent': {'state': null},
      'TransitionEvent': {
        'propertyName': '',
        'elapsedTime': 0,
        'pseudoElement': '',
      },
      'AnimationEvent': {
        'animationName': '',
        'elapsedTime': 0,
        'pseudoElement': '',
      },
      'ClipboardEvent': {'clipboardData': null},
      'BeforeUnloadEvent': {},
      'StorageEvent': {
        'key': null,
        'oldValue': null,
        'newValue': null,
        'url': '',
        'storageArea': null,
      },
      'SubmitEvent': {'submitter': null},
      'AnimationPlaybackEvent': {'currentTime': null, 'timelineTime': null},
      'MediaQueryListEvent': {'matches': false, 'media': ''},
      'PageTransitionEvent': {'persisted': false},
      'ToggleEvent': {'oldState': '', 'newState': ''},
      'FormDataEvent': {'formData': null},
      'CloseEvent': {'wasClean': false, 'code': 0, 'reason': ''},
      'PromiseRejectionEvent': {'promise': null, 'reason': null},
      'SecurityPolicyViolationEvent': {
        'blockedURI': '',
        'violatedDirective': '',
      },
    };
    for (final entry in plain.entries) {
      _constructor(
        entry.key,
        JsObject(eventProto)..hidesFromEnumeration = true,
        defaults: entry.value,
      );
    }
    for (final name in const ['CompositionEvent', 'TouchEvent']) {
      _constructor(
        name,
        JsObject(uiProto)..hidesFromEnumeration = true,
        defaults: switch (name) {
          'CompositionEvent' => const {'data': ''},
          _ => const {
            'ctrlKey': false,
            'shiftKey': false,
            'altKey': false,
            'metaKey': false,
          },
        },
      );
    }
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
    Object? targetOf(JsEvent event) =>
        event.targetObject ?? ctx.wrap(event.target);
    vm.accessor(
      eventProto,
      'target',
      (thisValue, _) => targetOf(self(thisValue)),
    );
    vm.accessor(
      eventProto,
      'srcElement',
      (thisValue, _) => targetOf(self(thisValue)),
    );
    vm.accessor(eventProto, 'currentTarget', (thisValue, _) {
      final event = self(thisValue);
      return event.currentTargetObject ?? ctx.wrap(event.currentTarget);
    });
    vm.accessor(
      eventProto,
      'returnValue',
      (thisValue, _) => !self(thisValue).defaultPrevented,
      (thisValue, args) {
        if (!vm.toBoolean(argAt(args, 0))) {
          self(thisValue).defaultPrevented = true;
        }
        return undefined;
      },
    );
    vm.accessor(
      eventProto,
      'cancelBubble',
      (thisValue, _) => self(thisValue).propagationStopped,
      (thisValue, args) {
        if (vm.toBoolean(argAt(args, 0))) {
          self(thisValue).propagationStopped = true;
        }
        return undefined;
      },
    );
    vm.method(eventProto, 'initEvent', (thisValue, args) {
      final event = self(thisValue);
      if (event.dispatching) return undefined;
      event
        ..type = vm.toStringValue(argAt(args, 0))
        ..bubbles = vm.toBoolean(argAt(args, 1))
        ..cancelable = vm.toBoolean(argAt(args, 2))
        ..defaultPrevented = false
        ..propagationStopped = false
        ..immediateStopped = false;
      return undefined;
    }, arity: 3);
    vm.method(eventProto, 'initCustomEvent', (thisValue, args) {
      final event = self(thisValue);
      event
        ..type = vm.toStringValue(argAt(args, 0))
        ..bubbles = vm.toBoolean(argAt(args, 1))
        ..cancelable = vm.toBoolean(argAt(args, 2));
      event.put('detail', argAt(args, 3));
      return undefined;
    }, arity: 4);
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
      'composed',
      (thisValue, _) => self(thisValue).composed,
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
    vm.accessor(eventProto, 'eventPhase', (thisValue, _) {
      final event = self(thisValue);
      if (!event.dispatching) return EventPhase.none;
      if (event.targetObject != null) return EventPhase.atTarget;
      return event.phase;
    });
    vm.method(eventProto, 'preventDefault', (thisValue, _) {
      final event = self(thisValue);
      final canCancel =
          event.cancelable || event.lookup('\u0000trusted') == true;
      if (canCancel && !event.inPassiveListener) event.defaultPrevented = true;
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

  void _constructor(
    String name,
    JsObject proto, {
    Map<String, Object?> defaults = const {},
  }) {
    JsEvent build(List<Object?> args, JsObject target) {
      final type = vm.toStringValue(argAt(args, 0));
      final init = argAt(args, 1);
      var bubbles = false;
      var cancelable = false;
      var composed = false;
      if (init is JsObject) {
        bubbles = vm.toBoolean(vm.getProp(init, 'bubbles'));
        cancelable = vm.toBoolean(vm.getProp(init, 'cancelable'));
        composed = vm.toBoolean(vm.getProp(init, 'composed'));
      }
      final event = JsEvent(
        vm.prototypeFor(target, proto),
        type,
        bubbles: bubbles,
        cancelable: cancelable,
      )..composed = composed;
      defaults.forEach(event.put);
      if (init is JsObject) {
        for (final key in init.ownKeys()) {
          if (key == 'bubbles' || key == 'cancelable' || key == 'composed') {
            continue;
          }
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
    constructor
      ..put('NONE', 0)
      ..put('CAPTURING_PHASE', 1)
      ..put('AT_TARGET', 2)
      ..put('BUBBLING_PHASE', 3);
    proto
      ..put('NONE', 0)
      ..put('CAPTURING_PHASE', 1)
      ..put('AT_TARGET', 2)
      ..put('BUBBLING_PHASE', 3);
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
      final options = _ListenerOptions.read(vm, argAt(args, 2));
      final signal = options.signal;
      if (signal != null && vm.toBoolean(vm.getProp(signal, 'aborted'))) {
        return undefined;
      }
      final node = self(thisValue);
      final passive = switch (options.passive) {
        final bool given => given,
        null => _passiveByDefault(type, node, isWindow),
      };
      final listener = switch (isWindow) {
        true => registry.addWindow(
          type,
          callback,
          once: options.once,
          capture: options.capture,
          passive: passive,
        ),
        false => registry.add(
          node,
          type,
          callback,
          once: options.once,
          capture: options.capture,
          passive: passive,
        ),
      };
      if (listener != null && signal != null) {
        final add = vm.getProp(signal, 'addEventListener');
        if (add is JsFunction) {
          final drop = vm.makeNative('', (_, _) {
            switch (isWindow) {
              case true:
                registry.dropWindowListener(listener);
              case false:
                registry.dropNodeListener(node, listener);
            }
            return undefined;
          });
          vm.call2(add, signal, 'abort', drop);
        }
      }
      return undefined;
    }, arity: 2);
    vm.method(proto, 'removeEventListener', (thisValue, args) {
      final type = vm.toStringValue(argAt(args, 0));
      final capture = _ListenerOptions.read(vm, argAt(args, 2)).capture;
      switch (isWindow) {
        case true:
          registry.removeWindow(type, argAt(args, 1), capture: capture);
        case false:
          registry.remove(
            self(thisValue),
            type,
            argAt(args, 1),
            capture: capture,
          );
      }
      return undefined;
    }, arity: 2);
    vm.method1(proto, 'dispatchEvent', (thisValue, first) {
      final event = first;
      if (event is! JsEvent) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'dispatchEvent': parameter 1 is not of type 'Event'.",
        );
      }
      if (event.dispatching) {
        vm.throwError(
          'InvalidStateError',
          "Failed to execute 'dispatchEvent' on 'EventTarget': The event is already being dispatched.",
        );
      }
      event
        ..target = self(thisValue)
        ..currentTarget = self(thisValue)
        ..defaultPrevented = false
        ..propagationStopped = false
        ..immediateStopped = false;
      if (isWindow) {
        event
          ..targetObject = vm.globalObject
          ..currentTargetObject = vm.globalObject;
        dispatchWindow?.call(event);
        event.currentTargetObject = null;
      } else {
        dispatchSynthetic?.call(event, self(thisValue));
      }
      return !event.defaultPrevented;
    }, arity: 1);
  }
}

/// Chrome treats wheel and touch listeners on the window, the document and
/// the body as passive unless they say otherwise.
bool _passiveByDefault(String type, int node, bool isWindow) {
  const scrollBlocking = {'touchstart', 'touchmove', 'wheel', 'mousewheel'};
  if (!scrollBlocking.contains(type)) return false;
  return isWindow || node == 0;
}

/// The third argument of `addEventListener`: a boolean for capture, or a
/// dictionary.
final class _ListenerOptions {
  const _ListenerOptions({
    this.capture = false,
    this.once = false,
    this.passive,
    this.signal,
  });

  final bool capture;
  final bool once;
  final bool? passive;
  final JsObject? signal;

  static _ListenerOptions read(Interpreter vm, Object? value) {
    switch (value) {
      case final bool flag:
        return _ListenerOptions(capture: flag);
      case final JsObject object:
        final passive = vm.getProp(object, 'passive');
        final signal = vm.getProp(object, 'signal');
        return _ListenerOptions(
          capture: vm.toBoolean(vm.getProp(object, 'capture')),
          once: vm.toBoolean(vm.getProp(object, 'once')),
          passive: switch (passive) {
            undefined => null,
            _ => vm.toBoolean(passive),
          },
          signal: switch (signal) {
            final JsObject found => found,
            _ => null,
          },
        );
      case undefined || null:
        return const _ListenerOptions();
      default:
        return _ListenerOptions(capture: vm.toBoolean(value));
    }
  }
}
