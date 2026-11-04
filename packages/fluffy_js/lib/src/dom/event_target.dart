import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// One registered listener of a [JsEventTarget].
final class EventListenerEntry {
  EventListenerEntry(this.callback, {this.once = false, this.capture = false});

  final Object? callback;
  final bool once;
  final bool capture;
  var removed = false;
}

/// An object that receives events but is not a document node: an
/// `EventTarget` made by script, or a host object like `XMLHttpRequest`.
base class JsEventTarget extends JsObject {
  JsEventTarget(super.proto);

  final Map<String, List<EventListenerEntry>> listeners = {};

  @override
  String get className => 'EventTarget';
}

/// One dispatch to a [JsEventTarget] in progress: what is left of its
/// listeners, so a listener a time slice stopped can hand over to the next.
final class _Delivery {
  _Delivery(this.target, this.event, this.entries, this.list);

  final JsEventTarget target;
  final JsEvent event;

  /// The `on<type>` handler, if any, then the listeners as they were when
  /// the dispatch began.
  final List<Object?> entries;
  final List<EventListenerEntry>? list;
  var index = 0;
}

/// `EventTarget`, and the helper host objects use to fire events.
final class EventTargets {
  EventTargets(this.ctx, this.events);

  final DomContext ctx;
  final EventApi events;

  /// Reports what a listener run in a time slice threw.
  void Function(Object? error)? reportError;

  /// Queues a dispatch behind a task its time slice stopped, when there
  /// is one; `false` when it may run now.
  bool Function(void Function() dispatch)? holdsWhileBusy;

  late final JsObject proto;

  Interpreter get vm => ctx.vm;

  /// Defines the event interface [name], an `Event` whose init dictionary
  /// adds [defaults], such as `CloseEvent` for sockets.
  void defineEventClass(String name, Map<String, Object?> defaults) =>
      events.defineEventClass(name, defaults);

  void install() {
    proto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    final constructor = vm.defineConstructor(
      'EventTarget',
      proto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'EventTarget': Please use the 'new' operator.",
      ),
      (_, target) => JsEventTarget(vm.prototypeFor(target, proto)),
    );
    constructor.nonEnumerable = {...?constructor.nonEnumerable, 'prototype'};
    ctx.nodeProto.proto = proto;
    JsEventTarget self(Object? value) {
      if (value is JsEventTarget) return value;
      vm.throwError('TypeError', 'Illegal invocation');
    }

    vm.method(proto, 'addEventListener', (thisValue, args) {
      final target = self(thisValue);
      final callback = argAt(args, 1);
      if (callback is! JsObject) return undefined;
      final options = argAt(args, 2);
      final once = switch (options) {
        final JsObject object => vm.toBoolean(vm.getProp(object, 'once')),
        _ => false,
      };
      final capture = switch (options) {
        final JsObject object => vm.toBoolean(vm.getProp(object, 'capture')),
        final bool flag => flag,
        _ => false,
      };
      final type = vm.toStringValue(argAt(args, 0));
      final list = target.listeners.putIfAbsent(type, () => []);
      final known = list.any(
        (entry) =>
            identical(entry.callback, callback) && entry.capture == capture,
      );
      if (!known) {
        list.add(EventListenerEntry(callback, once: once, capture: capture));
      }
      final signal = switch (options) {
        final JsObject object => vm.getProp(object, 'signal'),
        _ => null,
      };
      if (signal is JsEventTarget) {
        final remove = vm.makeNative('', (_, _) {
          target.listeners[type]?.removeWhere(
            (entry) => identical(entry.callback, callback),
          );
          return undefined;
        });
        final add = vm.getProp(signal, 'addEventListener');
        if (add is JsFunction) {
          vm.call2(add, signal, 'abort', remove);
        }
      }
      return undefined;
    }, arity: 2);
    vm.method(proto, 'removeEventListener', (thisValue, args) {
      final target = self(thisValue);
      final callback = argAt(args, 1);
      final options = argAt(args, 2);
      final capture = switch (options) {
        final JsObject object => vm.toBoolean(vm.getProp(object, 'capture')),
        final bool flag => flag,
        _ => false,
      };
      final list = target.listeners[vm.toStringValue(argAt(args, 0))];
      if (list == null) return undefined;
      for (final entry in list) {
        if (identical(entry.callback, callback) && entry.capture == capture) {
          entry.removed = true;
        }
      }
      list.removeWhere((entry) => entry.removed);
      return undefined;
    }, arity: 2);
    vm.method1(proto, 'dispatchEvent', (thisValue, first) {
      final target = self(thisValue);
      final event = first;
      if (event is! JsEvent) {
        vm.throwError(
          'TypeError',
          "Failed to execute 'dispatchEvent' on 'EventTarget': parameter 1 is not of type 'Event'.",
        );
      }
      if (event.dispatching) {
        vm.throwError(
          'InvalidStateError',
          'The event is already being dispatched.',
        );
      }
      event
        ..defaultPrevented = false
        ..propagationStopped = false
        ..immediateStopped = false;
      dispatch(target, event);
      return !event.defaultPrevented;
    }, arity: 1);
  }

  /// Runs the listeners of [target] for [event], then its `on<type>`
  /// handler property. [origin] is the object the event began at when
  /// [target] is one further up the chain it bubbles through.
  ///
  /// Fired by the host between tasks, as a message or a request's answer
  /// is, a listener may be stopped by its time slice: the rest of the
  /// listeners follow once it is done, and the dispatch ends then. With
  /// [atomic] every listener runs before this returns, for a caller that
  /// reads what they did.
  void dispatch(
    JsEventTarget target,
    JsEvent event, {
    JsEventTarget? origin,
    bool atomic = false,
  }) {
    final held =
        holdsWhileBusy?.call(
          () => dispatch(target, event, origin: origin, atomic: atomic),
        ) ??
        false;
    if (held) return;
    event
      ..targetObject = origin ?? target
      ..currentTargetObject = target
      ..dispatching = true;
    final handler = target.lookup('on${event.type}');
    final list = target.listeners[event.type];
    final delivery = _Delivery(target, event, [
      if (handler is JsFunction) handler,
      ...?list,
    ], list);
    var ended = false;
    try {
      _deliverFrom(delivery, atomic: atomic);
      ended = true;
    } finally {
      if (!ended) _end(event);
    }
  }

  /// Runs the listeners of [delivery] from where it stands; when a time
  /// slice stops one, the rest wait for it.
  void _deliverFrom(_Delivery delivery, {required bool atomic}) {
    final event = delivery.event;
    final entries = delivery.entries;
    while (delivery.index < entries.length) {
      if (event.immediateStopped) break;
      final entry = entries[delivery.index++];
      final Object? callback;
      switch (entry) {
        case final EventListenerEntry listener:
          if (listener.removed) continue;
          if (listener.once) {
            listener.removed = true;
            delivery.list?.remove(listener);
          }
          callback = listener.callback;
        default:
          callback = entry;
      }
      if (_runSliced(callback, delivery, atomic: atomic)) return;
    }
    _end(event);
  }

  void _end(JsEvent event) {
    event.dispatching = false;
    event.currentTargetObject = null;
  }

  /// Runs one listener; `true` when its time slice stopped it and the rest
  /// follow from its continuation.
  bool _runSliced(
    Object? callback,
    _Delivery delivery, {
    required bool atomic,
  }) {
    final target = delivery.target;
    final event = delivery.event;
    if (atomic || !vm.canSlice) {
      _run(callback, target, event);
      return false;
    }
    final (function, receiver) = switch (callback) {
      final JsFunction function => (function, target),
      final JsObject object => (vm.getProp(object, 'handleEvent'), object),
      _ => (null, null),
    };
    if (function is! JsFunction) return false;
    var inline = true;
    var finishedInline = false;
    void after() {
      if (inline) {
        finishedInline = true;
        return;
      }
      _deliverFrom(delivery, atomic: false);
    }

    vm.callThen(
      function,
      receiver,
      [event],
      (_) => after(),
      onError: (error) {
        reportError?.call(error);
        after();
      },
    );
    inline = false;
    return !finishedInline;
  }

  void _run(Object? callback, JsEventTarget target, JsEvent event) {
    void body() {
      switch (callback) {
        case final JsFunction function:
          vm.call1(function, target, event);
        case final JsObject object:
          final handle = vm.getProp(object, 'handleEvent');
          if (handle is JsFunction) vm.call1(handle, object, event);
      }
    }

    final run = ctx.runCallback;
    if (run == null) {
      body();
      return;
    }
    run(body);
  }

  /// A new event of the class [type] named [name], ready to fire at a host
  /// object.
  JsEvent make(
    String name, {
    String eventClass = 'Event',
    bool bubbles = false,
    bool cancelable = false,
    Map<String, Object?> properties = const {},
  }) {
    final constructor = vm.globalObject.lookup(eventClass);
    final protoObject = switch (constructor) {
      final JsObject object => switch (object.lookup('prototype')) {
        final JsObject found => found,
        _ => events.eventProto,
      },
      _ => events.eventProto,
    };
    final event = events.stamp(
      JsEvent(protoObject, name, bubbles: bubbles, cancelable: cancelable),
    );
    properties.forEach(event.put);
    event.put('\u0000trusted', true);
    event.nonEnumerable = {...?event.nonEnumerable, '\u0000trusted'};
    return event;
  }

  /// Fires a new event named [name] at [target].
  ///
  /// With [atomic] its listeners all run before this returns, so the
  /// answer says whether one cancelled it.
  bool fire(
    JsEventTarget target,
    String name, {
    String eventClass = 'Event',
    bool cancelable = false,
    bool atomic = false,
    Map<String, Object?> properties = const {},
  }) {
    final event = make(
      name,
      eventClass: eventClass,
      cancelable: cancelable,
      properties: properties,
    );
    dispatch(target, event, atomic: atomic);
    return !event.defaultPrevented;
  }
}
