import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/touch_api.dart';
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

  /// The lists and modifier keys of a touch event.
  JsObject? touches;
  JsObject? targetTouches;
  JsObject? changedTouches;
  int touchModifiers = 0;
  var defaultPrevented = false;
  var propagationStopped = false;
  var immediateStopped = false;

  /// When the event was made, on the clock `performance.now()` reads.
  double timeStamp = 0;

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
    this.isHandler = false,
  });

  final int id;

  /// Whether it is an `on<type>` handler, whose `false` result cancels the
  /// event.
  final bool isHandler;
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
    bool handler = false,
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
      isHandler: handler,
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
    bool handler = false,
  }) {
    ctx.arena.pointers.noteListener(type);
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
      isHandler: handler,
    );
    if (capture) captureCount++;
    list.add(listener);
    return listener;
  }

  /// Whether a window listener for [type] is registered, by
  /// `addEventListener` or an `on<type>` property.
  bool hasWindowListeners(String type) => _window[type]?.isNotEmpty ?? false;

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

  static const _scrollBlocking = {
    'touchstart',
    'touchmove',
    'wheel',
    'mousewheel',
  };

  /// Chrome treats wheel and touch listeners on the window, the document,
  /// the root element and the body as passive unless they say otherwise.
  bool passiveByDefault(String type, int node, bool isWindow) {
    if (!_scrollBlocking.contains(type)) return false;
    if (isWindow || node == 0) return true;
    final root = ctx.documentElement();
    return node == root || node == ctx.body();
  }

  /// Whether [listener] cannot cancel [type] at [node]: an attribute
  /// handler follows the same default as a listener added by script.
  bool isPassive(Listener listener, String type, int node) {
    if (listener.passive) return true;
    if (!listener.isInline) return false;
    return passiveByDefault(type, node, false);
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
    final added = add(
      node,
      type,
      callback,
      handler: true,
      passive: passiveByDefault(type, node, false),
    );
    if (added != null) _handlerProperties[key] = added.id;
  }

  /// Compiles the `on<type>` attribute of a node, set by the runtime.
  JsFunction? Function(int node, String type)? compileAttribute;

  /// The `on<type>` property: the handler script set, else the function
  /// the attribute compiles to.
  Object? handlerProperty(int node, String type) {
    final id = _handlerProperties[(node, type)];
    if (id == null) return compileAttribute?.call(node, type);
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
  late final JsObject pointerProto;
  late final JsObject touchProto;
  late final TouchApi touchApi;
  late final JsObject keyboardProto;
  late final JsObject inputProto;
  late final JsObject compositionProto;
  late final JsObject focusProto;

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
    final event = stamp(
      JsEvent(mouseProto, type, bubbles: true, cancelable: cancelable)
        ..composed = true,
    );
    _mouseDefaults.forEach(event.put);
    event
      ..put('detail', detail)
      ..put('view', vm.globalObject);
    _deriveMouse(event, null);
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
    'pointerrawupdate',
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
    const ui = {'detail': 0, 'view': null, 'which': 0};
    _constructor('UIEvent', uiProto, defaults: ui);
    const mouse = {...ui, ..._mouseDefaults};
    _constructor(
      'MouseEvent',
      mouseProto,
      defaults: mouse,
      derive: _deriveMouse,
    );
    pointerProto = JsObject(mouseProto)..hidesFromEnumeration = true;
    _constructor(
      'PointerEvent',
      pointerProto,
      defaults: const {
        ...mouse,
        'pointerId': 0,
        'width': 1,
        'height': 1,
        'pressure': 0,
        'tangentialPressure': 0,
        'tiltX': 0,
        'tiltY': 0,
        'twist': 0,
        'altitudeAngle': 1.5707963267948966,
        'azimuthAngle': 0,
        'pointerType': '',
        'isPrimary': false,
        'persistentDeviceId': 0,
      },
      derive: _derivePointer,
    );
    _constructor(
      'KeyboardEvent',
      keyboardProto,
      defaults: const {
        ...ui,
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
      },
      derive: _deriveKeyboard,
      constants: const {
        'DOM_KEY_LOCATION_STANDARD': 0,
        'DOM_KEY_LOCATION_LEFT': 1,
        'DOM_KEY_LOCATION_RIGHT': 2,
        'DOM_KEY_LOCATION_NUMPAD': 3,
      },
    );
    for (final proto in [mouseProto, keyboardProto]) {
      vm.method1(proto, 'getModifierState', (thisValue, first) {
        final property = switch (vm.toStringValue(first)) {
          'Shift' => 'shiftKey',
          'Control' => 'ctrlKey',
          'Alt' => 'altKey',
          'Meta' => 'metaKey',
          _ => null,
        };
        if (property == null || thisValue is! JsObject) return false;
        return vm.toBoolean(vm.getProp(thisValue, property));
      }, arity: 1);
    }
    inputProto = JsObject(uiProto)..hidesFromEnumeration = true;
    _constructor(
      'InputEvent',
      inputProto,
      defaults: const {
        ...ui,
        'data': null,
        'inputType': '',
        'isComposing': false,
        'dataTransfer': null,
      },
    );
    vm.method(inputProto, 'getTargetRanges', (_, _) => vm.newArray());
    focusProto = JsObject(uiProto)..hidesFromEnumeration = true;
    _constructor(
      'FocusEvent',
      focusProto,
      defaults: const {...ui, 'relatedTarget': null},
    );
    _constructor('CustomEvent', customProto, defaults: const {'detail': null});
    final wheelProto = JsObject(mouseProto)..hidesFromEnumeration = true;
    _constructor(
      'WheelEvent',
      wheelProto,
      defaults: const {
        ...mouse,
        'deltaX': 0,
        'deltaY': 0,
        'deltaZ': 0,
        'deltaMode': 0,
      },
      derive: _deriveMouse,
      constants: const {
        'DOM_DELTA_PIXEL': 0,
        'DOM_DELTA_LINE': 1,
        'DOM_DELTA_PAGE': 2,
      },
    );
    final dragProto = JsObject(mouseProto)..hidesFromEnumeration = true;
    _constructor(
      'DragEvent',
      dragProto,
      defaults: const {...mouse, 'dataTransfer': null},
      derive: _deriveMouse,
    );
    final plain = <String, Map<String, Object?>>{
      'ErrorEvent': {
        'message': '',
        'filename': '',
        'lineno': 0,
        'colno': 0,
        'error': null,
      },
      'CommandEvent': {'command': '', 'source': null},
      'ProgressEvent': {'lengthComputable': false, 'loaded': 0, 'total': 0},
      'FontFaceSetLoadEvent': {'fontfaces': vm.newArray},
      'MessageEvent': {
        'data': null,
        'origin': '',
        'lastEventId': '',
        'source': null,
        'ports': vm.newArray,
      },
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
      'ToggleEvent': {'oldState': '', 'newState': '', 'source': null},
      'FormDataEvent': {'formData': null},
      'PromiseRejectionEvent': {'promise': null, 'reason': null},
      'SecurityPolicyViolationEvent': {
        'documentURI': '',
        'referrer': '',
        'blockedURI': '',
        'violatedDirective': '',
        'effectiveDirective': '',
        'originalPolicy': '',
        'disposition': 'enforce',
        'sourceFile': '',
        'statusCode': 0,
        'lineNumber': 0,
        'columnNumber': 0,
        'sample': '',
      },
    };
    for (final entry in plain.entries) {
      _constructor(
        entry.key,
        JsObject(eventProto)..hidesFromEnumeration = true,
        defaults: entry.value,
        derive: switch (entry.key) {
          'CommandEvent' => _deriveCommand,
          _ => null,
        },
      );
    }
    compositionProto = JsObject(uiProto)..hidesFromEnumeration = true;
    _constructor(
      'CompositionEvent',
      compositionProto,
      defaults: const {...ui, 'data': ''},
    );
    touchProto = JsObject(uiProto)..hidesFromEnumeration = true;
    touchApi = TouchApi(ctx)..install();
    _constructor(
      'TouchEvent',
      touchProto,
      defaults: ui,
      derive: _deriveTouch,
      skip: _touchInitKeys,
    );
    _touchMembers();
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
    ctx.createEvent = _createEvent;
    _legacyInitializers();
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

  /// Defines the event class [name]. A default that is a function is called
  /// for a fresh value per event; [derive] fills in what follows from the
  /// init dictionary.
  /// Defines the event interface [name], an `Event` whose init dictionary
  /// adds [defaults], for an extension whose events need their own class.
  void defineEventClass(String name, Map<String, Object?> defaults) =>
      _constructor(
        name,
        JsObject(eventProto)..hidesFromEnumeration = true,
        defaults: defaults,
      );

  void _constructor(
    String name,
    JsObject proto, {
    Map<String, Object?> defaults = const {},
    void Function(JsEvent event, JsObject? init)? derive,
    Map<String, int> constants = const {},
    Set<String> skip = const {},
  }) {
    JsEvent build(List<Object?> args, JsObject target) {
      if (args.isEmpty) {
        vm.throwError(
          'TypeError',
          "Failed to construct '$name': 1 argument required, but only 0 "
              'present.',
        );
      }
      final type = vm.toStringValue(args[0]);
      final init = switch (argAt(args, 1)) {
        final JsObject object => object,
        _ => null,
      };
      var bubbles = false;
      var cancelable = false;
      var composed = false;
      if (init != null) {
        bubbles = vm.toBoolean(vm.getProp(init, 'bubbles'));
        cancelable = vm.toBoolean(vm.getProp(init, 'cancelable'));
        composed = vm.toBoolean(vm.getProp(init, 'composed'));
      }
      final event = stamp(
        JsEvent(
          vm.prototypeFor(target, proto),
          type,
          bubbles: bubbles,
          cancelable: cancelable,
        )..composed = composed,
      );
      defaults.forEach((key, value) {
        event.put(key, switch (value) {
          final Object? Function() make => make(),
          _ => value,
        });
      });
      if (init != null) {
        for (final key in init.ownKeys()) {
          if (key == 'bubbles' || key == 'cancelable' || key == 'composed') {
            continue;
          }
          if (skip.contains(key)) continue;
          event.put(key, vm.getProp(init, key));
        }
      }
      derive?.call(event, init);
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
    final phases = {
      'NONE': 0,
      'CAPTURING_PHASE': 1,
      'AT_TARGET': 2,
      'BUBBLING_PHASE': 3,
      ...constants,
    };
    phases.forEach(constructor.put);
    phases.forEach(proto.put);
    // `PointerEvent` inherits from `MouseEvent` as a class does.
    if (proto.proto case final parent?) {
      if (_constructorsOf[parent] case final inherited?) {
        constructor.proto = inherited;
      }
    }
    _constructorsOf[proto] = constructor;
  }

  final Map<JsObject, JsObject> _constructorsOf = {};

  /// `document.createEvent(interface)`: an uninitialized event of that
  /// interface, for the `init*Event` methods to set up.
  Object? _createEvent(String interface) {
    final name = switch (interface.toLowerCase()) {
      'event' || 'events' || 'htmlevents' || 'svgevents' => 'Event',
      'uievent' || 'uievents' => 'UIEvent',
      'mouseevent' || 'mouseevents' => 'MouseEvent',
      'keyboardevent' || 'keyevents' => 'KeyboardEvent',
      'customevent' => 'CustomEvent',
      'focusevent' => 'FocusEvent',
      'compositionevent' => 'CompositionEvent',
      'messageevent' => 'MessageEvent',
      'dragevent' => 'DragEvent',
      'hashchangeevent' => 'HashChangeEvent',
      'storageevent' => 'StorageEvent',
      'errorevent' => 'ErrorEvent',
      'popstateevent' => 'PopStateEvent',
      'progressevent' => 'ProgressEvent',
      'beforeunloadevent' => 'BeforeUnloadEvent',
      _ => null,
    };
    if (name == null) {
      vm.throwDomError(
        'NotSupportedError',
        "Failed to execute 'createEvent' on 'Document': The provided event "
            "type ('$interface') is invalid.",
      );
    }
    final constructor = vm.globalObject.lookup(name);
    if (constructor is! JsFunction) return stamp(JsEvent(eventProto, ''));
    return vm.construct(constructor, ['']);
  }

  /// `initUIEvent`, `initMouseEvent` and `initKeyboardEvent`, which old
  /// code calls on what `createEvent` made.
  void _legacyInitializers() {
    final uiProto = mouseProto.proto;
    if (uiProto == null) return;
    void begin(Object? thisValue, List<Object?> args) {
      if (thisValue is! JsEvent || thisValue.dispatching) return;
      thisValue
        ..type = vm.toStringValue(argAt(args, 0))
        ..bubbles = vm.toBoolean(argAt(args, 1))
        ..cancelable = vm.toBoolean(argAt(args, 2))
        ..defaultPrevented = false
        ..propagationStopped = false
        ..immediateStopped = false;
      thisValue
        ..put('view', argAt(args, 3))
        ..put('detail', vm.toInteger(argAt(args, 4)));
    }

    vm.method(uiProto, 'initUIEvent', (thisValue, args) {
      begin(thisValue, args);
      return undefined;
    }, arity: 5);
    vm.method(mouseProto, 'initMouseEvent', (thisValue, args) {
      begin(thisValue, args);
      if (thisValue is! JsEvent) return undefined;
      const names = [
        'screenX',
        'screenY',
        'clientX',
        'clientY',
        'ctrlKey',
        'altKey',
        'shiftKey',
        'metaKey',
        'button',
        'relatedTarget',
      ];
      for (var index = 0; index < names.length; index++) {
        final value = argAt(args, 5 + index);
        thisValue.put(names[index], switch (index) {
          < 4 || 8 => vm.toInteger(value),
          9 => switch (value) {
            final JsObject object => object,
            _ => null,
          },
          _ => vm.toBoolean(value),
        });
      }
      _deriveMouse(thisValue, null);
      return undefined;
    }, arity: 15);
    vm.method(keyboardProto, 'initKeyboardEvent', (thisValue, args) {
      begin(thisValue, [...args.take(4), 0]);
      if (thisValue is! JsEvent) return undefined;
      thisValue
        ..put('key', vm.toStringValue(argAt(args, 4)))
        ..put('location', vm.toInteger(argAt(args, 5)))
        ..put('ctrlKey', vm.toBoolean(argAt(args, 6)))
        ..put('altKey', vm.toBoolean(argAt(args, 7)))
        ..put('shiftKey', vm.toBoolean(argAt(args, 8)))
        ..put('metaKey', vm.toBoolean(argAt(args, 9)));
      return undefined;
    }, arity: 10);
  }

  /// Gives [event] its time stamp on the page clock.
  JsEvent stamp(JsEvent event) => event..timeStamp = clock();

  /// The clock `performance.now()` reads, set by the runtime.
  double Function() clock = _noClock;

  static double _noClock() => 0;

  bool _given(JsObject? init, String key) =>
      init != null && !identical(vm.getProp(init, key), undefined);

  /// The coordinates a mouse event reports besides the ones it was given.
  void _deriveMouse(JsEvent event, JsObject? init) {
    final clientX = vm.toNumber(event.getOwn('clientX'));
    final clientY = vm.toNumber(event.getOwn('clientY'));
    final scroll = ctx.environment.scrollY;
    if (!_given(init, 'x')) event.put('x', clientX);
    if (!_given(init, 'y')) event.put('y', clientY);
    if (!_given(init, 'pageX')) event.put('pageX', clientX);
    if (!_given(init, 'pageY')) event.put('pageY', clientY + scroll);
    if (!_given(init, 'offsetX')) event.put('offsetX', clientX);
    if (!_given(init, 'offsetY')) event.put('offsetY', clientY);
    event
      ..put('layerX', clientX)
      ..put('layerY', clientY + scroll);
    if (!_given(init, 'which')) {
      event.put('which', vm.toInteger(event.getOwn('button')) + 1);
    }
  }

  /// What a `PointerEvent` reports besides a mouse event's fields: the
  /// events it says were folded into it or predicted after it.
  void _derivePointer(JsEvent event, JsObject? init) {
    _deriveMouse(event, init);
    if (init == null) return;
    _derivePenAngles(event, init);
    for (final (key, hidden) in const [
      ('coalescedEvents', coalescedListKey),
      ('predictedEvents', predictedListKey),
    ]) {
      final given = vm.getProp(init, key);
      if (given is! JsArray) continue;
      event.put(hidden, vm.newArray(given.list.whereType<JsEvent>().toList()));
      event.nonEnumerable = {...?event.nonEnumerable, hidden};
    }
  }

  /// A pen's lean as the page gave it: tilts are whole degrees, and the
  /// pair of angles it did not give is worked out from the other, as the
  /// Pointer Events spec says.
  void _derivePenAngles(JsEvent event, JsObject init) {
    int tilt(String key) => switch (vm.getProp(init, key)) {
      undefined => 0,
      final value => vm.toInt32(value),
    };
    double angle(String key, double fallback) =>
        switch (vm.getProp(init, key)) {
          undefined => fallback,
          final value => vm.toNumber(value).toDouble(),
        };
    final tiltGiven = _given(init, 'tiltX') || _given(init, 'tiltY');
    final anglesGiven =
        _given(init, 'altitudeAngle') || _given(init, 'azimuthAngle');
    final tiltX = tilt('tiltX');
    final tiltY = tilt('tiltY');
    event
      ..put('tiltX', tiltX)
      ..put('tiltY', tiltY)
      ..put('twist', tilt('twist'));
    if (_given(init, 'tangentialPressure')) {
      event.put('tangentialPressure', angle('tangentialPressure', 0));
    }
    if (tiltGiven && !anglesGiven) {
      final (altitude, azimuth) = PenAngles.toSpherical(tiltX, tiltY);
      event
        ..put('altitudeAngle', altitude)
        ..put('azimuthAngle', azimuth);
      return;
    }
    final altitude = angle('altitudeAngle', 1.5707963267948966);
    final azimuth = angle('azimuthAngle', 0);
    event
      ..put('altitudeAngle', altitude)
      ..put('azimuthAngle', azimuth);
    if (anglesGiven && !tiltGiven) {
      final (x, y) = PenAngles.toTilt(altitude, azimuth);
      event
        ..put('tiltX', x)
        ..put('tiltY', y);
    }
  }

  /// A `CommandEvent`'s source is an element or nothing.
  void _deriveCommand(JsEvent event, JsObject? init) {
    if (init == null) return;
    final source = vm.getProp(init, 'source');
    if (isNullish(source) || ctx.unwrap(source) != DocumentArena.noNode) return;
    vm.throwError(
      'TypeError',
      "Failed to construct 'CommandEvent': Failed to read the 'source' "
          "property from 'CommandEventInit': Failed to convert value to "
          "'Element'.",
    );
  }

  static const _touchInitKeys = {
    'touches',
    'targetTouches',
    'changedTouches',
    'ctrlKey',
    'shiftKey',
    'altKey',
    'metaKey',
  };

  void _deriveTouch(JsEvent event, JsObject? init) {
    event
      ..touches = touchApi.list(const [])
      ..targetTouches = touchApi.list(const [])
      ..changedTouches = touchApi.list(const []);
    if (init == null) return;
    final view = vm.getProp(init, 'view');
    if (view != undefined &&
        view != null &&
        !identical(view, vm.globalObject)) {
      vm.throwError(
        'TypeError',
        "Failed to construct 'TouchEvent': Failed to read the 'view' "
            "property from 'TouchEventInit': Failed to convert value to "
            "'Window'.",
      );
    }
    for (final (name, bit) in const [
      ('ctrlKey', DomEvent.ctrlKey),
      ('shiftKey', DomEvent.shiftKey),
      ('altKey', DomEvent.altKey),
      ('metaKey', DomEvent.metaKey),
    ]) {
      if (vm.toBoolean(vm.getProp(init, name))) event.touchModifiers |= bit;
    }
    for (final name in const ['touches', 'targetTouches', 'changedTouches']) {
      final given = vm.getProp(init, name);
      if (given == undefined) continue;
      final list = touchApi.fromInit(given, name);
      switch (name) {
        case 'touches':
          event.touches = list;
        case 'targetTouches':
          event.targetTouches = list;
        default:
          event.changedTouches = list;
      }
    }
  }

  void _touchMembers() {
    JsEvent self(Object? value) {
      if (value is JsEvent) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.accessor(
      touchProto,
      'touches',
      (thisValue, _) => self(thisValue).touches,
    );
    vm.accessor(
      touchProto,
      'targetTouches',
      (thisValue, _) => self(thisValue).targetTouches,
    );
    vm.accessor(
      touchProto,
      'changedTouches',
      (thisValue, _) => self(thisValue).changedTouches,
    );
    for (final (name, bit) in const [
      ('altKey', DomEvent.altKey),
      ('metaKey', DomEvent.metaKey),
      ('ctrlKey', DomEvent.ctrlKey),
      ('shiftKey', DomEvent.shiftKey),
    ]) {
      vm.accessor(
        touchProto,
        name,
        (thisValue, _) => self(thisValue).touchModifiers & bit != 0,
      );
    }
  }

  /// Where a constructed `PointerEvent` keeps the lists it was given.
  static const coalescedListKey = '\u0000coalescedEvents';
  static const predictedListKey = '\u0000predictedEvents';

  /// `which` of a key event: the key code, or the character for keypress.
  void _deriveKeyboard(JsEvent event, JsObject? init) {
    if (_given(init, 'which')) return;
    final code = switch (event.type) {
      'keypress' when vm.toInteger(event.getOwn('charCode')) != 0 =>
        event.getOwn('charCode'),
      _ => event.getOwn('keyCode'),
    };
    event.put('which', code);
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
        null => registry.passiveByDefault(type, node, isWindow),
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
