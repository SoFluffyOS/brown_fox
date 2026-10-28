import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/dialog_api.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/popover_api.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// Invoker buttons: `command` and `commandfor` make a button act on another
/// element, a popover or a dialog, or fire a `command` event of the page's
/// own at it.
final class CommandApi {
  CommandApi(
    this.ctx,
    this.targets,
    this.dispatch,
    this.popovers,
    this.dialogs,
  );

  final DomContext ctx;
  final EventTargets targets;
  final PopoverApi popovers;
  final DialogApi dialogs;

  /// Delivers a script event along its path.
  final void Function(JsEvent event, int target) dispatch;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  late final int _command = arena.atoms.intern('command');
  late final int _commandFor = arena.atoms.intern('commandfor');
  late final int _value = arena.atoms.intern('value');
  late final int _form = arena.atoms.intern('form');

  final Map<int, int> _explicitTargets = {};

  static const _popoverCommands = {
    'show-popover',
    'hide-popover',
    'toggle-popover',
  };
  static const _dialogCommands = {'show-modal', 'close', 'request-close'};

  void install() {
    final proto = ctx.tagProtos[Atoms.button];
    if (proto == null) return;
    vm.accessor(
      proto,
      'command',
      (thisValue, _) => commandOf(_self(thisValue)),
      (thisValue, args) {
        arena.setAttribute(
          _self(thisValue),
          _command,
          vm.toStringValue(argAt(args, 0)),
        );
        ctx.changed();
        return undefined;
      },
    );
    vm.accessor(
      proto,
      'commandForElement',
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
            arena.removeAttribute(node, _commandFor);
          case false:
            final target = ctx.requireNode(value);
            arena.setAttribute(node, _commandFor, '');
            _explicitTargets[node] = target;
        }
        ctx.changed();
        return undefined;
      },
    );
    ctx.activateCommand = activate;
  }

  /// Setting `commandfor` as an attribute drops an element given by
  /// `commandForElement`.
  void attributeChanged(int node, int name) {
    if (name != _commandFor || _explicitTargets.isEmpty) return;
    _explicitTargets.remove(node);
  }

  int _self(Object? thisValue) {
    final node = ctx.unwrap(thisValue);
    if (node == DocumentArena.noNode) {
      vm.throwError('TypeError', 'Illegal invocation');
    }
    return node;
  }

  /// The command the `command` attribute of [button] names: a built-in one
  /// in lower case, a custom one starting with `--` as written, or empty.
  String commandOf(int button) {
    final written = arena.attribute(button, _command) ?? '';
    final lower = written.toLowerCase();
    if (_popoverCommands.contains(lower) || _dialogCommands.contains(lower)) {
      return lower;
    }
    if (written.startsWith('--')) return written;
    return '';
  }

  int _rootOf(int node) {
    var cursor = node;
    while (arena.parentIdx[cursor] != DocumentArena.noNode) {
      cursor = arena.parentIdx[cursor];
    }
    return cursor;
  }

  /// The element [button] names, found in its own tree.
  int _elementOf(int button) {
    final explicit = _explicitTargets[button];
    if (explicit != null && arena.hasAttribute(button, _commandFor)) {
      return explicit;
    }
    final id = arena.attribute(button, _commandFor);
    if (id == null || id.isEmpty) return DocumentArena.noNode;
    final found = arena.elementById(arena.atoms.intern(id));
    if (found == DocumentArena.noNode) return found;
    if (_rootOf(found) != _rootOf(button)) return DocumentArena.noNode;
    return found;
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

  /// Runs what pressing [button] does when it is an invoker. Returns whether
  /// the press was taken, which a button in a form that has a command or a
  /// target but no type of its own does without doing anything.
  bool activate(int button) {
    if (arena.tagAtom[button] != Atoms.button) return false;
    final hasAttributes =
        arena.hasAttribute(button, _command) ||
        arena.hasAttribute(button, _commandFor);
    if (!hasAttributes) return false;
    // In a form, a button that is not of type button keeps to its own
    // action: a submit or reset button does it, one with no type does
    // nothing at all.
    final type = arena.attribute(button, Atoms.typeAttr)?.toLowerCase();
    if (_hasFormOwner(button) && type != 'button') {
      return type != 'submit' && type != 'reset';
    }
    if (arena.hasAttribute(button, Atoms.disabled)) return true;
    final target = _elementOf(button);
    if (target == DocumentArena.noNode) return true;
    final command = commandOf(button);
    if (command.isEmpty) return true;
    final isHtml = arena.isElement(target) && !ctx.isSvg(target);
    if (_dialogCommands.contains(command) &&
        !(isHtml && arena.tagAtom[target] == Atoms.dialog)) {
      return true;
    }
    if (_popoverCommands.contains(command) && !isHtml) return true;
    final event = targets.make(
      'command',
      eventClass: 'CommandEvent',
      cancelable: true,
      properties: {'command': command, 'source': ctx.wrap(button)},
    )..composed = true;
    dispatch(event, target);
    if (event.defaultPrevented) return true;
    if (!ctx.isConnected(target)) return true;
    _perform(command, target, button);
    return true;
  }

  void _perform(String command, int target, int button) {
    try {
      switch (command) {
        case 'show-popover':
          if (!popovers.isShowing(target)) {
            popovers.show(target, throws: false, source: button);
          }
        case 'hide-popover':
          if (popovers.isShowing(target)) {
            popovers.hide(
              target,
              focusPrevious: true,
              fireEvents: true,
              throws: false,
              source: button,
            );
          }
        case 'toggle-popover':
          switch (popovers.isShowing(target)) {
            case true:
              popovers.hide(
                target,
                focusPrevious: true,
                fireEvents: true,
                throws: false,
                source: button,
              );
            case false:
              popovers.show(target, throws: false, source: button);
          }
        case 'show-modal':
          if (!dialogs.isOpen(target)) dialogs.showModal(target);
        case 'close':
          dialogs.close(target, returnValue: _returnValueOf(button));
        case 'request-close':
          dialogs.requestClose(target, returnValue: _returnValueOf(button));
      }
    } on JsThrow {
      // A page cannot see the failure of a button's own action.
      return;
    }
  }

  /// What a dialog closed by [button] reports: its `value` attribute, when
  /// it has one.
  String? _returnValueOf(int button) => arena.attribute(button, _value);
}
