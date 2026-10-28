import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';

/// The events dialogs and popovers fire: `beforetoggle` at once, where a
/// listener can still stop a show, and `toggle` and `close` as tasks of
/// their own.
final class ToggleEvents {
  ToggleEvents(this.ctx, this.targets, this.dispatch);

  final DomContext ctx;
  final EventTargets targets;

  /// Delivers a script event along its path.
  final void Function(JsEvent event, int target) dispatch;

  final Map<int, _Pending> _pending = {};
  var _serial = 0;

  Object? _wrapped(int source) {
    if (source == DocumentArena.noNode) return null;
    return ctx.wrap(source);
  }

  /// Fires `beforetoggle` at [node] and returns whether it still goes
  /// ahead: only a show can be cancelled.
  bool beforeToggle(
    int node,
    String oldState,
    String newState, {
    int source = DocumentArena.noNode,
  }) {
    final event = targets.make(
      'beforetoggle',
      eventClass: 'ToggleEvent',
      cancelable: newState == 'open',
      properties: {
        'oldState': oldState,
        'newState': newState,
        'source': _wrapped(source),
      },
    );
    dispatch(event, node);
    return !event.defaultPrevented;
  }

  /// Queues the `toggle` of [node]. Several changes before it runs make one
  /// event, from the state the first left to the state the last reached, and
  /// the event waits its turn again after each.
  void queueToggle(
    int node,
    String oldState,
    String newState, {
    int source = DocumentArena.noNode,
  }) {
    final earlier = _pending[node];
    final serial = ++_serial;
    final from = earlier?.oldState ?? oldState;
    _pending[node] = _Pending(serial, from);
    _later(() {
      final pending = _pending[node];
      if (pending == null || pending.serial != serial) return;
      _pending.remove(node);
      final event = targets.make(
        'toggle',
        eventClass: 'ToggleEvent',
        properties: {
          'oldState': from,
          'newState': newState,
          'source': _wrapped(source),
        },
      );
      dispatch(event, node);
    });
  }

  /// Queues a plain event of [type] at [node], such as a dialog's `close`.
  void queueEvent(int node, String type) {
    _later(() => dispatch(targets.make(type), node));
  }

  void _later(void Function() action) {
    final schedule = ctx.schedule;
    if (schedule == null) {
      action();
      return;
    }
    schedule(action, 0);
  }
}

final class _Pending {
  const _Pending(this.serial, this.oldState);

  final int serial;
  final String oldState;
}
