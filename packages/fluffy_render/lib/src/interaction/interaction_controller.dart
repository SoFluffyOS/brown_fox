import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/interaction/focus_order.dart';
import 'package:fluffy_render/src/interaction/hit_tester.dart';

/// Turns pointer and keyboard input into DOM events, interaction state for
/// `:hover`, `:active` and `:focus`, and the browser's default actions: link
/// navigation, checkbox and radio toggling, label forwarding, form submission
/// and basic text entry.
final class InteractionController {
  InteractionController(this.document, {this.onNavigate}) {
    final atoms = document.arena.atoms;
    _mouseMove = atoms.intern('mousemove');
    _input = atoms.intern('input');
    _focus = atoms.intern('focus');
    _blur = atoms.intern('blur');
    _keyUp = atoms.intern('keyup');
    _mouseEnter = atoms.intern('mouseenter');
    _mouseLeave = atoms.intern('mouseleave');
    _name = atoms.intern('name');
    _for = atoms.intern('for');
    _target = atoms.intern('target');
  }

  final FluffyDocument document;

  late final FocusOrder _order = FocusOrder(document.arena, document.styles);

  /// Called with the `href` of a clicked link.
  void Function(String href)? onNavigate;

  /// Called with the `href` and `target` of a clicked link. Replaces
  /// [onNavigate] when set.
  void Function(String href, String? target)? onLink;

  /// Called with the `href` of a link opened with the middle button or a
  /// modified click, which a browser shows in a tab behind the current one.
  void Function(String href)? onBackgroundLink;

  /// Called with the `href` of the link the pointer moved onto, so a host can
  /// warm up the connection a click would need.
  void Function(String href)? onLinkHover;

  /// Called when a form was submitted and no script cancelled it, with the
  /// form and the button pressed ([DocumentArena.noNode] for none).
  void Function(int form, int submitter)? onFormSubmit;

  late final int _mouseMove;
  late final int _input;
  late final int _focus;
  late final int _blur;
  late final int _keyUp;
  late final int _mouseEnter;
  late final int _mouseLeave;
  late final int _name;
  late final int _for;
  late final int _target;

  var _hovered = DocumentArena.noNode;
  var _pressed = DocumentArena.noNode;
  var _focused = DocumentArena.noNode;

  DocumentArena get _arena => document.arena;

  HitTester get _hits => HitTester(document.layout);

  /// The element with keyboard focus.
  int get focused => _focused;

  /// The element under the pointer.
  int get hovered => _hovered;

  int hitTest(double x, double y, double scrollY) {
    // A script can ask about a point that layout has not reached yet.
    if (document.needsLayoutFor(scrollY + y)) {
      document.pump(
        document.layout.viewportWidth,
        document.layout.viewportHeight,
        visibleBottom: scrollY + y,
      );
    }
    return _hits.hitTest(x, y, scrollY: scrollY);
  }

  /// Gives keyboard focus to [node], or clears it for [DocumentArena.noNode].
  void focusNode(int node) {
    if (node == DocumentArena.noNode) {
      _setFocus(DocumentArena.noNode);
      return;
    }
    _setFocus(_focusableAncestor(node));
  }

  /// Clicks [node] as a script's `element.click()` does.
  void clickNode(int node) => _click(node);

  /// Scrolls the innermost box under the pointer that can move by [dx] and
  /// [dy]. Returns whether one did, so the page scrolls only when none does.
  bool wheel(double x, double y, double scrollY, double dx, double dy) {
    final engine = document.layout;
    var cursor = hitTest(x, y, scrollY);
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      final tag = _arena.tagAtom[cursor];
      if (tag == Atoms.html || tag == Atoms.body) return false;
      final style = engine.style(cursor);
      final canX = style.overflowX == Kw.auto || style.overflowX == Kw.scroll;
      final canY = style.overflowY == Kw.auto || style.overflowY == Kw.scroll;
      if (canX || canY) {
        final current = engine.scrollOf(cursor);
        final nextX = switch (canX) {
          true => current.dx + dx,
          false => current.dx,
        };
        final nextY = switch (canY) {
          true => current.dy + dy,
          false => current.dy,
        };
        if (engine.setScroll(cursor, nextX, nextY)) {
          document.notifyChanged();
          return true;
        }
      }
      cursor = _arena.flatParent(cursor);
    }
    return false;
  }

  /// Moves the pointer. Returns the cursor keyword of the element below it.
  int pointerMove(double x, double y, double scrollY) {
    final node = hitTest(x, y, scrollY);
    _setHover(node, x, y);
    if (node == DocumentArena.noNode) return Kw.auto;
    _dispatch(DomEvent(_mouseMove, node, clientX: x, clientY: y));
    return document.styles.styleOf(node).keywordOf(Prop.cursor);
  }

  void pointerLeave() => _setHover(DocumentArena.noNode, 0, 0);

  void pointerDown(double x, double y, double scrollY, {int button = 0}) {
    final node = hitTest(x, y, scrollY);
    _pressed = node;
    if (node == DocumentArena.noNode) {
      _setFocus(DocumentArena.noNode);
      return;
    }
    _setActive(node, true);
    final focusable = _focusableAncestor(node);
    _setFocus(focusable, visible: _typesText(focusable));
    _dispatch(
      DomEvent(
        _arena.atoms.intern('mousedown'),
        node,
        clientX: x,
        clientY: y,
        button: button,
      ),
    );
  }

  void pointerUp(
    double x,
    double y,
    double scrollY, {
    int button = 0,
    bool background = false,
  }) {
    final node = hitTest(x, y, scrollY);
    final pressed = _pressed;
    _pressed = DocumentArena.noNode;
    if (pressed != DocumentArena.noNode) _setActive(pressed, false);
    if (node == DocumentArena.noNode) return;
    _dispatch(
      DomEvent(
        _arena.atoms.intern('mouseup'),
        node,
        clientX: x,
        clientY: y,
        button: button,
      ),
    );
    if (pressed == DocumentArena.noNode) return;
    final opensBehind = button == 1 || (button == 0 && background);
    if (opensBehind) {
      final common = _commonAncestor(pressed, node);
      if (common == DocumentArena.noNode) return;
      final href = _linkAt(common);
      if (href != null) onBackgroundLink?.call(href);
      return;
    }
    if (button != 0) return;
    final target = _commonAncestor(pressed, node);
    if (target == DocumentArena.noNode) return;
    _click(target, x: x, y: y, button: button);
    final activation = _activationTarget(target);
    final isControl =
        activation != DocumentArena.noNode &&
        _arena.tagAtom[activation] == Atoms.input;
    if (isControl) _arena.controls.markInteracted(activation);
  }

  /// Forgets the press in progress without a click, as when a touch turns
  /// into a scroll.
  void cancelPress() {
    final pressed = _pressed;
    _pressed = DocumentArena.noNode;
    if (pressed != DocumentArena.noNode) _setActive(pressed, false);
  }

  /// A key press: dispatches `keydown`, then moves focus on Tab (backwards
  /// with [shift]) or edits the focused text field.
  void keyDown(String key, {String? character, bool shift = false}) {
    final target = switch (_focused == DocumentArena.noNode) {
      true => document.byTag('body'),
      false => _focused,
    };
    if (target == DocumentArena.noNode) return;
    final event = DomEvent(Atoms.keydown, target, key: key);
    _dispatch(event);
    if (!event.defaultPrevented) {
      switch (key) {
        case 'Tab':
          _setFocus(_order.next(_focused, backwards: shift));
        default:
          _edit(key, character);
      }
    }
    _dispatch(DomEvent(_keyUp, target, key: key));
  }

  void _setHover(int node, double x, double y) {
    if (node == _hovered) return;
    final previous = _chain(_hovered);
    final next = _chain(node);
    final old = _hovered;
    _hovered = node;
    var changed = false;
    for (final element in previous) {
      if (next.contains(element)) continue;
      _arena.stateFlags[element] &= ~StateFlags.hover;
      _markState(element, document.styles.usesHover);
      changed = true;
    }
    for (final element in next) {
      if (previous.contains(element)) continue;
      _arena.stateFlags[element] |= StateFlags.hover;
      _markState(element, document.styles.usesHover);
      changed = true;
    }
    if (old != DocumentArena.noNode) {
      _dispatch(DomEvent(Atoms.mouseout, old, clientX: x, clientY: y));
      _dispatch(
        DomEvent(_mouseLeave, old, clientX: x, clientY: y, bubbles: false),
      );
    }
    if (node != DocumentArena.noNode) {
      _dispatch(DomEvent(Atoms.mouseover, node, clientX: x, clientY: y));
      _dispatch(
        DomEvent(_mouseEnter, node, clientX: x, clientY: y, bubbles: false),
      );
    }
    if (changed) document.notifyChanged();
    _reportLinkHover(node);
  }

  int _hoveredLink = DocumentArena.noNode;

  /// Tells [onLinkHover] about the link around [node] when it is a new one.
  void _reportLinkHover(int node) {
    final callback = onLinkHover;
    if (callback == null) return;
    var cursor = node;
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      if (_arena.tagAtom[cursor] == Atoms.a) break;
      cursor = _arena.flatParent(cursor);
    }
    final isLink = cursor != DocumentArena.noNode && _arena.isElement(cursor);
    final link = switch (isLink) {
      true => cursor,
      false => DocumentArena.noNode,
    };
    if (link == _hoveredLink) return;
    _hoveredLink = link;
    if (link == DocumentArena.noNode) return;
    final href = _arena.attribute(link, Atoms.hrefAttr);
    if (href != null) callback(href);
  }

  void _setActive(int node, bool active) {
    for (final element in _chain(node)) {
      switch (active) {
        case true:
          _arena.stateFlags[element] |= StateFlags.active;
        case false:
          _arena.stateFlags[element] &= ~StateFlags.active;
      }
      _markState(element, document.styles.usesActive);
    }
    document.notifyChanged();
  }

  /// Moves focus to [node]. Focus a pointer gave shows only on fields that
  /// take typing, as browsers draw `:focus-visible`.
  void _setFocus(int node, {bool visible = true}) {
    if (node == _focused) return;
    final old = _focused;
    _focused = node;
    final usesFocus = document.styles.usesFocus;
    if (old != DocumentArena.noNode) {
      _arena.stateFlags[old] &= ~(StateFlags.focus | StateFlags.focusVisible);
      _markState(old, usesFocus);
      _setFocusWithin(old, false, usesFocus);
      _dispatch(DomEvent(_blur, old, bubbles: false));
    }
    if (node != DocumentArena.noNode) {
      _arena.stateFlags[node] |= switch (visible) {
        true => StateFlags.focus | StateFlags.focusVisible,
        false => StateFlags.focus,
      };
      _markState(node, usesFocus);
      _setFocusWithin(node, true, usesFocus);
      _dispatch(DomEvent(_focus, node, bubbles: false));
    }
    document.notifyChanged();
  }

  /// Sets or clears `:focus-within` on [node] and its flat-tree ancestors.
  void _setFocusWithin(int node, bool within, bool usesFocus) {
    for (final element in _chain(node)) {
      final had = _arena.stateFlags[element] & StateFlags.focusWithin != 0;
      if (had == within) continue;
      switch (within) {
        case true:
          _arena.stateFlags[element] |= StateFlags.focusWithin;
        case false:
          _arena.stateFlags[element] &= ~StateFlags.focusWithin;
      }
      if (usesFocus) _arena.markDirty(element, DirtyFlags.style);
    }
  }

  bool _typesText(int node) {
    if (node == DocumentArena.noNode) return false;
    return switch (_arena.tagAtom[node]) {
      Atoms.textarea => true,
      Atoms.input => _isTextType(node),
      _ => false,
    };
  }

  void _markState(int node, bool usesState) {
    if (usesState) _arena.markDirty(node, DirtyFlags.style);
    _arena.markDirty(node, DirtyFlags.paint);
  }

  List<int> _chain(int node) {
    final chain = <int>[];
    var cursor = node;
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      chain.add(cursor);
      cursor = _arena.flatParent(cursor);
    }
    return chain;
  }

  int _commonAncestor(int first, int second) {
    final firstChain = _chain(first);
    var cursor = second;
    while (cursor != DocumentArena.noNode) {
      if (firstChain.contains(cursor)) return cursor;
      cursor = _arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  int _focusableAncestor(int node) => _order.resolve(node);

  /// Delivers [event] to the script engine along its path.
  void _dispatch(DomEvent event) {
    final host = document.scripts;
    if (host == null) return;
    if (host case final EventPathHost pathHost) {
      pathHost.dispatchEvent(event);
      document.notifyChanged();
      return;
    }
    var cursor = event.target;
    while (cursor != DocumentArena.noNode) {
      event.currentTarget = cursor;
      if (_arena.stateFlags[cursor] & StateFlags.hasListener != 0) {
        host.invokeListeners(event);
      }
      if (event.propagationStopped || !event.bubbles) break;
      cursor = _arena.eventParent(cursor);
    }
    if (!event.propagationStopped && event.bubbles) {
      host.invokeWindowListeners(event);
    }
    document.notifyChanged();
  }

  /// The `href` of the link around [target], if it is inside one.
  String? _linkAt(int target) {
    var cursor = target;
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      if (_arena.tagAtom[cursor] == Atoms.a) {
        return _arena.attribute(cursor, Atoms.hrefAttr);
      }
      cursor = _arena.flatParent(cursor);
    }
    return null;
  }

  /// The element whose activation behavior a click on [target] runs: the
  /// nearest link, form control, label or summary around it.
  int _activationTarget(int target) {
    final arena = _arena;
    var cursor = target;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      final tag = arena.tagAtom[cursor];
      final activates =
          tag == Atoms.a ||
          tag == Atoms.input ||
          tag == Atoms.label ||
          tag == Atoms.button ||
          tag == Atoms.summary;
      if (activates) return cursor;
      cursor = arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  /// Whether a click on [target] is swallowed by a disabled control around
  /// it: such a control receives no click at all.
  bool _isDisabledControl(int target) {
    final arena = _arena;
    var cursor = target;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      final tag = arena.tagAtom[cursor];
      final isControl =
          tag == Atoms.button ||
          tag == Atoms.input ||
          tag == Atoms.select ||
          tag == Atoms.textarea;
      if (isControl && _isDisabled(cursor)) return true;
      cursor = arena.flatParent(cursor);
    }
    return false;
  }

  bool _isDisabled(int control) {
    final arena = _arena;
    if (arena.hasAttribute(control, Atoms.disabled)) return true;
    var cursor = arena.flatParent(control);
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      final inDisabledFieldset =
          arena.tagAtom[cursor] == Atoms.fieldset &&
          arena.hasAttribute(cursor, Atoms.disabled);
      if (inDisabledFieldset) return true;
      cursor = arena.flatParent(cursor);
    }
    return false;
  }

  /// Dispatches a click at [target] and, unless a script cancelled it, runs
  /// the activation behavior. A checkbox or radio changes before the event
  /// so listeners see the new state, and goes back if the click is cancelled.
  void _click(int target, {double x = 0, double y = 0, int button = 0}) {
    if (_isDisabledControl(target)) return;
    final activation = _activationTarget(target);
    final undo = _preActivate(activation);
    final click = DomEvent(
      Atoms.click,
      target,
      clientX: x,
      clientY: y,
      button: button,
    );
    _dispatch(click);
    if (click.defaultPrevented) {
      undo?.call();
      return;
    }
    _activate(activation);
  }

  /// Changes a checkbox or radio ahead of its click event; returns how to
  /// put it back.
  void Function()? _preActivate(int activation) {
    final arena = _arena;
    if (activation == DocumentArena.noNode ||
        arena.tagAtom[activation] != Atoms.input) {
      return null;
    }
    final type = (arena.attribute(activation, Atoms.typeAttr) ?? '')
        .toLowerCase();
    switch (type) {
      case 'checkbox':
        final wasChecked = arena.controls.isChecked(activation);
        _setChecked(activation, !wasChecked);
        return () => _setChecked(activation, wasChecked);
      case 'radio':
        final previous = _checkedRadios(activation);
        _checkRadio(activation);
        return () {
          arena.controls.setChecked(activation, false);
          for (final radio in previous) {
            arena.controls.setChecked(radio, true);
          }
        };
    }
    return null;
  }

  void _setChecked(int input, bool checked) =>
      _arena.controls.setChecked(input, checked);

  /// The checked radios of [radio]'s group, [radio] itself included.
  List<int> _checkedRadios(int radio) {
    final arena = _arena;
    final name = arena.attribute(radio, _name);
    final group = <int>[];
    if (arena.controls.isChecked(radio)) group.add(radio);
    if (name == null || name.isEmpty) return group;
    final scope = _formOf(radio);
    final base = switch (scope == DocumentArena.noNode) {
      true => 0,
      false => scope,
    };
    for (final other in arena.descendants(base)) {
      if (other == radio || arena.tagAtom[other] != Atoms.input) continue;
      final sameGroup =
          (arena.attribute(other, Atoms.typeAttr) ?? '').toLowerCase() ==
              'radio' &&
          arena.attribute(other, _name) == name &&
          arena.controls.isChecked(other);
      if (sameGroup) group.add(other);
    }
    return group;
  }

  void _activate(int activation) {
    if (activation == DocumentArena.noNode) return;
    final arena = _arena;
    final tag = arena.tagAtom[activation];
    if (tag == Atoms.a) {
      final href = arena.attribute(activation, Atoms.hrefAttr);
      if (href == null) return;
      switch (onLink) {
        case final link?:
          link(href, arena.attribute(activation, _target));
        case null:
          onNavigate?.call(href);
      }
      return;
    }
    if (tag == Atoms.input) {
      _activateInput(activation);
      return;
    }
    if (tag == Atoms.label) {
      _activateLabel(activation);
      return;
    }
    if (tag == Atoms.button) {
      _submitFormOf(activation);
      return;
    }
    if (tag == Atoms.summary) _toggleDetails(activation);
  }

  /// Clicking a `<summary>` opens or closes the `<details>` around it.
  void _toggleDetails(int summary) {
    final arena = _arena;
    final details = arena.flatParent(summary);
    if (details == DocumentArena.noNode ||
        arena.tagAtom[details] != Atoms.details) {
      return;
    }
    final open = arena.atoms.intern('open');
    switch (arena.hasAttribute(details, open)) {
      case true:
        arena.removeAttribute(details, open);
      case false:
        arena.setAttribute(details, open, '');
    }
    arena.markDirty(
      details,
      DirtyFlags.style | DirtyFlags.layout | DirtyFlags.paint,
    );
    document.notifyChanged();
  }

  void _activateInput(int input) {
    final arena = _arena;
    final type = (arena.attribute(input, Atoms.typeAttr) ?? 'text')
        .toLowerCase();
    switch (type) {
      case 'checkbox' || 'radio':
        _dispatch(DomEvent(_input, input));
        _dispatch(DomEvent(Atoms.change, input));
      case 'submit' || 'image':
        _submitFormOf(input);
    }
    document.notifyChanged();
  }

  void _checkRadio(int radio) {
    final arena = _arena;
    final name = arena.attribute(radio, _name);
    if (name != null && name.isNotEmpty) {
      final scope = _formOf(radio);
      final base = switch (scope == DocumentArena.noNode) {
        true => 0,
        false => scope,
      };
      for (final other in arena.descendants(base)) {
        if (other == radio || arena.tagAtom[other] != Atoms.input) continue;
        final sameGroup =
            (arena.attribute(other, Atoms.typeAttr) ?? '').toLowerCase() ==
                'radio' &&
            arena.attribute(other, _name) == name;
        if (sameGroup) arena.controls.setChecked(other, false);
      }
    }
    arena.controls.setChecked(radio, true);
  }

  void _activateLabel(int label) {
    final arena = _arena;
    final targetId = arena.attribute(label, _for);
    var control = DocumentArena.noNode;
    if (targetId != null) {
      control = arena.elementById(arena.atoms.intern(targetId));
    }
    if (control == DocumentArena.noNode) {
      for (final node in arena.descendants(label)) {
        if (arena.tagAtom[node] == Atoms.input) {
          control = node;
          break;
        }
      }
    }
    if (control == DocumentArena.noNode) return;
    _click(control);
    _setFocus(control);
  }

  int _formOf(int node) {
    var cursor = _arena.flatParent(node);
    while (cursor != DocumentArena.noNode) {
      if (_arena.tagAtom[cursor] == Atoms.form) return cursor;
      cursor = _arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  void _submitFormOf(int control) {
    final form = _formOf(control);
    if (form == DocumentArena.noNode) return;
    final type = (_arena.attribute(control, Atoms.typeAttr) ?? 'submit')
        .toLowerCase();
    if (type == 'button' || type == 'reset') return;
    final event = DomEvent(Atoms.submit, form);
    _dispatch(event);
    if (event.defaultPrevented) return;
    final explicitType = (_arena.attribute(control, Atoms.typeAttr) ?? '')
        .toLowerCase();
    final isSubmitter =
        _arena.tagAtom[control] == Atoms.button ||
        explicitType == 'submit' ||
        explicitType == 'image';
    onFormSubmit?.call(form, switch (isSubmitter) {
      true => control,
      false => DocumentArena.noNode,
    });
  }

  void _edit(String key, String? character) {
    final node = _focused;
    if (node == DocumentArena.noNode) return;
    final arena = _arena;
    final tag = arena.tagAtom[node];
    final isTextarea = tag == Atoms.textarea;
    final isField = tag == Atoms.input && _isTextType(node);
    if (!isTextarea && !isField) return;
    var value = arena.controls.value(node);
    final before = value;
    switch (key) {
      case 'Backspace':
        if (value.isNotEmpty) value = value.substring(0, value.length - 1);
      case 'Enter':
        if (isTextarea) value = '$value\n';
        if (isField) _submitFormOf(node);
      default:
        if (character != null &&
            character.isNotEmpty &&
            character.codeUnitAt(0) >= 0x20) {
          value = '$value$character';
        }
    }
    if (value == before) return;
    _setValue(node, value);
    arena.controls.markInteracted(node);
    _dispatch(DomEvent(_input, node));
  }

  bool _isTextType(int input) {
    final type = (_arena.attribute(input, Atoms.typeAttr) ?? 'text')
        .toLowerCase();
    return switch (type) {
      'text' ||
      'search' ||
      'email' ||
      'url' ||
      'tel' ||
      'password' ||
      'number' => true,
      _ => false,
    };
  }

  void _setValue(int node, String value) =>
      _arena.controls.setValue(node, value);
}
