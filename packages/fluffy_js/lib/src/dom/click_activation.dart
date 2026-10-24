import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// `element.click()` for a page without an interaction host: dispatches the
/// click and runs the activation behavior of checkboxes, radios, labels,
/// submit and reset buttons and summaries. With a host, the host does all
/// of it so a script click and a pointer click behave the same.
final class ClickActivation {
  ClickActivation(this.ctx, this.events, this.targets, this.dispatch);

  final DomContext ctx;
  final EventApi events;
  final EventTargets targets;

  /// Delivers a script event along its path.
  final void Function(JsEvent event, int target) dispatch;

  DocumentArena get arena => ctx.arena;

  late final int _name = arena.atoms.intern('name');
  late final int _for = arena.atoms.intern('for');
  late final int _open = arena.atoms.intern('open');

  void click(int node) {
    if (_isDisabledControl(node)) return;
    final activation = _activationTarget(node);
    final undo = _preActivate(activation);
    final event = events.makeMouseEvent('click', detail: 1);
    dispatch(event, node);
    if (event.defaultPrevented) {
      undo?.call();
      return;
    }
    _activate(activation);
  }

  bool _isControl(int node) {
    final tag = arena.tagAtom[node];
    return tag == Atoms.button ||
        tag == Atoms.input ||
        tag == Atoms.select ||
        tag == Atoms.textarea;
  }

  bool _isDisabledControl(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      if (_isControl(cursor) && _isDisabled(cursor)) return true;
      cursor = arena.parentIdx[cursor];
    }
    return false;
  }

  bool _isDisabled(int control) {
    if (arena.hasAttribute(control, Atoms.disabled)) return true;
    var cursor = arena.parentIdx[control];
    while (cursor != DocumentArena.noNode) {
      final disabledFieldset =
          arena.tagAtom[cursor] == Atoms.fieldset &&
          arena.hasAttribute(cursor, Atoms.disabled);
      if (disabledFieldset) return true;
      cursor = arena.parentIdx[cursor];
    }
    return false;
  }

  int _activationTarget(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      final tag = arena.tagAtom[cursor];
      final activates =
          tag == Atoms.input ||
          tag == Atoms.label ||
          tag == Atoms.button ||
          tag == Atoms.summary;
      if (activates) return cursor;
      cursor = arena.parentIdx[cursor];
    }
    return DocumentArena.noNode;
  }

  String _type(int node) =>
      (arena.attribute(node, Atoms.typeAttr) ?? '').toLowerCase();

  void _setChecked(int node, bool checked) {
    switch (checked) {
      case true:
        arena.setAttribute(node, Atoms.checked, '');
      case false:
        arena.removeAttribute(node, Atoms.checked);
    }
  }

  void Function()? _preActivate(int activation) {
    if (activation == DocumentArena.noNode ||
        arena.tagAtom[activation] != Atoms.input) {
      return null;
    }
    switch (_type(activation)) {
      case 'checkbox':
        final was = arena.hasAttribute(activation, Atoms.checked);
        _setChecked(activation, !was);
        return () => _setChecked(activation, was);
      case 'radio':
        final before = _checkedRadios(activation);
        for (final radio in before) {
          _setChecked(radio, false);
        }
        _setChecked(activation, true);
        return () {
          _setChecked(activation, false);
          for (final radio in before) {
            _setChecked(radio, true);
          }
        };
    }
    return null;
  }

  /// The checked radios in [radio]'s group, [radio] included when checked.
  List<int> _checkedRadios(int radio) {
    final name = arena.attribute(radio, _name) ?? '';
    if (name.isEmpty) {
      return [
        if (arena.hasAttribute(radio, Atoms.checked)) radio,
      ];
    }
    final form = _formOf(radio);
    final base = switch (form == DocumentArena.noNode) {
      true => 0,
      false => form,
    };
    return [
      for (final other in arena.descendants(base))
        if (arena.tagAtom[other] == Atoms.input &&
            _type(other) == 'radio' &&
            arena.attribute(other, _name) == name &&
            arena.hasAttribute(other, Atoms.checked))
          other,
    ];
  }

  int _formOf(int node) {
    var cursor = arena.parentIdx[node];
    while (cursor != DocumentArena.noNode) {
      if (arena.tagAtom[cursor] == Atoms.form) return cursor;
      cursor = arena.parentIdx[cursor];
    }
    return DocumentArena.noNode;
  }

  void _fire(int node, String type, {String eventClass = 'Event'}) {
    final event = targets.make(
      type,
      eventClass: eventClass,
      bubbles: true,
      cancelable: false,
    )..composed = true;
    dispatch(event, node);
  }

  void _activate(int activation) {
    if (activation == DocumentArena.noNode) return;
    final tag = arena.tagAtom[activation];
    if (tag == Atoms.input) {
      switch (_type(activation)) {
        case 'checkbox' || 'radio':
          _fire(activation, 'input');
          _fire(activation, 'change');
        case 'submit' || 'image':
          _submit(activation);
        case 'reset':
          _reset(activation);
      }
      return;
    }
    if (tag == Atoms.button) {
      switch (_type(activation)) {
        case '' || 'submit':
          _submit(activation);
        case 'reset':
          _reset(activation);
      }
      return;
    }
    if (tag == Atoms.label) {
      _forward(activation);
      return;
    }
    if (tag == Atoms.summary) _toggleDetails(activation);
  }

  void _submit(int button) {
    final form = _formOf(button);
    if (form == DocumentArena.noNode) return;
    final event = targets.make(
      'submit',
      eventClass: 'SubmitEvent',
      bubbles: true,
      cancelable: true,
      properties: {'submitter': ctx.wrap(button)},
    )..composed = true;
    dispatch(event, form);
    if (!event.defaultPrevented) ctx.onSubmit?.call(form);
  }

  void _reset(int button) {
    final form = _formOf(button);
    if (form == DocumentArena.noNode) return;
    final event = targets.make(
      'reset',
      bubbles: true,
      cancelable: true,
    )..composed = true;
    dispatch(event, form);
    if (event.defaultPrevented) return;
    final wrapped = ctx.wrap(form);
    final reset = ctx.vm.getProp(wrapped, 'reset');
    if (reset is JsFunction) ctx.vm.callFunction(reset, wrapped, const []);
  }

  void _forward(int label) {
    var control = DocumentArena.noNode;
    final targetId = arena.attribute(label, _for);
    if (targetId != null) {
      control = arena.elementById(arena.atoms.intern(targetId));
    }
    if (control == DocumentArena.noNode) {
      for (final node in ctx.elementsUnder(label)) {
        if (_isLabelable(node)) {
          control = node;
          break;
        }
      }
    }
    if (control == DocumentArena.noNode || !_isLabelable(control)) return;
    ctx.onFocus?.call(control);
    click(control);
  }

  bool _isLabelable(int node) {
    if (!_isControl(node)) return false;
    final isHidden =
        arena.tagAtom[node] == Atoms.input && _type(node) == 'hidden';
    return !isHidden;
  }

  void _toggleDetails(int summary) {
    final details = arena.parentIdx[summary];
    if (details == DocumentArena.noNode ||
        arena.tagAtom[details] != Atoms.details) {
      return;
    }
    switch (arena.hasAttribute(details, _open)) {
      case true:
        arena.removeAttribute(details, _open);
      case false:
        arena.setAttribute(details, _open, '');
    }
    ctx.changed();
  }
}
