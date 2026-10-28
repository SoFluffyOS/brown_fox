import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/popover_api.dart';
import 'package:fluffy_js/src/dom/toggle_events.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `HTMLDialogElement`: `show()`, `showModal()`, `close()`, `requestClose()`,
/// `returnValue` and `closedBy`. A modal dialog is an element of the arena's
/// top layer and shuts out the rest of the page.
final class DialogApi {
  DialogApi(this.ctx, this.events, this.targets, this.dispatch, this.popovers);

  final DomContext ctx;
  final ToggleEvents events;
  final EventTargets targets;
  final PopoverApi popovers;

  /// Delivers a script event along its path.
  final void Function(JsEvent event, int target) dispatch;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  late final int _open = arena.atoms.intern('open');
  late final int _closedBy = arena.atoms.intern('closedby');

  final Map<int, String> _returnValues = {};
  final Map<int, int> _focusBefore = {};

  /// Whether the last `cancel` was stopped and the page has done nothing
  /// since: then the next close request cannot be, so a page cannot trap
  /// its user in a dialog.
  var _cancelStopped = false;

  /// The user acted on the page, so a `cancel` can be stopped again.
  void noteActivation() => _cancelStopped = false;

  int _self(Object? thisValue) {
    final node = ctx.unwrap(thisValue);
    if (node == DocumentArena.noNode) {
      vm.throwError('TypeError', 'Illegal invocation');
    }
    return node;
  }

  /// The dialog a press began on the backdrop of, or `noNode`.
  var _backdropPress = DocumentArena.noNode;

  /// The element the press that is going on began at.
  var _pressedAt = DocumentArena.noNode;

  /// The dialogs shown without modality that may close by a press outside.
  final Set<int> _shown = {};

  bool isOpen(int node) => arena.hasAttribute(node, _open);

  bool isModal(int node) =>
      isOpen(node) && arena.topLayer.kindOf(node) == TopLayerKind.modal;

  void install() {
    final proto = ctx.tagProtos[Atoms.dialog];
    if (proto == null) return;
    vm.method(proto, 'show', (thisValue, _) {
      show(_self(thisValue));
      return undefined;
    });
    vm.method(proto, 'showModal', (thisValue, _) {
      showModal(_self(thisValue));
      return undefined;
    });
    vm.method(proto, 'close', (thisValue, args) {
      final result = argAt(args, 0);
      close(
        _self(thisValue),
        returnValue: switch (identical(result, undefined)) {
          true => null,
          false => vm.toStringValue(result),
        },
      );
      return undefined;
    });
    vm.method(proto, 'requestClose', (thisValue, args) {
      final result = argAt(args, 0);
      requestClose(
        _self(thisValue),
        returnValue: switch (identical(result, undefined)) {
          true => null,
          false => vm.toStringValue(result),
        },
      );
      return undefined;
    });
    vm.accessor(
      proto,
      'returnValue',
      (thisValue, _) => _returnValues[_self(thisValue)] ?? '',
      (thisValue, args) {
        _returnValues[_self(thisValue)] = vm.toStringValue(argAt(args, 0));
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'closedBy',
      (thisValue, _) => closedBy(_self(thisValue)),
      (thisValue, args) {
        arena.setAttribute(
          _self(thisValue),
          _closedBy,
          vm.toStringValue(argAt(args, 0)),
        );
        ctx.changed();
        return undefined;
      },
    );
  }

  /// What closes the dialog besides script: `any`, `closerequest` or
  /// `none`; a missing or unknown value is `closerequest` for a modal
  /// dialog and `none` for the others.
  String closedBy(int node) {
    final value = arena.attribute(node, _closedBy)?.toLowerCase();
    return switch (value) {
      'any' => 'any',
      'closerequest' => 'closerequest',
      'none' => 'none',
      _ => switch (isModal(node)) {
        true => 'closerequest',
        false => 'none',
      },
    };
  }

  void _fail(String method, String message) => vm.throwDomError(
    'InvalidStateError',
    "Failed to execute '$method' on 'HTMLDialogElement': $message",
  );

  void show(int node) {
    if (isOpen(node)) {
      if (!isModal(node)) return;
      _fail(
        'show',
        'The dialog is already open as a modal dialog, and therefore cannot '
            'be opened as a non-modal dialog.',
      );
    }
    if (!events.beforeToggle(node, 'closed', 'open')) return;
    if (isOpen(node)) return;
    popovers.hideForDialog(node);
    if (isOpen(node)) return;
    arena.setAttribute(node, _open, '');
    _shown.add(node);
    _opened(node);
  }

  void showModal(int node) {
    if (isOpen(node)) {
      if (isModal(node)) return;
      _fail(
        'showModal',
        'The dialog is already open as a non-modal dialog, and therefore '
            'cannot be opened as a modal dialog.',
      );
    }
    if (!ctx.isConnected(node)) {
      _fail('showModal', 'The element is not in a Document.');
    }
    if (popovers.isShowing(node)) {
      _fail(
        'showModal',
        'The dialog is already open as a popover, and therefore cannot be '
            'opened as a modal dialog.',
      );
    }
    if (!events.beforeToggle(node, 'closed', 'open')) return;
    if (isOpen(node) || !ctx.isConnected(node)) return;
    popovers.hideForDialog(node);
    if (isOpen(node) || !ctx.isConnected(node)) return;
    // Styled first, so rules that wait on the state cannot be missed by an
    // element whose style is still being put off.
    ctx.styles?.styleOf(node);
    arena.setAttribute(node, _open, '');
    arena.topLayer.add(node, TopLayerKind.modal);
    arena.stateFlags[node] |= StateFlags.topLayer;
    _opened(node);
  }

  void _opened(int node) {
    final focused = ctx.activeElement?.call() ?? DocumentArena.noNode;
    switch (focused == DocumentArena.noNode) {
      case true:
        _focusBefore.remove(node);
      case false:
        _focusBefore[node] = focused;
    }
    arena.markDirty(node, DirtyFlags.all);
    final parent = arena.flatParent(node);
    if (parent != DocumentArena.noNode) {
      arena.markDirty(parent, DirtyFlags.layout);
    }
    _focusSteps(node);
    events.queueToggle(node, 'closed', 'open');
    ctx.changed();
  }

  /// The dialog focusing steps: the element that asks for focus, else the
  /// first that can hold it, else the dialog itself.
  void _focusSteps(int node) {
    final delegate = ctx.focusDelegate?.call(node, autofocusOnly: false);
    final target = switch (delegate) {
      final found? when found != DocumentArena.noNode => found,
      _ => node,
    };
    ctx.onFocus?.call(target);
  }

  void close(int node, {String? returnValue}) {
    if (!isOpen(node)) return;
    events.beforeToggle(node, 'open', 'closed');
    if (!isOpen(node)) return;
    if (returnValue != null) _returnValues[node] = returnValue;
    final wasModal = isModal(node);
    arena.removeAttribute(node, _open);
    if (wasModal) _leaveTopLayer(node);
    arena.markDirty(node, DirtyFlags.all);
    final parent = arena.flatParent(node);
    if (parent != DocumentArena.noNode) {
      arena.markDirty(parent, DirtyFlags.layout);
    }
    final back = _focusBefore.remove(node);
    if (back != null && ctx.isConnected(back)) ctx.onFocus?.call(back);
    events.queueEvent(node, 'close');
    events.queueToggle(node, 'open', 'closed');
    ctx.changed();
  }

  void _leaveTopLayer(int node) {
    arena.topLayer.remove(node);
    arena.stateFlags[node] &= ~StateFlags.topLayer;
  }

  /// Asks to close the dialog as the user does: `cancel` first, which a
  /// page can stop.
  void requestClose(int node, {String? returnValue, bool byUser = false}) {
    if (!isOpen(node)) return;
    if (!_fireCancel(node, byUser: byUser)) return;
    close(node, returnValue: returnValue);
  }

  bool _fireCancel(int node, {required bool byUser}) {
    final stoppable = !(byUser && _cancelStopped);
    final event = targets.make('cancel', cancelable: stoppable);
    dispatch(event, node);
    if (stoppable && event.defaultPrevented) {
      _cancelStopped = byUser;
      return false;
    }
    return true;
  }

  /// The Escape key at the modal dialog [node]: returns whether the dialog
  /// took it, which it does even when it stays open.
  bool closeRequest(int node) {
    if (!isModal(node)) return false;
    if (closedBy(node) == 'none') return true;
    requestClose(node, byUser: true);
    return true;
  }

  /// Whether the view point ([x], [y]) is outside the box of [dialog].
  bool _outside(int dialog, double x, double y) {
    ctx.environment.ensureLayoutFor(dialog);
    final box = DomContext.boundsOf(ctx.environment.clientRects(dialog));
    final top = y + ctx.environment.scrollY;
    final inside =
        x >= box.x &&
        x <= box.x + box.width &&
        top >= box.y &&
        top <= box.y + box.height;
    return !inside;
  }

  /// The topmost modal dialog, when it is open.
  int _topModal() {
    final modal = arena.topLayer.topModal;
    if (modal == DocumentArena.noNode || !isOpen(modal)) {
      return DocumentArena.noNode;
    }
    return modal;
  }

  /// The primary button went down at [target]: a press on the backdrop of
  /// the topmost modal dialog is on the dialog itself and outside its box.
  void pointerDown(int target, double x, double y) {
    _pressedAt = target;
    final modal = _topModal();
    final onBackdrop =
        modal == target &&
        modal != DocumentArena.noNode &&
        _outside(modal, x, y);
    _backdropPress = switch (onBackdrop) {
      true => modal,
      false => DocumentArena.noNode,
    };
  }

  /// The primary button came up at [target]. A press on the backdrop of a
  /// modal dialog that closes by it, begun and ended there, asks it to
  /// close, as does one outside a non-modal dialog that does.
  void pointerUp(int target, double x, double y) {
    final began = _pressedAt;
    final backdrop = _backdropPress;
    _pressedAt = DocumentArena.noNode;
    _backdropPress = DocumentArena.noNode;
    final modal = _topModal();
    if (modal != DocumentArena.noNode && backdrop == modal) {
      final endsThere = target == modal && _outside(modal, x, y);
      if (endsThere && closedBy(modal) == 'any') {
        requestClose(modal, byUser: true);
        return;
      }
    }
    if (_shown.isEmpty || began == DocumentArena.noNode) return;
    for (final dialog in List.of(_shown)) {
      final stillShown =
          isOpen(dialog) && arena.topLayer.kindOf(dialog) != TopLayerKind.modal;
      if (!stillShown) {
        _shown.remove(dialog);
        continue;
      }
      if (closedBy(dialog) != 'any') continue;
      final outsideBoth =
          !arena.isInside(began, dialog) && !arena.isInside(target, dialog);
      if (outsideBoth) requestClose(dialog, byUser: true);
    }
  }

  /// The `open` attribute of a modal dialog went: it is no longer one.
  void attributeChanged(int node, int name) {
    if (name != _open || isOpen(node)) return;
    if (arena.topLayer.kindOf(node) != TopLayerKind.modal) return;
    _leaveTopLayer(node);
    arena.markDirty(node, DirtyFlags.all);
  }
}
