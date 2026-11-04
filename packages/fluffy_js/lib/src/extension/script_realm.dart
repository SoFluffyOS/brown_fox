import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/network_api.dart';
import 'package:fluffy_js/src/dom/timers.dart';
import 'package:fluffy_js/src/dom/window_api.dart';
import 'package:fluffy_js/src/extension/host_services.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';

/// The parts of a page's script world a `ScriptExtension` builds on, and
/// where it leaves the state its host reaches through
/// `ScriptRuntime.extension`.
final class ScriptRealm {
  ScriptRealm({
    required this.ctx,
    required this.eventTargets,
    required this.exceptions,
    required this.timers,
    required this.window,
    required this.network,
    required this.runLater,
    required this.dispatchEvent,
    required this.dispatchWindowEvent,
    required this.host,
  });

  final DomContext ctx;
  final EventTargets eventTargets;
  final DomExceptionApi exceptions;
  final TimerQueue timers;
  final WindowApi window;

  /// `fetch`, blobs and streams, which network extensions build on.
  final NetworkApi network;

  /// Runs what a host answer settles, inside a task of the page.
  final void Function(void Function() action) runLater;

  /// Delivers an event to a node and its ancestors, as input does.
  final void Function(DomEvent event) dispatchEvent;

  /// Fires an event at the window.
  final void Function(JsEvent event) dispatchWindowEvent;

  /// What the host lends the page: sockets, cookies, clipboard and word
  /// that it left fullscreen.
  final HostServices host;

  Interpreter get vm => ctx.vm;

  final List<Object> _provided = [];
  final List<bool Function()> _pageCacheBlockers = [];

  /// Makes [api] reachable through `ScriptRuntime.extension`, for the host
  /// to inspect or drive it.
  void provide(Object api) => _provided.add(api);

  /// The first object an extension provided that is a [T], or `null`.
  T? find<T extends Object>() {
    for (final api in _provided) {
      if (api is T) return api;
    }
    return null;
  }

  /// Keeps the page out of the back-forward cache while [blocks] answers
  /// `true`, as an open socket does.
  void blockPageCacheWhile(bool Function() blocks) =>
      _pageCacheBlockers.add(blocks);

  /// Whether an extension holds the page out of the back-forward cache.
  bool get blocksPageCache => _pageCacheBlockers.any((blocks) => blocks());
}
