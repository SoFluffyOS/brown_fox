import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/toggle_events.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// How a `popover` attribute reads: the states of the popover attribute.
abstract final class PopoverType {
  static const int none = 0;

  /// Closes when the user clicks elsewhere or presses Escape, and when
  /// another popover that is not nested in it opens.
  static const int auto = 1;

  /// Stays until the page closes it.
  static const int manual = 2;

  /// Like `auto`, but sits on a stack of its own, so opening one leaves the
  /// `auto` popovers open.
  static const int hint = 3;
}

/// The popover API: `popover`, `showPopover()`, `hidePopover()`,
/// `togglePopover()`, the invokers `popovertarget` and
/// `popovertargetaction`, and the light dismiss of popovers that close by
/// themselves. A showing popover is an element of the arena's top layer.
final class PopoverApi {
  PopoverApi(this.ctx, this.events);

  final DomContext ctx;
  final ToggleEvents events;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  late final int _popover = arena.atoms.intern('popover');
  late final int _target = arena.atoms.intern('popovertarget');
  late final int _action = arena.atoms.intern('popovertargetaction');
  late final int _form = arena.atoms.intern('form');

  /// Where focus was when an `auto` popover opened, to go back to.
  final Map<int, int> _focusBefore = {};

  /// The targets set from script, which the attribute then only marks.
  final Map<int, int> _explicitTargets = {};

  static const int _unset = -2;
  var _pressed = _unset;

  /// Whether a popover is showing.
  bool get anyShowing {
    final layer = arena.topLayer;
    for (var index = 0; index < layer.length; index++) {
      if (layer.kindAt(index) == TopLayerKind.popover) return true;
    }
    return false;
  }

  int typeOf(int node) {
    final value = arena.attribute(node, _popover);
    if (value == null) return PopoverType.none;
    return switch (value.toLowerCase()) {
      '' || 'auto' => PopoverType.auto,
      'hint' => PopoverType.hint,
      _ => PopoverType.manual,
    };
  }

  bool isShowing(int node) =>
      arena.topLayer.kindOf(node) == TopLayerKind.popover;

  bool _closesByItself(int node) {
    final type = typeOf(node);
    return type == PopoverType.auto || type == PopoverType.hint;
  }

  int _self(Object? thisValue) {
    final node = ctx.unwrap(thisValue);
    if (node == DocumentArena.noNode) {
      vm.throwError('TypeError', 'Illegal invocation');
    }
    return node;
  }

  void install() {
    final proto = ctx.htmlElementProto;
    vm.accessor(
      proto,
      'popover',
      (thisValue, _) {
        final node = _self(thisValue);
        return switch (typeOf(node)) {
          PopoverType.none => null,
          PopoverType.auto => 'auto',
          PopoverType.hint => 'hint',
          _ => 'manual',
        };
      },
      (thisValue, args) {
        final node = _self(thisValue);
        final value = argAt(args, 0);
        if (isNullish(value)) {
          arena.removeAttribute(node, _popover);
        } else {
          arena.setAttribute(node, _popover, vm.toStringValue(value));
        }
        ctx.changed();
        return undefined;
      },
    );
    vm.method(proto, 'showPopover', (thisValue, args) {
      final node = _self(thisValue);
      final source = _sourceOf(argAt(args, 0));
      show(node, throws: true, source: source, method: 'showPopover');
      return undefined;
    });
    vm.method(proto, 'hidePopover', (thisValue, _) {
      hide(
        _self(thisValue),
        focusPrevious: true,
        fireEvents: true,
        throws: true,
        method: 'hidePopover',
      );
      return undefined;
    });
    vm.method(proto, 'togglePopover', (thisValue, args) {
      final node = _self(thisValue);
      final options = argAt(args, 0);
      var source = DocumentArena.noNode;
      bool? force;
      switch (options) {
        case final JsObject object:
          source = _sourceOf(object);
          final value = vm.getProp(object, 'force');
          if (!isNullish(value)) force = vm.toBoolean(value);
        case final bool value:
          force = value;
        default:
          if (!isNullish(options)) force = vm.toBoolean(options);
      }
      final showing = isShowing(node);
      final wantsShow = switch (force) {
        final bool wanted => wanted,
        null => !showing,
      };
      if (showing && !wantsShow) {
        hide(
          node,
          focusPrevious: true,
          fireEvents: true,
          throws: true,
          source: source,
          method: 'togglePopover',
        );
      } else if (!showing && wantsShow) {
        show(node, throws: true, source: source, method: 'togglePopover');
      } else if (!_validity(node, throws: true, method: 'togglePopover')) {
        return isShowing(node);
      }
      return isShowing(node);
    });
    for (final tag in const ['button', 'input']) {
      final invokerProto = ctx.tagProtos[arena.atoms.intern(tag)];
      if (invokerProto != null) _installInvoker(invokerProto);
    }
  }

  int _sourceOf(Object? options) {
    if (options is! JsObject) return DocumentArena.noNode;
    final source = vm.getProp(options, 'source');
    if (isNullish(source)) return DocumentArena.noNode;
    return ctx.unwrap(source);
  }

  void _installInvoker(JsObject proto) {
    vm.accessor(
      proto,
      'popoverTargetElement',
      (thisValue, _) {
        final target = _elementOf(_self(thisValue));
        if (target == DocumentArena.noNode) return null;
        return ctx.wrap(target);
      },
      (thisValue, args) {
        final node = _self(thisValue);
        final value = argAt(args, 0);
        switch (isNullish(value)) {
          case true:
            _explicitTargets.remove(node);
            arena.removeAttribute(node, _target);
          case false:
            _explicitTargets[node] = ctx.requireNode(value);
            arena.setAttribute(node, _target, '');
        }
        ctx.changed();
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'popoverTargetAction',
      (thisValue, _) =>
          _actionOf(arena.attribute(_self(thisValue), _action)) ?? 'toggle',
      (thisValue, args) {
        arena.setAttribute(
          _self(thisValue),
          _action,
          vm.toStringValue(argAt(args, 0)),
        );
        ctx.changed();
        return undefined;
      },
    );
  }

  String? _actionOf(String? value) => switch (value?.toLowerCase()) {
    'show' => 'show',
    'hide' => 'hide',
    'toggle' => 'toggle',
    _ => null,
  };

  /// The element [invoker] names with `popovertarget`, a popover or not.
  int _elementOf(int invoker) {
    final explicit = _explicitTargets[invoker];
    if (explicit != null && arena.hasAttribute(invoker, _target)) {
      return explicit;
    }
    final id = arena.attribute(invoker, _target);
    if (id == null || id.isEmpty) return DocumentArena.noNode;
    return arena.elementById(arena.atoms.intern(id));
  }

  /// The popover [invoker] names, or [DocumentArena.noNode].
  int targetOf(int invoker) {
    final tag = arena.tagAtom[invoker];
    final named = tag == Atoms.button || tag == Atoms.input;
    if (!named) return DocumentArena.noNode;
    final found = _elementOf(invoker);
    if (found == DocumentArena.noNode) return found;
    if (typeOf(found) == PopoverType.none) return DocumentArena.noNode;
    return found;
  }

  /// A dialog opens: the popovers that close by themselves and are not
  /// around it close.
  void hideForDialog(int dialog) {
    final ancestor = _topmostAncestor(
      dialog,
      PopoverType.auto,
      DocumentArena.noNode,
    );
    hideUntil(ancestor, focusPrevious: false, fireEvents: true);
  }

  bool _hasFormOwner(int node) {
    final named = arena.attribute(node, _form);
    if (named != null) {
      final owner = arena.elementById(arena.atoms.intern(named));
      return owner != DocumentArena.noNode &&
          arena.tagAtom[owner] == Atoms.form;
    }
    var cursor = arena.flatParent(node);
    while (cursor != DocumentArena.noNode) {
      if (arena.tagAtom[cursor] == Atoms.form) return true;
      cursor = arena.flatParent(cursor);
    }
    return false;
  }

  /// Whether pressing [node] runs a popover action: a button that is not a
  /// submit or reset button of a form.
  bool _isInvoker(int node) {
    final tag = arena.tagAtom[node];
    final type = (arena.attribute(node, Atoms.typeAttr) ?? '').toLowerCase();
    final kind = switch (tag) {
      Atoms.button => switch (type) {
        'button' => 'button',
        'reset' => 'reset',
        _ => 'submit',
      },
      Atoms.input => switch (type) {
        'button' => 'button',
        'reset' => 'reset',
        'submit' || 'image' => 'submit',
        _ => '',
      },
      _ => '',
    };
    if (kind.isEmpty) return false;
    if (arena.hasAttribute(node, Atoms.disabled)) return false;
    final submits = kind == 'submit' || kind == 'reset';
    if (submits && _hasFormOwner(node)) return false;
    return true;
  }

  /// Runs the activation behavior of [invoker] when it names a popover;
  /// returns whether it is one.
  bool activateInvoker(int invoker) {
    if (!_isInvoker(invoker)) return false;
    final target = targetOf(invoker);
    if (target == DocumentArena.noNode) return false;
    final action = _actionOf(arena.attribute(invoker, _action)) ?? 'toggle';
    final showing = isShowing(target);
    if (showing && action != 'show') {
      hide(
        target,
        focusPrevious: true,
        fireEvents: true,
        throws: false,
        source: invoker,
      );
    } else if (!showing && action != 'hide') {
      show(target, throws: false, source: invoker);
    }
    return true;
  }

  bool _validity(
    int node, {
    required bool throws,
    required String method,
    bool? expectShowing,
  }) {
    final prefix = "Failed to execute '$method' on 'HTMLElement': ";
    final isHtml = arena.isElement(node) && !ctx.isSvg(node);
    if (!isHtml || typeOf(node) == PopoverType.none) {
      if (throws) {
        vm.throwDomError(
          'NotSupportedError',
          '${prefix}Not supported on elements that are not popovers.',
        );
      }
      return false;
    }
    if (expectShowing != null && isShowing(node) != expectShowing) {
      return false;
    }
    if (!ctx.isConnected(node)) {
      if (throws) {
        vm.throwDomError(
          'InvalidStateError',
          '${prefix}Invalid on disconnected popover elements.',
        );
      }
      return false;
    }
    final isModal = arena.topLayer.kindOf(node) == TopLayerKind.modal;
    if (isModal && expectShowing == false) {
      if (throws) {
        vm.throwDomError(
          'InvalidStateError',
          '${prefix}The element is a modal <dialog> element, which does not support popovers.',
        );
      }
      return false;
    }
    return true;
  }

  /// Shows the popover [node]: tells the page, closes the popovers that are
  /// not around it, and puts it on top of the page.
  void show(
    int node, {
    required bool throws,
    int source = DocumentArena.noNode,
    String method = 'showPopover',
  }) {
    if (!_validity(
      node,
      throws: throws,
      method: method,
      expectShowing: false,
    )) {
      return;
    }
    if (!events.beforeToggle(node, 'closed', 'open', source: source)) return;
    final type = typeOf(node);
    if (!_validity(
      node,
      throws: throws,
      method: method,
      expectShowing: false,
    )) {
      return;
    }
    switch (type) {
      case PopoverType.auto:
        final ancestor = _topmostAncestor(node, PopoverType.auto, source);
        hideUntil(ancestor, focusPrevious: false, fireEvents: true);
      case PopoverType.hint:
        var ancestor = _topmostAncestor(node, PopoverType.hint, source);
        if (ancestor == DocumentArena.noNode) {
          ancestor = _topmostAncestor(node, PopoverType.auto, source);
        }
        _hideAbove(PopoverType.hint, _hintEndpoint(ancestor));
    }
    final changed =
        typeOf(node) != type ||
        !_validity(
          node,
          throws: throws,
          method: method,
          expectShowing: false,
        );
    if (changed) return;
    final focused = ctx.activeElement?.call() ?? DocumentArena.noNode;
    _enter(node, source);
    _shownAs[node] = type;
    _focusSteps(node);
    switch (type == PopoverType.auto && focused != DocumentArena.noNode) {
      case true:
        _focusBefore[node] = focused;
      case false:
        _focusBefore.remove(node);
    }
    events.queueToggle(node, 'closed', 'open', source: source);
    ctx.changed();
  }

  int _hintEndpoint(int ancestor) {
    if (ancestor == DocumentArena.noNode) return ancestor;
    if (typeOf(ancestor) == PopoverType.hint) return ancestor;
    return DocumentArena.noNode;
  }

  void _enter(int node, int source) {
    // Styled first, so rules that wait on the state cannot be missed by an
    // element whose style is still being put off.
    ctx.styles?.styleOf(node);
    arena.topLayer.add(node, TopLayerKind.popover, invoker: source);
    arena.stateFlags[node] |= StateFlags.topLayer;
    _restyle(node);
  }

  void _leave(int node) {
    arena.topLayer.remove(node);
    arena.stateFlags[node] &= ~StateFlags.topLayer;
    _shownAs.remove(node);
    _restyle(node);
  }

  void _restyle(int node) {
    arena.markDirty(node, DirtyFlags.all);
    final parent = arena.flatParent(node);
    if (parent != DocumentArena.noNode) {
      arena.markDirty(parent, DirtyFlags.layout);
    }
  }

  /// The popover focusing steps: an element that asks for focus gets it.
  void _focusSteps(int node) {
    final delegate = ctx.focusDelegate?.call(node, autofocusOnly: true);
    if (delegate == null || delegate == DocumentArena.noNode) return;
    ctx.onFocus?.call(delegate);
  }

  /// Hides the popover [node], and the popovers shown above it, which it
  /// holds open.
  void hide(
    int node, {
    required bool focusPrevious,
    required bool fireEvents,
    required bool throws,
    int source = DocumentArena.noNode,
    String method = 'hidePopover',
  }) {
    if (!_validity(node, throws: throws, method: method, expectShowing: true)) {
      return;
    }
    if (_closesByItself(node)) {
      hideUntil(node, focusPrevious: false, fireEvents: fireEvents);
      if (!isShowing(node)) return;
    }
    if (fireEvents) {
      events.beforeToggle(node, 'open', 'closed', source: source);
      if (!isShowing(node)) return;
    }
    _leave(node);
    if (fireEvents) {
      events.queueToggle(node, 'open', 'closed', source: source);
    }
    final back = _focusBefore.remove(node);
    if (focusPrevious && back != null) _restoreFocus(node, back);
    ctx.changed();
  }

  void _restoreFocus(int node, int back) {
    if (!ctx.isConnected(back)) return;
    final focused = ctx.activeElement?.call() ?? DocumentArena.noNode;
    var inside = false;
    var cursor = focused;
    while (cursor != DocumentArena.noNode) {
      if (cursor == node) {
        inside = true;
        break;
      }
      cursor = arena.flatParent(cursor);
    }
    if (inside) ctx.onFocus?.call(back);
  }

  /// The showing popovers of [type], bottom first.
  List<int> _stack(int type) {
    final layer = arena.topLayer;
    return [
      for (var index = 0; index < layer.length; index++)
        if (layer.kindAt(index) == TopLayerKind.popover &&
            typeOf(layer.nodeAt(index)) == type)
          layer.nodeAt(index),
    ];
  }

  /// Hides the popovers that close by themselves down to [endpoint], which
  /// stays: all of them without one.
  void hideUntil(
    int endpoint, {
    required bool focusPrevious,
    required bool fireEvents,
  }) {
    final endsAtHint =
        endpoint != DocumentArena.noNode &&
        isShowing(endpoint) &&
        typeOf(endpoint) == PopoverType.hint;
    _hideAbove(
      PopoverType.hint,
      endsAtHint ? endpoint : DocumentArena.noNode,
      focusPrevious: focusPrevious,
      fireEvents: fireEvents,
    );
    if (endsAtHint) return;
    _hideAbove(
      PopoverType.auto,
      endpoint,
      focusPrevious: focusPrevious,
      fireEvents: fireEvents,
    );
  }

  void _hideAbove(
    int type,
    int endpoint, {
    bool focusPrevious = false,
    bool fireEvents = true,
  }) {
    var guard = 64;
    while (guard-- > 0) {
      final stack = _stack(type);
      if (stack.isEmpty) return;
      if (endpoint != DocumentArena.noNode && !stack.contains(endpoint)) {
        return;
      }
      final topmost = stack.last;
      if (topmost == endpoint) return;
      hide(
        topmost,
        focusPrevious: focusPrevious,
        fireEvents: fireEvents,
        throws: false,
      );
      if (isShowing(topmost)) return;
    }
  }

  /// The nearest open popover that closes by itself at or above [node].
  int _nearestOpen(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      if (arena.isElement(cursor) &&
          isShowing(cursor) &&
          _closesByItself(cursor)) {
        return cursor;
      }
      cursor = arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  /// The popover [node] is an invoker of, when it is showing and closes by
  /// itself: pressing it must not light dismiss what it controls.
  int _nearestInvoked(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      if (arena.isElement(cursor)) {
        final target = targetOf(cursor);
        if (target != DocumentArena.noNode &&
            isShowing(target) &&
            _closesByItself(target)) {
          return target;
        }
      }
      cursor = arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  /// The topmost showing popover of [type] that holds [popover]: an
  /// ancestor of it or of the invoker that opens it.
  int _topmostAncestor(int popover, int type, int source) {
    final stack = _stack(type);
    final positions = <int, int>{
      for (var index = 0; index < stack.length; index++) stack[index]: index,
    };
    positions[popover] = stack.length;
    var topmost = DocumentArena.noNode;
    void consider(int candidate) {
      if (candidate == DocumentArena.noNode) return;
      final ancestor = _nearestOpen(candidate);
      if (ancestor == DocumentArena.noNode) return;
      final position = positions[ancestor];
      if (position == null) return;
      final best = positions[topmost];
      if (best == null || position > best) topmost = ancestor;
    }

    consider(source);
    var cursor = arena.flatParent(popover);
    while (cursor != DocumentArena.noNode) {
      consider(cursor);
      cursor = arena.flatParent(cursor);
    }
    return topmost;
  }

  /// The popover a press at [target] is in, or an invoker of: the higher of
  /// the two when it is both.
  int _clickedPopover(int target) {
    final inside = _nearestOpen(target);
    final invoked = _nearestInvoked(target);
    if (inside == DocumentArena.noNode) return invoked;
    if (invoked == DocumentArena.noNode) return inside;
    final layer = arena.topLayer;
    return switch (layer.indexOf(inside) > layer.indexOf(invoked)) {
      true => inside,
      false => invoked,
    };
  }

  /// The primary button went down at [target].
  void pointerDown(int target) {
    if (!anyShowing) {
      _pressed = _unset;
      return;
    }
    _pressed = _clickedPopover(target);
  }

  /// The primary button came up at [target]: a press that began and ended
  /// outside the same popovers hides the ones it was outside of.
  void pointerUp(int target) {
    final began = _pressed;
    _pressed = _unset;
    if (began == _unset || !anyShowing) return;
    final ended = _clickedPopover(target);
    if (ended != began) return;
    hideUntil(ended, focusPrevious: false, fireEvents: true);
  }

  /// The Escape key: hides the topmost popover that closes by itself, when
  /// no modal dialog is above it. Returns whether it did.
  bool closeRequest(int node) {
    if (!isShowing(node) || !_closesByItself(node)) return false;
    hide(node, focusPrevious: true, fireEvents: true, throws: false);
    return true;
  }

  /// The kind each showing popover was shown as.
  final Map<int, int> _shownAs = {};

  /// A `popover` attribute changed: a showing popover that stopped being
  /// the kind it was is hidden.
  void attributeChanged(int node, int name) {
    if (name != _popover || !isShowing(node)) return;
    if (_shownAs[node] == typeOf(node)) return;
    if (typeOf(node) != PopoverType.none) {
      hide(node, focusPrevious: true, fireEvents: true, throws: false);
      return;
    }
    // No longer a popover at all: it goes, as it would be told to.
    events.beforeToggle(node, 'open', 'closed');
    if (!isShowing(node)) return;
    _leave(node);
    events.queueToggle(node, 'open', 'closed');
    final back = _focusBefore.remove(node);
    if (back != null) _restoreFocus(node, back);
    ctx.changed();
  }
}
