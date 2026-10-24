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

/// `EventTarget`, and the helper host objects use to fire events.
final class EventTargets {
  EventTargets(this.ctx, this.events);

  final DomContext ctx;
  final EventApi events;

  late final JsObject proto;

  Interpreter get vm => ctx.vm;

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
          vm.callFunction(add, signal, ['abort', remove]);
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
    vm.method(proto, 'dispatchEvent', (thisValue, args) {
      final target = self(thisValue);
      final event = argAt(args, 0);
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
  void dispatch(JsEventTarget target, JsEvent event, {JsEventTarget? origin}) {
    event
      ..targetObject = origin ?? target
      ..currentTargetObject = target
      ..dispatching = true;
    try {
      final handler = target.lookup('on${event.type}');
      if (handler is JsFunction) {
        _run(handler, target, event);
      }
      final list = target.listeners[event.type];
      if (list != null) {
        for (final entry in List.of(list)) {
          if (event.immediateStopped) break;
          if (entry.removed) continue;
          if (entry.once) {
            entry.removed = true;
            list.remove(entry);
          }
          _run(entry.callback, target, event);
        }
      }
    } finally {
      event.dispatching = false;
      event.currentTargetObject = null;
    }
  }

  void _run(Object? callback, JsEventTarget target, JsEvent event) {
    void body() {
      switch (callback) {
        case final JsFunction function:
          vm.callFunction(function, target, [event]);
        case final JsObject object:
          final handle = vm.getProp(object, 'handleEvent');
          if (handle is JsFunction) vm.callFunction(handle, object, [event]);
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
    final event = JsEvent(
      protoObject,
      name,
      bubbles: bubbles,
      cancelable: cancelable,
    );
    properties.forEach(event.put);
    event.put('\u0000trusted', true);
    event.nonEnumerable = {...?event.nonEnumerable, '\u0000trusted'};
    return event;
  }

  /// Fires a new event named [name] at [target].
  bool fire(
    JsEventTarget target,
    String name, {
    String eventClass = 'Event',
    bool cancelable = false,
    Map<String, Object?> properties = const {},
  }) {
    final event = make(
      name,
      eventClass: eventClass,
      cancelable: cancelable,
      properties: properties,
    );
    dispatch(target, event);
    return !event.defaultPrevented;
  }
}
