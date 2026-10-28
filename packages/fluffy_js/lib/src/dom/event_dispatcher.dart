import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/shadow_api.dart';

/// Walks an event through the capture, target and bubble phases and calls
/// the listeners on the way.
final class EventDispatcher {
  EventDispatcher({
    required this.arena,
    required this.registry,
    required this.shadow,
    required this.runListener,
  });

  final DocumentArena arena;
  final ListenerRegistry registry;
  final ShadowApi shadow;

  /// Calls [listener] for [node] (`noNode` for the window) with [event], as
  /// its own task. Inline `on<type>` attributes arrive here too.
  final void Function(Listener listener, int node, JsEvent event) runListener;

  /// Delivers [event] to the document tree from its target up, and on to the
  /// window when the path reaches the document.
  void dispatch(DomEvent source, JsEvent event) {
    final target = source.target;
    final targetRoot = switch (arena.shadow.isEmpty) {
      true => DocumentArena.noNode,
      false => arena.shadow.scopeOf(target),
    };
    final path = <int>[];
    var cursor = target;
    while (cursor != DocumentArena.noNode) {
      path.add(cursor);
      cursor = arena.eventParent(
        cursor,
        composed: event.composed,
        targetRoot: targetRoot,
      );
    }
    // An event that is not composed never leaves its shadow tree; one in the
    // document's own tree always reaches the window.
    final inShadowTree = targetRoot != 0;
    final stayedInside =
        !event.composed && path.last == targetRoot && inShadowTree;
    final reachesWindow = !stayedInside;
    event.dispatching = true;
    try {
      if (registry.captureCount > 0) {
        if (reachesWindow) _window(source, event, EventPhase.capturing);
        for (var index = path.length - 1; index > 0; index--) {
          if (source.propagationStopped) break;
          _node(path[index], source, event, EventPhase.capturing);
        }
      }
      if (!source.propagationStopped) {
        _node(target, source, event, EventPhase.atTarget);
      }
      final bubbles = source.bubbles;
      for (var index = 1; bubbles && index < path.length; index++) {
        if (source.propagationStopped) break;
        _node(path[index], source, event, EventPhase.bubbling);
      }
      if (bubbles && reachesWindow && !source.propagationStopped) {
        _window(source, event, EventPhase.bubbling);
      }
    } finally {
      event
        ..dispatching = false
        ..phase = EventPhase.none
        ..currentTarget = DocumentArena.noNode;
    }
    if (event.defaultPrevented) source.defaultPrevented = true;
    if (source.defaultPrevented) event.defaultPrevented = true;
  }

  /// Delivers [event] to the window's own listeners, as their target.
  void dispatchAtWindow(DomEvent source, JsEvent event) {
    event.dispatching = true;
    try {
      _window(source, event, EventPhase.atTarget);
    } finally {
      event
        ..dispatching = false
        ..phase = EventPhase.none;
    }
    if (event.defaultPrevented) source.defaultPrevented = true;
  }

  /// One node's listeners, for hosts that walk the path themselves.
  void deliverToNode(DomEvent source, JsEvent event) {
    final node = source.currentTarget;
    final phase = switch (node == source.target) {
      true => EventPhase.atTarget,
      false => EventPhase.bubbling,
    };
    event.dispatching = true;
    _node(node, source, event, phase);
    event.dispatching = false;
  }

  /// The window's listeners, for hosts that walk the path themselves.
  void deliverToWindow(DomEvent source, JsEvent event) {
    event.dispatching = true;
    _window(source, event, EventPhase.bubbling);
    event.dispatching = false;
  }

  void _node(int node, DomEvent source, JsEvent event, int phase) {
    final hasListener = arena.stateFlags[node] & StateFlags.hasListener != 0;
    if (!hasListener) return;
    final listeners = registry.callbacksFor(node, source.type, phase);
    if (listeners.isEmpty) return;
    event
      ..currentTarget = node
      ..phase = phase;
    source.currentTarget = node;
    if (!arena.shadow.isEmpty) {
      event.target = shadow.retarget(event.origin, node);
    }
    _run(listeners, node, source, event);
  }

  void _window(DomEvent source, JsEvent event, int phase) {
    final type = arena.atoms.resolve(source.type);
    final listeners = registry.windowCallbacks(type, phase);
    if (listeners.isEmpty) return;
    event
      ..currentTarget = DocumentArena.noNode
      ..phase = phase;
    if (!arena.shadow.isEmpty) {
      event.target = shadow.retarget(event.origin, DocumentArena.noNode);
    }
    _run(listeners, DocumentArena.noNode, source, event);
  }

  void _run(
    List<Listener> listeners,
    int node,
    DomEvent source,
    JsEvent event,
  ) {
    for (final listener in listeners) {
      if (listener.removed) continue;
      event.inPassiveListener = registry.isPassive(listener, event.type, node);
      runListener(listener, node, event);
      event.inPassiveListener = false;
      if (event.defaultPrevented) source.defaultPrevented = true;
      if (event.propagationStopped) source.propagationStopped = true;
      if (event.immediateStopped) break;
    }
  }
}
