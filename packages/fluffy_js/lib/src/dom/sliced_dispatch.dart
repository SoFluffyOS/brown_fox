import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/shadow_api.dart';

/// Runs one listener and calls `done` once it has finished, at once or
/// after the time slices it took.
typedef ListenerThen =
    void Function(
      Listener listener,
      int node,
      JsEvent event,
      void Function() done,
    );

/// One step of a dispatch: the listeners of a node, or of the window when
/// [node] is [DocumentArena.noNode], in one phase.
typedef DispatchStep = ({int node, int phase});

/// An event walked through its path as [EventDispatcher.dispatch] walks it,
/// with each listener a task of its own that its time slice may stop: the
/// listeners after it run once it is done, and [done] runs at the end.
/// Fired by the host for the page's own lifecycle, as `DOMContentLoaded`
/// and `load` are, a heavy listener then holds no frame.
final class SlicedDispatch {
  SlicedDispatch({
    required this.arena,
    required this.registry,
    required this.shadow,
    required this.source,
    required this.event,
    required this.runThen,
    required this.done,
    required List<DispatchStep> steps,
  }) : _steps = steps;

  final DocumentArena arena;
  final ListenerRegistry registry;
  final ShadowApi shadow;
  final DomEvent source;
  final JsEvent event;
  final ListenerThen runThen;
  final void Function() done;
  final List<DispatchStep> _steps;

  var _step = 0;
  List<Listener>? _listeners;
  var _node = DocumentArena.noNode;
  var _next = 0;

  /// The steps of an event at [target] that [composed] lets leave its
  /// shadow tree, in the order [EventDispatcher.dispatch] takes them.
  static List<DispatchStep> pathOf(
    DocumentArena arena,
    ListenerRegistry registry,
    DomEvent source,
    JsEvent event,
  ) {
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
    final stayedInside = !event.composed && path.last == targetRoot;
    final reachesWindow = !stayedInside;
    final bubbles = source.bubbles;
    return [
      if (registry.captureCount > 0) ...[
        if (reachesWindow)
          (node: DocumentArena.noNode, phase: EventPhase.capturing),
        for (var index = path.length - 1; index > 0; index--)
          (node: path[index], phase: EventPhase.capturing),
      ],
      (node: target, phase: EventPhase.atTarget),
      if (bubbles) ...[
        for (var index = 1; index < path.length; index++)
          (node: path[index], phase: EventPhase.bubbling),
        if (reachesWindow)
          (node: DocumentArena.noNode, phase: EventPhase.bubbling),
      ],
    ];
  }

  /// The single step of an event the window is the target of.
  static List<DispatchStep> atWindow() => [
    (node: DocumentArena.noNode, phase: EventPhase.atTarget),
  ];

  /// Starts the walk; it may end in a later turn.
  void start() {
    event.dispatching = true;
    _advance();
  }

  void _advance() {
    while (true) {
      final listeners = _listeners;
      if (listeners == null) {
        if (_step >= _steps.length || source.propagationStopped) {
          _finish();
          return;
        }
        _enter(_steps[_step++]);
        continue;
      }
      if (_next >= listeners.length || event.immediateStopped) {
        _listeners = null;
        continue;
      }
      final listener = listeners[_next++];
      if (listener.removed) continue;
      event.inPassiveListener = registry.isPassive(
        listener,
        event.type,
        _node,
      );
      var inline = true;
      var finishedInline = false;
      runThen(listener, _node, event, () {
        event.inPassiveListener = false;
        if (event.defaultPrevented) source.defaultPrevented = true;
        if (event.propagationStopped) source.propagationStopped = true;
        if (inline) {
          finishedInline = true;
          return;
        }
        _advance();
      });
      inline = false;
      if (!finishedInline) return;
    }
  }

  /// Takes the listeners of [step], as [EventDispatcher] reaches a node.
  void _enter(DispatchStep step) {
    final node = step.node;
    final isWindow = node == DocumentArena.noNode;
    final List<Listener> listeners;
    if (isWindow) {
      listeners = registry.windowCallbacks(
        arena.atoms.resolve(source.type),
        step.phase,
      );
    } else {
      final hasListener = arena.stateFlags[node] & StateFlags.hasListener != 0;
      listeners = switch (hasListener) {
        true => registry.callbacksFor(node, source.type, step.phase),
        false => const [],
      };
    }
    if (listeners.isEmpty) return;
    event
      ..currentTarget = node
      ..phase = step.phase;
    if (!isWindow) source.currentTarget = node;
    if (!arena.shadow.isEmpty) {
      event.target = shadow.retarget(event.origin, node);
    }
    _node = node;
    _next = 0;
    _listeners = listeners;
  }

  void _finish() {
    event
      ..dispatching = false
      ..phase = EventPhase.none
      ..currentTarget = DocumentArena.noNode;
    if (event.defaultPrevented) source.defaultPrevented = true;
    if (source.defaultPrevented) event.defaultPrevented = true;
    done();
  }
}
