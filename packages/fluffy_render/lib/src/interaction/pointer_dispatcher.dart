import 'package:fluffy_core/fluffy_core.dart';

/// The gestures a `touch-action` leaves to the browser, as bits.
abstract final class TouchAction {
  static const int panX = 1;
  static const int panY = 2;
  static const int pinchZoom = 4;
  static const int all = panX | panY | pinchZoom;
  static const int none = 0;

  /// The bits the words of a computed `touch-action` allow.
  static int parse(String words) => switch (words) {
    'auto' || 'manipulation' => all,
    'none' => none,
    _ => words.split(' ').fold(0, (bits, word) {
      return bits |
          switch (word) {
            'pan-x' || 'pan-left' || 'pan-right' => panX,
            'pan-y' || 'pan-up' || 'pan-down' => panY,
            'pinch-zoom' => pinchZoom,
            _ => 0,
          };
    }),
  };
}

/// One pointer's state as the host reads it from its input.
final class PointerInput {
  const PointerInput({
    this.kind = PointerKind.mouse,
    this.id = 1,
    this.isPrimary = true,
    this.pressure = 0,
    this.width = 1,
    this.height = 1,
    this.tiltX = 0,
    this.tiltY = 0,
    this.twist = 0,
    this.compat = false,
    this.leftOut = false,
  });

  /// The mouse, whose `pointerId` is always `1`.
  static const PointerInput mouse = PointerInput();

  /// The mouse events a touch makes after it: no pointer events, those went
  /// out as the finger moved. With [leftOut] a script cancelled the
  /// `pointerdown`, so only the click is made.
  static PointerInput compatibility({required bool leftOut}) =>
      PointerInput(compat: true, leftOut: leftOut);

  final PointerKind kind;
  final int id;
  final bool isPrimary;
  final double pressure;
  final double width;
  final double height;
  final int tiltX;
  final int tiltY;
  final int twist;

  /// Whether this stands for mouse events only.
  final bool compat;

  /// Whether the mouse events it stands for are left out.
  final bool leftOut;

  PointerInput withPressure(double value) => PointerInput(
    kind: kind,
    id: id,
    isPrimary: isPrimary,
    pressure: value,
    width: width,
    height: height,
    tiltX: tiltX,
    tiltY: tiltY,
    twist: twist,
    compat: compat,
  );
}

/// Makes the pointer events of a press, a move and a release, in the order
/// a browser does: boundary events, then the pointer event, then the mouse
/// events it stands for. A page that listens for none of them pays for a
/// flag check per input.
final class PointerDispatcher {
  PointerDispatcher(this._arena, this._dispatch, this._chain);

  final DocumentArena _arena;
  final void Function(DomEvent event) _dispatch;
  final List<int> Function(int node) _chain;

  late final int _down = _arena.atoms.intern('pointerdown');
  late final int _up = _arena.atoms.intern('pointerup');
  late final int _move = _arena.atoms.intern('pointermove');
  late final int _over = _arena.atoms.intern('pointerover');
  late final int _out = _arena.atoms.intern('pointerout');
  late final int _enter = _arena.atoms.intern('pointerenter');
  late final int _leave = _arena.atoms.intern('pointerleave');
  late final int _cancel = _arena.atoms.intern('pointercancel');
  late final int _raw = _arena.atoms.intern('pointerrawupdate');
  late final int _got = _arena.atoms.intern('gotpointercapture');
  late final int _lost = _arena.atoms.intern('lostpointercapture');

  final Map<int, int> _hovering = {};
  final Map<int, int> _contacts = {};
  final Set<int> _suppressing = {};
  var _nextTouchId = 2;
  var _primaryTouch = 0;

  PointerRegistry get _pointers => _arena.pointers;

  /// Whether a script listens, so events are worth making.
  bool get isListening => _pointers.listened;

  /// The `pointerId` for a contact of [kind] told apart by [key]: the mouse
  /// is `1`, a touch gets a fresh one that lasts until it lifts, a pen
  /// keeps one.
  int idFor(PointerKind kind, int key) {
    if (kind == PointerKind.mouse) return 1;
    final contact = (kind.index << 24) | (key & 0xFFFFFF);
    return _contacts.putIfAbsent(contact, () => _nextTouchId++);
  }

  /// The node the events of [input] go to: the one that holds its capture,
  /// or [hit].
  int target(PointerInput input, int hit) {
    if (input.compat || !_pointers.hasCapture) return hit;
    final held = _pointers.pendingOf(input.id);
    if (held == -1) return hit;
    if (_arena.isConnected(held)) return held;
    _pointers.releaseAll(input.id);
    return hit;
  }

  DomEvent _make(
    int type,
    int node,
    PointerInput input,
    double x,
    double y, {
    int button = -1,
    int buttons = 0,
    int modifiers = 0,
    bool bubbles = true,
    bool cancelable = true,
    int related = -1,
    bool coalesced = false,
    double? pressure,
  }) {
    final force = switch (input.kind) {
      PointerKind.mouse => switch (buttons != 0) {
        true => 0.5,
        false => 0.0,
      },
      _ => pressure ?? input.pressure,
    };
    return DomEvent(
      type,
      node,
      clientX: x,
      clientY: y,
      button: button,
      buttons: buttons,
      modifiers: modifiers,
      bubbles: bubbles,
      cancelable: cancelable,
      relatedTarget: related,
      pointer: PointerData(
        id: input.id,
        kind: input.kind,
        isPrimary: input.isPrimary,
        width: input.width,
        height: input.height,
        pressure: force,
        tiltX: input.tiltX,
        tiltY: input.tiltY,
        twist: input.twist,
        coalesced: coalesced,
      ),
    );
  }

  /// Fires `pointerrawupdate` for a move of [input] to [node]: it comes
  /// before the boundary events and the `pointermove` of the same move, and
  /// only a page that listens for it, in a secure context, is sent it.
  void raw(
    PointerInput input,
    int node,
    double x,
    double y, {
    int buttons = 0,
    int modifiers = 0,
  }) {
    if (input.compat || !_pointers.wantsRawUpdates) return;
    _dispatch(
      _make(
        _raw,
        node,
        input,
        x,
        y,
        buttons: buttons,
        modifiers: modifiers,
        cancelable: false,
        coalesced: true,
      ),
    );
  }

  /// Fires `lostpointercapture` and `gotpointercapture` for a capture that
  /// script asked for or let go of since the last event of [input].
  void settle(
    PointerInput input,
    double x,
    double y, {
    int button = -1,
    int buttons = 0,
    int modifiers = 0,
  }) {
    if (input.compat) return;
    final change = _pointers.settle(input.id);
    if (change == null || !isListening) return;
    DomEvent capture(int type, int node) => _make(
      type,
      node,
      input,
      x,
      y,
      button: button,
      buttons: buttons,
      modifiers: modifiers,
      cancelable: false,
    );
    if (change.lost != -1) {
      _dispatch(capture(_lost, change.lost));
    }
    if (change.gained != -1) {
      _dispatch(capture(_got, change.gained));
    }
  }

  /// Fires the boundary events for the pointer now being over [node]:
  /// `pointerout` and `pointerleave` for what it left, `pointerover` and
  /// `pointerenter` for what it entered.
  void boundary(
    PointerInput input,
    int node,
    double x,
    double y, {
    int button = -1,
    int buttons = 0,
    int modifiers = 0,
  }) {
    if (input.compat || !isListening) return;
    final old = _hovering[input.id] ?? DocumentArena.noNode;
    if (old == node) return;
    if (node == DocumentArena.noNode) {
      _hovering.remove(input.id);
    } else {
      _hovering[input.id] = node;
    }
    final previous = _chain(old);
    final next = _chain(node);
    DomEvent boundaryEvent(
      int type,
      int at,
      int related, {
      required bool bubbles,
    }) => _make(
      type,
      at,
      input,
      x,
      y,
      button: button,
      buttons: buttons,
      modifiers: modifiers,
      bubbles: bubbles,
      cancelable: bubbles,
      related: related,
    );
    if (old != DocumentArena.noNode) {
      _dispatch(boundaryEvent(_out, old, node, bubbles: true));
      for (final element in previous) {
        if (next.contains(element)) continue;
        _dispatch(boundaryEvent(_leave, element, node, bubbles: false));
      }
    }
    if (node == DocumentArena.noNode) return;
    _dispatch(boundaryEvent(_over, node, old, bubbles: true));
    for (final element in next.reversed) {
      if (previous.contains(element)) continue;
      _dispatch(boundaryEvent(_enter, element, old, bubbles: false));
    }
  }

  /// A button of the mouse or pen went down on [node]. Returns whether a
  /// script cancelled the event, which keeps the mouse events, focus and
  /// text selection of the press from happening.
  bool press(
    PointerInput input,
    int node,
    double x,
    double y, {
    required int button,
    required int buttons,
    int modifiers = 0,
  }) {
    if (input.compat) return input.leftOut;
    _pointers.activate(input.id, input.kind, down: true);
    if (!isListening) return false;
    final event = _make(
      _down,
      node,
      input,
      x,
      y,
      button: button,
      buttons: buttons,
      modifiers: modifiers,
    );
    _dispatch(event);
    if (!event.defaultPrevented) return false;
    _suppressing.add(input.id);
    return true;
  }

  /// A move of the mouse or pen over [node]. Returns whether the mouse
  /// events of the move are left out because the press was cancelled.
  bool move(
    PointerInput input,
    int node,
    double x,
    double y, {
    int buttons = 0,
    int modifiers = 0,
  }) {
    if (input.compat) return input.leftOut;
    if (!isListening) return false;
    settle(input, x, y, buttons: buttons, modifiers: modifiers);
    _dispatch(
      _make(
        _move,
        node,
        input,
        x,
        y,
        buttons: buttons,
        modifiers: modifiers,
        coalesced: true,
      ),
    );
    return _suppressing.contains(input.id);
  }

  /// A button of the mouse or pen came up over [node]. Returns whether its
  /// `mouseup` is left out.
  bool release(
    PointerInput input,
    int node,
    double x,
    double y, {
    required int button,
    int modifiers = 0,
  }) {
    if (input.compat) return input.leftOut;
    _pointers.setDown(input.id, down: false);
    if (!isListening) return false;
    settle(input, x, y, button: button, modifiers: modifiers);
    _dispatch(
      _make(
        _up,
        node,
        input,
        x,
        y,
        button: button,
        modifiers: modifiers,
        pressure: 0,
      ),
    );
    return _suppressing.contains(input.id);
  }

  /// The press of [input] is over: its capture is let go, which fires
  /// `lostpointercapture`, and the mouse events are no longer left out.
  /// Returns whether it had a capture.
  bool endPress(
    PointerInput input,
    double x,
    double y, {
    int modifiers = 0,
  }) {
    if (input.compat) return false;
    _suppressing.remove(input.id);
    final held = _pointers.captureOf(input.id) != -1;
    _pointers.releaseAll(input.id);
    settle(input, x, y, button: 0, modifiers: modifiers);
    return held;
  }

  /// Whether mouse events of [input] are being left out.
  bool suppresses(PointerInput input) => _suppressing.contains(input.id);

  /// A finger touched [node]. Returns whether `pointerdown` was cancelled.
  bool touchDown(
    PointerInput input,
    int node,
    double x,
    double y, {
    int modifiers = 0,
  }) {
    _pointers.activate(input.id, input.kind, down: true);
    _pointers.captureImplicitly(input.id, node);
    boundary(
      input,
      node,
      x,
      y,
      button: 0,
      buttons: 1,
      modifiers: modifiers,
    );
    if (!isListening) return false;
    final event = _make(
      _down,
      node,
      input,
      x,
      y,
      button: 0,
      buttons: 1,
      modifiers: modifiers,
    );
    _dispatch(event);
    if (!event.defaultPrevented) return false;
    _suppressing.add(input.id);
    return true;
  }

  /// A finger moved while down.
  void touchMove(
    PointerInput input,
    int node,
    double x,
    double y, {
    int modifiers = 0,
  }) {
    if (!isListening) return;
    raw(input, node, x, y, buttons: 1, modifiers: modifiers);
    settle(input, x, y, buttons: 1, modifiers: modifiers);
    _dispatch(
      _make(
        _move,
        node,
        input,
        x,
        y,
        buttons: 1,
        modifiers: modifiers,
        coalesced: true,
      ),
    );
  }

  /// A finger lifted. Returns whether the mouse events a tap makes were
  /// being left out.
  bool touchUp(
    PointerInput input,
    int node,
    double x,
    double y, {
    int modifiers = 0,
  }) {
    final leftOut = _suppressing.remove(input.id);
    if (isListening) {
      settle(input, x, y, button: 0, modifiers: modifiers);
      _dispatch(
        _make(_up, node, input, x, y, button: 0, modifiers: modifiers),
      );
    }
    _finishTouch(input, x, y, modifiers);
    return leftOut;
  }

  /// A finger's touch was taken away, as when it starts a scroll.
  void touchCancel(
    PointerInput input,
    int node,
    double x,
    double y, {
    int modifiers = 0,
  }) {
    _suppressing.remove(input.id);
    if (isListening) {
      settle(input, x, y, modifiers: modifiers);
      _dispatch(
        _make(
          _cancel,
          node,
          input,
          x,
          y,
          modifiers: modifiers,
          cancelable: false,
          pressure: 0,
        ),
      );
    }
    _finishTouch(input, x, y, modifiers);
  }

  void _finishTouch(PointerInput input, double x, double y, int modifiers) {
    _pointers.releaseAll(input.id);
    settle(input, x, y, button: 0, modifiers: modifiers);
    boundary(
      input,
      DocumentArena.noNode,
      x,
      y,
      button: 0,
      modifiers: modifiers,
    );
    _pointers.deactivate(input.id);
    if (_primaryTouch == input.id) _primaryTouch = 0;
    _contacts.removeWhere((_, id) => id == input.id);
  }

  /// Whether a touch landing now is the primary one: the first of those
  /// down.
  bool landsPrimary(int id) {
    if (_primaryTouch != 0) return false;
    _primaryTouch = id;
    return true;
  }
}
