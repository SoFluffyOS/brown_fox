import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/interaction/context_menu_target.dart';
import 'package:fluffy_render/src/interaction/editing/editing.dart';
import 'package:fluffy_render/src/interaction/focus_order.dart';
import 'package:fluffy_render/src/interaction/hit_tester.dart';
import 'package:fluffy_render/src/interaction/link_referrer_policy.dart';
import 'package:fluffy_render/src/interaction/pointer_dispatcher.dart';
import 'package:fluffy_render/src/interaction/select_request.dart';
import 'package:fluffy_render/src/interaction/selection/selection.dart';
import 'package:fluffy_render/src/interaction/touch_dispatcher.dart';
import 'package:fluffy_render/src/paint/paint.dart';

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
    _keyPress = atoms.intern('keypress');
    _dblClick = atoms.intern('dblclick');
    _auxClick = atoms.intern('auxclick');
    _focusIn = atoms.intern('focusin');
    _focusOut = atoms.intern('focusout');
    _mouseEnter = atoms.intern('mouseenter');
    _mouseLeave = atoms.intern('mouseleave');
    _name = atoms.intern('name');
    _for = atoms.intern('for');
    _target = atoms.intern('target');
    selection.onChanged = _selectionChanged;
  }

  ScriptHost? _connectedScripts;
  var _takingScriptSelection = false;

  /// Hears the selections the page's scripts make, so they are drawn and
  /// an editing host's caret follows them. Cheap to call on every change.
  void connectScripts() {
    final scripts = document.scripts;
    if (identical(scripts, _connectedScripts)) return;
    _connectedScripts = scripts;
    if (scripts case final SelectionSource source) {
      source.listenForScriptSelection(_scriptSelected);
    }
  }

  void _scriptSelected(BoundaryPoint? anchor, BoundaryPoint? focus) {
    final from = switch (anchor) {
      final point? => _textPointAt(point, start: true),
      null => null,
    };
    final to = switch (focus) {
      final point? => _textPointAt(point, start: false),
      null => null,
    };
    _takingScriptSelection = true;
    switch ((from, to)) {
      case (final start?, final end?):
        selection.select(start, end);
      default:
        selection.clear();
    }
    _takingScriptSelection = false;
  }

  /// The text point a DOM boundary point stands for: in a text node its
  /// offset, between an element's children the nearest text after it, or
  /// before it for the end of a range.
  TextPoint? _textPointAt(BoundaryPoint point, {required bool start}) {
    final arena = _arena;
    final node = point.node;
    if (node == DocumentArena.noNode) return null;
    if (arena.tagAtom[node] == Atoms.text) {
      return TextPoint(node, selection.shownOffset(node, point.offset));
    }
    // Text that is not laid in a line, such as a style sheet's, holds no
    // point.
    final texts = [
      for (final inside in arena.descendants(node))
        if (arena.tagAtom[inside] == Atoms.text && selection.holds(inside))
          inside,
    ];
    if (texts.isEmpty) return null;
    final children = <int>[];
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      children.add(child);
      child = arena.nextSiblingIdx[child];
    }
    bool within(int text, int child) => arena.isInside(text, child);
    final index = point.offset.clamp(0, children.length);
    if (start) {
      for (final text in texts) {
        final after = children.indexWhere((child) => within(text, child));
        if (after >= index) return TextPoint(text, 0);
      }
      final last = texts.last;
      return TextPoint(last, selection.shownOffset(last, 1 << 30));
    }
    for (final text in texts.reversed) {
      final before = children.indexWhere((child) => within(text, child));
      if (before < index) {
        return TextPoint(text, selection.shownOffset(text, 1 << 30));
      }
    }
    return TextPoint(texts.first, 0);
  }

  /// Tells the script engine what the user selected, for `getSelection()`.
  void _selectionChanged(TextPoint? anchor, TextPoint? focus) {
    if (_takingScriptSelection) return;
    final host = switch (document.scripts) {
      final SelectionHost mirror => mirror,
      _ => null,
    };
    if (host == null) return;
    if (anchor == null || focus == null) {
      host.userClearedSelection();
      return;
    }
    host.userSelected(
      anchor.node,
      selection.dataOffset(anchor),
      focus.node,
      selection.dataOffset(focus),
    );
  }

  final FluffyDocument document;

  /// Makes the pointer events of the input this controller turns into
  /// mouse events.
  late final PointerDispatcher pointers = PointerDispatcher(
    _arena,
    _dispatch,
    _chain,
  );

  /// Makes the touch events of the fingers on the page.
  late final TouchDispatcher touches = TouchDispatcher(_arena, _dispatch);

  late final FocusOrder _order = FocusOrder(document.arena, document.styles);

  /// Edits the focused text field.
  late final TextFieldEditor editor = TextFieldEditor(document, (event) {
    _dispatch(event);
    return event;
  });

  /// Edits the focused element with `contenteditable`.
  late final ContentEditor content = ContentEditor(document, (event) {
    _dispatch(event);
    return event;
  });

  /// What the keyboard edits now: the focused field or editing host.
  PageEditor get activeEditor => switch (content.isEditing) {
    true => content,
    false => editor,
  };

  FieldGeometry get _fields => FieldGeometry.of(document.layout);

  /// The text selected on the page outside fields.
  PageSelection get selection => PageSelection.of(document);

  var _selectsText = false;

  /// Whether a press is dragging out a selection, on the page or in a field,
  /// which scrolls the view when the pointer leaves it.
  bool get isDraggingSelection => _selectsText || _dragsField;

  /// Called with the `href` of a clicked link.
  void Function(String href)? onNavigate;

  /// Called with the `href` and `target` of a clicked link. Replaces
  /// [onNavigate] when set.
  void Function(String href, String? target)? onLink;

  /// Called with the `href` of a link opened with the middle button or a
  /// modified click, which a browser shows in a tab behind the current one.
  void Function(String href)? onBackgroundLink;

  /// The `<a>` element whose link [onLink], [onNavigate] or
  /// [onBackgroundLink] is being told about, so the host can read its `rel`
  /// and `referrerpolicy`; [DocumentArena.noNode] at any other time.
  int get followedLink => _followedLink;
  var _followedLink = DocumentArena.noNode;

  void _follow(int link, void Function() tell) {
    _followedLink = link;
    try {
      tell();
    } finally {
      _followedLink = DocumentArena.noNode;
    }
  }

  /// Called with the `href` of the link the pointer moved onto, so a host can
  /// warm up the connection a click would need.
  void Function(String href)? onLinkHover;

  /// Called with the `href` of the link under the pointer whenever it
  /// changes, `null` once the pointer left it, for a status bubble.
  void Function(String? href)? onHoveredLinkChanged;

  /// Called when a `<select>` asks to show its choices; the host shows
  /// them and answers with [chooseOption].
  void Function(SelectRequest request)? onSelectOpen;

  String? _hoveredTitle;

  /// The `title` of the element under the pointer or the nearest ancestor
  /// with one, which a tooltip shows.
  String? get hoveredTitle => _hoveredTitle;

  /// Called when a form was submitted and no script cancelled it, with the
  /// form and the button pressed ([DocumentArena.noNode] for none).
  void Function(int form, int submitter)? onFormSubmit;

  late final int _mouseMove;
  late final int _input;
  late final int _focus;
  late final int _blur;
  late final int _keyUp;
  late final int _keyPress;
  late final int _dblClick;
  late final int _auxClick;
  late final int _focusIn;
  late final int _focusOut;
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

  var _overText = false;

  /// The element with keyboard focus.
  int get focused => _focused;

  /// The element under the pointer.
  int get hovered => _hovered;

  /// The element at ([x], [y]) of the view scrolled to [scrollY]. With
  /// [layOut] off, a point layout has not reached hits nothing rather than
  /// laying the page out there first.
  int hitTest(double x, double y, double scrollY, {bool layOut = true}) {
    // A script can ask about a point that layout has not reached yet.
    if (layOut && document.needsLayoutFor(scrollY + y)) {
      document.pump(
        document.layout.viewportWidth,
        document.layout.viewportHeight,
        visibleBottom: scrollY + y,
      );
    }
    final tester = _hits;
    final hit = tester.hitTest(x, y, scrollY: scrollY);
    _overText = tester.hitText;
    return hit;
  }

  /// The element inside [root] a dialog or popover that opens gives focus
  /// to, or [DocumentArena.noNode].
  int focusDelegate(int root, {bool autofocusOnly = false}) =>
      _order.focusDelegate(root, autofocusOnly: autofocusOnly);

  /// The page's dialogs and popovers, when it has scripts that make them.
  TopLayerHost? get _lightDismiss => switch (document.scripts) {
    final TopLayerHost host => host,
    _ => null,
  };

  /// Whether the page's dialogs and popovers took the Escape key.
  bool _closesTopLayer() {
    if (document.scripts case final TopLayerHost host) {
      return host.hasTopLayer && host.closeRequest();
    }
    return false;
  }

  /// Whether pressing [node] invoked a popover.
  bool _invokes(int node) {
    if (document.scripts case final TopLayerHost host) {
      return host.activateInvoker(node);
    }
    return false;
  }

  /// Gives keyboard focus to [node], or clears it for [DocumentArena.noNode].
  void focusNode(int node) {
    if (node == DocumentArena.noNode) {
      _setFocus(DocumentArena.noNode);
      return;
    }
    final target = _focusableAncestor(node);
    // Nothing there can hold focus, so it stays where it was.
    if (target == DocumentArena.noNode) return;
    // Script shows focus as the user last moved it, as Chrome does: not
    // after a press, unless a key went down since or the element takes
    // typing.
    final shown = !_focusedByPointer || _hadKeyboardEvent || _typesText(target);
    _setFocus(target, visible: shown);
  }

  /// Whether the user last moved focus with the pointer.
  var _focusedByPointer = false;

  /// Whether a key went down since the last press of the pointer.
  var _hadKeyboardEvent = false;

  var _autofocusDone = false;
  var _autofocusScanned = 0;

  /// Focuses the first element with `autofocus` once the document has one,
  /// unless something already took focus. Cheap to call on every change:
  /// only attributes added since the last call are looked at. Returns
  /// whether it moved focus.
  bool autofocus() {
    if (_autofocusDone) return false;
    if (_focused != DocumentArena.noNode) {
      _autofocusDone = true;
      return false;
    }
    final arena = _arena;
    final atom = arena.atoms.lookup('autofocus');
    final count = arena.attrCount;
    final from = _autofocusScanned;
    _autofocusScanned = count;
    if (atom < 0) return false;
    var present = false;
    for (var slot = from; slot < count && !present; slot++) {
      present = arena.attrName[slot] == atom;
    }
    if (!present) return false;
    for (final node in arena.descendants(0)) {
      final candidate =
          arena.isElement(node) &&
          arena.hasAttribute(node, atom) &&
          _order.isFocusable(node);
      if (!candidate) continue;
      _autofocusDone = true;
      _setFocus(node);
      return true;
    }
    return false;
  }

  /// Clicks [node] as a script's `element.click()` does.
  void clickNode(int node) => _click(node);

  /// Scrolls the innermost box under the pointer that can move by [dx] and
  /// [dy]. Returns whether one did, so the page scrolls only when none does.
  bool wheel(double x, double y, double scrollY, double dx, double dy) {
    final engine = document.layout;
    // What is past the laid out page holds no box that scrolls yet: the
    // page scrolls, and its frames lay that part out a slice at a time,
    // where laying it out here held the wheel for the whole restyle.
    var cursor = hitTest(x, y, scrollY, layOut: false);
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

  var _lastPressed = DocumentArena.noNode;

  /// The scroll box the keyboard scrolls by ([dx], [dy]): the innermost one
  /// that can still move that way around the focused element, or else
  /// around the element pressed last, or else the one under the pointer.
  /// [DocumentArena.noNode] stands for the page.
  int scrollerFor(double dx, double dy) {
    for (final start in [_focused, _lastPressed, _hovered]) {
      if (start == DocumentArena.noNode || !_arena.isConnected(start)) {
        continue;
      }
      return _scrollerFrom(start, dx, dy);
    }
    return DocumentArena.noNode;
  }

  int _scrollerFrom(int start, double dx, double dy) {
    final engine = document.layout;
    var cursor = start;
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      final tag = _arena.tagAtom[cursor];
      if (tag == Atoms.html || tag == Atoms.body) break;
      final style = engine.style(cursor);
      final scrollsX =
          style.overflowX == Kw.auto || style.overflowX == Kw.scroll;
      final scrollsY =
          style.overflowY == Kw.auto || style.overflowY == Kw.scroll;
      final current = engine.scrollOf(cursor);
      final range = engine.scrollRange(cursor);
      final roomX = switch (dx) {
        > 0 => current.dx < range.right,
        < 0 => current.dx > range.left,
        _ => false,
      };
      final roomY = switch (dy) {
        > 0 => current.dy < range.bottom,
        < 0 => current.dy > range.top,
        _ => false,
      };
      if ((scrollsX && roomX) || (scrollsY && roomY)) return cursor;
      cursor = _arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  /// Scrolls the box [node] by ([dx], [dy]); returns whether it moved.
  bool scrollBox(int node, double dx, double dy) {
    final engine = document.layout;
    final current = engine.scrollOf(node);
    final moved = engine.setScroll(node, current.dx + dx, current.dy + dy);
    if (moved) document.notifyChanged();
    return moved;
  }

  /// How far the box [node] is scrolled, the offsets it can take (see
  /// [LayoutEngine.scrollRange]), and how big its view is, for keys that
  /// scroll by a page or to an end.
  ({ui.Offset scroll, ui.Rect range, double height}) scrollerMetrics(
    int node,
  ) {
    final engine = document.layout;
    return (
      scroll: engine.scrollOf(node),
      range: engine.scrollRange(node),
      height: engine.height(node),
    );
  }

  /// Input held while a script task of the page is stopped half-way.
  var _heldInput = 0;

  /// Holds input that reaches the page while one of its script tasks is
  /// stopped half-way: [replay] delivers it, in order with the rest, once
  /// the task is done, as a browser queues input behind a long task.
  /// Returns whether it was held.
  bool holdsInput(void Function() replay) {
    if (document.scripts case final TaskHost tasks when tasks.isBusy) {
      _heldInput++;
      tasks.whenIdle(() {
        _heldInput--;
        replay();
      });
      return true;
    }
    return false;
  }

  /// Moves the pointer. Returns the cursor keyword of the element below it.
  /// [input] says which device moved and [buttons] what it holds down.
  int pointerMove(
    double x,
    double y,
    double scrollY, {
    PointerInput input = PointerInput.mouse,
    int buttons = 0,
    int modifiers = 0,
  }) {
    // A move after a held press waits with it, so a drag starts in order.
    void replay() {
      pointerMove(
        x,
        y,
        scrollY,
        input: input,
        buttons: buttons,
        modifiers: modifiers,
      );
    }

    if (_heldInput > 0 && holdsInput(replay)) return Kw.auto;
    if (_dragsField) _dragFieldTo(x, y, scrollY);
    if (_selectsText) _dragSelectionTo(x, y, scrollY);
    final node = pointers.target(input, hitTest(x, y, scrollY));
    final overText = _overText;
    if (node != DocumentArena.noNode) {
      pointers.raw(input, node, x, y, buttons: buttons, modifiers: modifiers);
    }
    pointers.boundary(
      input,
      node,
      x,
      y,
      buttons: buttons,
      modifiers: modifiers,
    );
    _setHover(node, x, y, buttons: buttons, modifiers: modifiers);
    if (node == DocumentArena.noNode) return Kw.auto;
    final leftOut = pointers.move(
      input,
      node,
      x,
      y,
      buttons: buttons,
      modifiers: modifiers,
    );
    if (!leftOut) {
      _dispatch(
        DomEvent(
          _mouseMove,
          node,
          clientX: x,
          clientY: y,
          buttons: buttons,
          modifiers: modifiers,
        ),
      );
    }
    final style = document.styles.styleOf(node);
    final cursor = style.keywordOf(Prop.cursor);
    if (cursor != Kw.auto) return cursor;
    // `auto` is the text cursor over text that can be selected.
    final selectable = style.keywordOf(Prop.userSelect) != Kw.none;
    return switch (overText && selectable) {
      true => Kw.text,
      false => Kw.auto,
    };
  }

  void pointerLeave() {
    pointers.boundary(PointerInput.mouse, DocumentArena.noNode, 0, 0);
    _setHover(DocumentArena.noNode, 0, 0);
  }

  /// A button pressed at ([x], [y]). [clickCount] says whether this is the
  /// first, second or third press of a quick series: in a text field the
  /// second selects a word and the third the line. With [extend], as a
  /// shift press, the selection of a focused field grows to the press.
  void pointerDown(
    double x,
    double y,
    double scrollY, {
    int button = 0,
    int clickCount = 1,
    int modifiers = 0,
    int buttons = 0,
    bool extend = false,
    PointerInput input = PointerInput.mouse,
  }) {
    final held = holdsInput(
      () => pointerDown(
        x,
        y,
        scrollY,
        button: button,
        clickCount: clickCount,
        modifiers: modifiers,
        buttons: buttons,
        extend: extend,
        input: input,
      ),
    );
    if (held) return;
    _hadKeyboardEvent = false;
    final node = pointers.target(input, hitTest(x, y, scrollY));
    _pressed = node;
    _lastPressed = node;
    _dragsField = false;
    _selectsText = false;
    if (node == DocumentArena.noNode) {
      _setFocus(DocumentArena.noNode);
      if (button == 0) _pressText(x, y, scrollY, clickCount, extend: extend);
      return;
    }
    _setActive(node, true);
    final leftOut = pointers.press(
      input,
      node,
      x,
      y,
      button: button,
      buttons: buttons,
      modifiers: modifiers,
    );
    _lightDismiss?.pointerPressed(node, primary: button == 0, x: x, y: y);
    final down = DomEvent(
      _arena.atoms.intern('mousedown'),
      node,
      clientX: x,
      clientY: y,
      button: button,
      detail: clickCount,
      modifiers: modifiers,
      buttons: buttons,
    );
    if (!leftOut) _dispatch(down);
    final focusable = _focusableAncestor(node);
    // A cancelled pointerdown or mousedown keeps focus and the caret where
    // they were.
    if (leftOut || down.defaultPrevented) return;
    _focusedByPointer = true;
    _setFocus(focusable, visible: _typesText(focusable));
    final pressesField =
        button == 0 && editor.isEditing && focusable == editor.node;
    if (pressesField) {
      selection.clear();
      _pressField(focusable, x, y, scrollY, clickCount, extend: extend);
      return;
    }
    final pressesControl =
        focusable != DocumentArena.noNode && _isFormControl(focusable);
    if (button != 0 || pressesControl) return;
    _pressText(x, y, scrollY, clickCount, extend: extend);
  }

  bool _isFormControl(int node) => switch (_arena.tagAtom[node]) {
    Atoms.input || Atoms.button || Atoms.select || Atoms.textarea => true,
    _ => false,
  };

  /// A press on the page's text: places a caret to drag a selection from,
  /// selects a word on a double click and a paragraph on a triple one, or
  /// with [extend] grows the selection to the press.
  void _pressText(
    double x,
    double y,
    double scrollY,
    int clickCount, {
    required bool extend,
  }) {
    final point = selection.pointAt(x, y, scrollY, nearest: extend);
    if (point == null) {
      selection.clear();
      _selectsText = true;
      return;
    }
    if (!selection.isSelectable(point.node)) {
      selection.clear();
      return;
    }
    switch (clickCount) {
      case 1 when extend:
        selection.extendTo(point);
        _selectsText = true;
      case 1:
        selection.select(point, point);
        _selectsText = true;
      case 2:
        selection.selectWordAt(point);
      default:
        selection.selectParagraphAt(point);
    }
  }

  void _dragSelectionTo(double x, double y, double scrollY) {
    final point = selection.pointAt(x, y, scrollY, nearest: true);
    if (point == null) return;
    if (selection.anchor == null) {
      selection.select(point, point);
      return;
    }
    selection.extendTo(point);
  }

  var _dragsField = false;

  void _pressField(
    int field,
    double x,
    double y,
    double scrollY,
    int clickCount, {
    required bool extend,
  }) {
    final offset = _fieldOffsetAt(field, x, y, scrollY);
    switch (clickCount) {
      case 1:
        editor.placeCaret(offset, extend: extend);
        _dragsField = true;
      case 2:
        editor.selectWord(offset);
      default:
        editor.selectLine(offset);
    }
  }

  void _dragFieldTo(double x, double y, double scrollY) {
    final field = editor.node;
    if (field == DocumentArena.noNode) {
      _dragsField = false;
      return;
    }
    editor.placeCaret(_fieldOffsetAt(field, x, y, scrollY), extend: true);
  }

  int _fieldOffsetAt(int field, double x, double y, double scrollY) {
    final box = document.layout.borderBoxInDocument(field);
    return _fields.offsetAt(field, x - box.left, y + scrollY - box.top);
  }

  /// The caret of the focused text field in document coordinates, for an
  /// input method to put its candidate window by, or `null`.
  ({double left, double top, double width, double height})? get caretRect {
    if (content.isEditing) {
      final focus = selection.focus;
      final caret = switch (focus) {
        final point? => selection.caretRect(point),
        null => null,
      };
      if (caret == null) return null;
      return (
        left: caret.left,
        top: caret.top,
        width: caret.width,
        height: caret.height,
      );
    }
    final field = editor.node;
    if (field == DocumentArena.noNode) return null;
    final box = document.layout.borderBoxInDocument(field);
    final caret = _fields
        .caretRect(field, editor.selection.extent)
        .shift(box.topLeft);
    return (
      left: caret.left,
      top: caret.top,
      width: caret.width,
      height: caret.height,
    );
  }

  /// The border box of the focused text field in document coordinates.
  ({double left, double top, double width, double height})? get fieldRect {
    final field = activeEditor.node;
    if (field == DocumentArena.noNode) return null;
    final box = document.layout.borderBoxInDocument(field);
    return (left: box.left, top: box.top, width: box.width, height: box.height);
  }

  void pointerUp(
    double x,
    double y,
    double scrollY, {
    int button = 0,
    bool background = false,
    int clickCount = 1,
    int modifiers = 0,
    PointerInput input = PointerInput.mouse,
  }) {
    final held = holdsInput(
      () => pointerUp(
        x,
        y,
        scrollY,
        button: button,
        background: background,
        clickCount: clickCount,
        modifiers: modifiers,
        input: input,
      ),
    );
    if (held) return;
    if (_dragsField) _dragFieldTo(x, y, scrollY);
    _dragsField = false;
    final selected = _selectsText && !selection.isEmpty;
    _selectsText = false;
    final node = pointers.target(input, hitTest(x, y, scrollY));
    final pressed = _pressed;
    _pressed = DocumentArena.noNode;
    if (pressed != DocumentArena.noNode) _setActive(pressed, false);
    if (node == DocumentArena.noNode) {
      pointers.endPress(input, x, y, modifiers: modifiers);
      return;
    }
    final leftOut = pointers.release(
      input,
      node,
      x,
      y,
      button: button,
      modifiers: modifiers,
    );
    if (!leftOut) {
      _dispatch(
        DomEvent(
          _arena.atoms.intern('mouseup'),
          node,
          clientX: x,
          clientY: y,
          button: button,
          detail: clickCount,
          modifiers: modifiers,
        ),
      );
    }
    _lightDismiss?.pointerReleased(node, primary: button == 0, x: x, y: y);
    final released = pointers.endPress(input, x, y, modifiers: modifiers);
    _clickAfterUp(
      pressed,
      node,
      x,
      y,
      button: button,
      background: background,
      clickCount: clickCount,
      modifiers: modifiers,
      selected: selected,
    );
    if (!released) return;
    // What the pointer was held to no longer decides what it is over.
    final under = hitTest(x, y, scrollY);
    pointers.boundary(input, under, x, y, button: button, modifiers: modifiers);
    _setHover(under, x, y, modifiers: modifiers);
  }

  void _clickAfterUp(
    int pressed,
    int node,
    double x,
    double y, {
    required int button,
    required bool background,
    required int clickCount,
    required int modifiers,
    required bool selected,
  }) {
    if (pressed == DocumentArena.noNode) return;
    final common = _commonAncestor(pressed, node);
    if (button != 0 && common != DocumentArena.noNode) {
      _dispatch(
        DomEvent(
          _auxClick,
          common,
          clientX: x,
          clientY: y,
          button: button,
          detail: clickCount,
          modifiers: modifiers,
        ),
      );
    }
    final opensBehind = button == 1 || (button == 0 && background);
    if (opensBehind) {
      if (common == DocumentArena.noNode) return;
      final link = _linkElementAt(common);
      if (link == DocumentArena.noNode) return;
      final href = _arena.attribute(link, Atoms.hrefAttr);
      if (href == null) return;
      _follow(link, () => onBackgroundLink?.call(href));
      return;
    }
    if (button != 0) return;
    final target = common;
    if (target == DocumentArena.noNode) return;
    // A drag that selected text in a link selects it rather than follows it.
    if (selected && _linkAt(target) != null) return;
    _click(
      target,
      x: x,
      y: y,
      button: button,
      detail: clickCount,
      modifiers: modifiers,
    );
    if (clickCount == 2) {
      _dispatch(
        DomEvent(
          _dblClick,
          target,
          clientX: x,
          clientY: y,
          detail: 2,
          modifiers: modifiers,
        ),
      );
    }
    final activation = _activationTarget(target);
    final isControl =
        activation != DocumentArena.noNode &&
        _arena.tagAtom[activation] == Atoms.input;
    if (isControl) _arena.controls.markInteracted(activation);
  }

  final Map<int, int> _touchActions = {};

  /// What the `touch-action` of the elements from the one at ([x], [y]) up
  /// leaves a touch there to do, as [TouchAction] bits: what every one of
  /// them allows.
  int touchActionAt(double x, double y, double scrollY) {
    final node = hitTest(x, y, scrollY);
    var allowed = TouchAction.all;
    for (final element in _chain(node)) {
      final atom = document.styles.styleOf(element).rawAtom(Prop.touchAction);
      if (atom < 0) continue;
      allowed &= _touchActions.putIfAbsent(
        atom,
        () => TouchAction.parse(_arena.atoms.resolve(atom)),
      );
      if (allowed == TouchAction.none) break;
    }
    return allowed;
  }

  /// A finger touched the page at ([x], [y]). Its pointer events and its
  /// `touchstart` go out now; the mouse events of a tap wait for
  /// [touchUp], as in a browser, so a touch that turns into a scroll never
  /// presses anything. Returns whether `touchstart` was cancelled, which
  /// keeps the page from scrolling.
  bool touchDown(
    PointerInput input,
    double x,
    double y,
    double scrollY, {
    int modifiers = 0,
  }) {
    final held = holdsInput(
      () => touchDown(input, x, y, scrollY, modifiers: modifiers),
    );
    if (held) return false;
    final node = hitTest(x, y, scrollY);
    if (node == DocumentArena.noNode) return false;
    _pressed = node;
    _setActive(node, true);
    pointers.touchDown(input, node, x, y, modifiers: modifiers);
    return touches.start(input, node, x, y, modifiers: modifiers);
  }

  /// The finger moved while down. [cancelable] is `false` once the browser
  /// scrolls with it. Returns whether `touchmove` was cancelled, which
  /// keeps the browser from starting a scroll.
  bool touchMove(
    PointerInput input,
    double x,
    double y,
    double scrollY, {
    int modifiers = 0,
    bool cancelable = true,
  }) {
    // A move after a held touch waits with it, so they arrive in order.
    void replay() {
      touchMove(
        input,
        x,
        y,
        scrollY,
        modifiers: modifiers,
        cancelable: cancelable,
      );
    }

    if (_heldInput > 0 && holdsInput(replay)) return false;
    if (_pressed == DocumentArena.noNode) return false;
    final node = pointers.target(input, hitTest(x, y, scrollY));
    if (node == DocumentArena.noNode) return false;
    pointers.touchMove(input, node, x, y, modifiers: modifiers);
    return touches.move(
      input,
      x,
      y,
      cancelable: cancelable,
      modifiers: modifiers,
    );
  }

  /// The finger moved after the browser took the touch for a scroll: the
  /// page hears `touchmove` that cannot be cancelled and no pointer event.
  void touchScrolled(
    PointerInput input,
    double x,
    double y,
    double scrollY, {
    int modifiers = 0,
  }) {
    final held = holdsInput(
      () => touchScrolled(input, x, y, scrollY, modifiers: modifiers),
    );
    if (held) return;
    touches.move(input, x, y, cancelable: false, modifiers: modifiers);
  }

  /// The finger lifted. A [tap] goes on to the mouse events and the click
  /// that a tap stands for. After a scroll, [scrolled] leaves out the
  /// pointer events the browser already ended and the touch ends alone.
  void touchUp(
    PointerInput input,
    double x,
    double y,
    double scrollY, {
    required bool tap,
    int modifiers = 0,
    int clickCount = 1,
    bool background = false,
    bool extend = false,
    bool scrolled = false,
  }) {
    final held = holdsInput(
      () => touchUp(
        input,
        x,
        y,
        scrollY,
        tap: tap,
        modifiers: modifiers,
        clickCount: clickCount,
        background: background,
        extend: extend,
        scrolled: scrolled,
      ),
    );
    if (held) return;
    if (scrolled) {
      touches.end(input, x, y, cancelable: false, modifiers: modifiers);
      cancelPress();
      return;
    }
    final pressed = _pressed;
    final node = pointers.target(input, hitTest(x, y, scrollY));
    final target = switch (node == DocumentArena.noNode) {
      true => pressed,
      false => node,
    };
    final pointerLeftOut = switch (target == DocumentArena.noNode) {
      true => false,
      false => pointers.touchUp(input, target, x, y, modifiers: modifiers),
    };
    final tapLeftOut = touches.end(
      input,
      x,
      y,
      cancelable: true,
      modifiers: modifiers,
    );
    // A cancelled touchstart or touchend means no mouse events and no click.
    if (!tap || tapLeftOut || pressed == DocumentArena.noNode) {
      cancelPress();
      return;
    }
    final compat = PointerInput.compatibility(leftOut: pointerLeftOut);
    pointerMove(x, y, scrollY, input: compat, modifiers: modifiers);
    pointerDown(
      x,
      y,
      scrollY,
      clickCount: clickCount,
      modifiers: modifiers,
      buttons: 1,
      extend: extend,
      input: compat,
    );
    pointerUp(
      x,
      y,
      scrollY,
      background: background,
      clickCount: clickCount,
      modifiers: modifiers,
      input: compat,
    );
  }

  /// The browser took the touch for itself: the page hears
  /// `pointercancel` and no tap follows. A [scroll] leaves the touch events
  /// running, as the browser does; any other cancel ends them with
  /// `touchcancel`.
  void touchCancel(
    PointerInput input,
    double x,
    double y,
    double scrollY, {
    int modifiers = 0,
    bool scroll = false,
  }) {
    final held = holdsInput(
      () => touchCancel(
        input,
        x,
        y,
        scrollY,
        modifiers: modifiers,
        scroll: scroll,
      ),
    );
    if (held) return;
    final node = pointers.target(input, _pressed);
    // A cancelled pointer has no position, as in a browser.
    if (node != DocumentArena.noNode) {
      pointers.touchCancel(input, node, 0, 0, modifiers: modifiers);
    }
    if (!scroll) touches.cancel(input, modifiers: modifiers);
    cancelPress();
  }

  /// Forgets the press in progress without a click, as when a touch turns
  /// into a scroll.
  void cancelPress() {
    if (holdsInput(cancelPress)) return;
    final pressed = _pressed;
    _pressed = DocumentArena.noNode;
    if (pressed != DocumentArena.noNode) _setActive(pressed, false);
  }

  /// A key press: dispatches `keydown`, then moves focus on Tab (backwards
  /// with [shift]) or edits the focused text field.
  void keyDown(String key, {String? character, bool shift = false}) {
    final modifiers = switch (shift) {
      true => DomEvent.shiftKey,
      false => 0,
    };
    final prevented = dispatchKeyDown(
      key,
      modifiers: modifiers,
      character: character,
    );
    if (!prevented) {
      final handled = keyDefault(key, modifiers: modifiers);
      if (!handled) _typeCharacter(key, character);
    }
    dispatchKeyUp(key, modifiers: modifiers);
  }

  /// Dispatches a `copy`, `cut` or `paste` event at the focused element or
  /// the body. Returns whether a listener cancelled it, which leaves the
  /// clipboard and the page alone.
  bool dispatchClipboardEvent(String type) {
    final target = keyTarget;
    if (target == DocumentArena.noNode) return false;
    final event = DomEvent(_arena.atoms.intern(type), target);
    _dispatch(event);
    return event.defaultPrevented;
  }

  /// The element key events go to: the focused one, or the body.
  int get keyTarget => switch (_focused == DocumentArena.noNode) {
    true => document.byTag('body'),
    false => _focused,
  };

  /// Dispatches `keydown` (and `keypress` for a key that types) at the
  /// focused element. Returns whether a listener cancelled it, in which case
  /// the key does nothing more.
  bool dispatchKeyDown(
    String key, {
    String code = '',
    int modifiers = 0,
    bool repeat = false,
    String? character,
  }) {
    _hadKeyboardEvent = true;
    final target = keyTarget;
    if (target == DocumentArena.noNode) return false;
    final event = DomEvent(
      Atoms.keydown,
      target,
      key: key,
      code: code,
      modifiers: modifiers,
      repeat: repeat,
      isComposing: activeEditor.isComposing,
    );
    _dispatch(event);
    if (event.defaultPrevented) return true;
    final chord = modifiers & (DomEvent.ctrlKey | DomEvent.metaKey) != 0;
    final types =
        !chord &&
        (key == 'Enter' ||
            (character != null &&
                character.isNotEmpty &&
                character.codeUnitAt(0) >= 0x20));
    if (!types) return false;
    final press = DomEvent(
      _keyPress,
      keyTarget,
      key: key,
      code: code,
      modifiers: modifiers,
      repeat: repeat,
    );
    _dispatch(press);
    return press.defaultPrevented;
  }

  void dispatchKeyUp(String key, {String code = '', int modifiers = 0}) {
    final target = keyTarget;
    if (target == DocumentArena.noNode) return;
    _dispatch(
      DomEvent(
        _keyUp,
        target,
        key: key,
        code: code,
        modifiers: modifiers,
        isComposing: activeEditor.isComposing,
      ),
    );
  }

  /// What a key does when no listener cancelled it, apart from text
  /// editing: Tab moves focus, Enter submits from a field and follows a
  /// focused link, Enter and Space press a focused button, Space toggles a
  /// focused checkbox. Returns whether the key did something.
  bool keyDefault(String key, {int modifiers = 0}) {
    final shift = modifiers & DomEvent.shiftKey != 0;
    final focused = _focused;
    switch (key) {
      case 'Escape' when _closesTopLayer():
        return true;
      case 'Tab':
        final next = _order.next(focused, backwards: shift);
        _focusedByPointer = false;
        _setFocus(next, keyboard: true);
        return true;
      case 'Enter' when editor.isEditing && !editor.isMultiline:
        if (editor.isComposing) return false;
        editor.commitChange();
        _submitImplicitly(editor.node);
        return true;
      case 'Enter' when editor.isEditing:
        if (editor.isComposing) return false;
        editor.insert('\n', inputType: 'insertLineBreak');
        return true;
      case 'Enter' when content.isEditing:
        if (content.isComposing) return false;
        content.insertLineBreak();
        return true;
      case 'Enter' || ' ' when _pressesOnKey(focused, key):
        _click(focused);
        return true;
      case 'ArrowDown' || 'ArrowUp' when _isSelect(focused):
        final alt = modifiers & DomEvent.altKey != 0;
        if (alt) {
          openSelect(focused);
          return true;
        }
        stepSelect(focused, forward: key == 'ArrowDown');
        return true;
      case ' ' || 'Enter' when _isSelect(focused):
        openSelect(focused);
        return true;
    }
    return false;
  }

  bool _isSelect(int node) =>
      node != DocumentArena.noNode && _arena.tagAtom[node] == Atoms.select;

  /// Whether [key] activates [node]: Enter follows a link or presses a
  /// button, Space presses a button or ticks a box.
  bool _pressesOnKey(int node, String key) {
    if (node == DocumentArena.noNode) return false;
    final tag = _arena.tagAtom[node];
    final type = _fields.inputType(node);
    final isButton =
        tag == Atoms.button ||
        (tag == Atoms.input &&
            (type == 'submit' ||
                type == 'button' ||
                type == 'reset' ||
                type == 'image'));
    final isToggle =
        tag == Atoms.input && (type == 'checkbox' || type == 'radio');
    final isLink = tag == Atoms.a && _arena.hasAttribute(node, Atoms.hrefAttr);
    return switch (key) {
      'Enter' => isButton || isLink,
      _ => isButton || isToggle,
    };
  }

  void _typeCharacter(String key, String? character) {
    final editing = activeEditor;
    if (!editing.isEditing) return;
    switch (key) {
      case 'Backspace':
        editing.delete(TextUnit.character, forward: false);
      case 'Delete':
        editing.delete(TextUnit.character, forward: true);
      default:
        final printable =
            character != null &&
            character.isNotEmpty &&
            character.codeUnitAt(0) >= 0x20;
        if (printable) editing.insert(character);
    }
  }

  /// Submits the form of [field] as Enter in it does: through its first
  /// submit button when it has one, so the button's click handlers run.
  void _submitImplicitly(int field) {
    final form = _formOf(field);
    if (form == DocumentArena.noNode) return;
    for (final node in _arena.descendants(form)) {
      final tag = _arena.tagAtom[node];
      final type = (_arena.attribute(node, Atoms.typeAttr) ?? '').toLowerCase();
      final submits =
          (tag == Atoms.button && (type.isEmpty || type == 'submit')) ||
          (tag == Atoms.input && (type == 'submit' || type == 'image'));
      if (!submits) continue;
      if (_isDisabled(node)) return;
      _click(node);
      return;
    }
    _submitFormOf(field);
  }

  void _setHover(
    int node,
    double x,
    double y, {
    int buttons = 0,
    int modifiers = 0,
  }) {
    if (node == _hovered) return;
    final previous = _chain(_hovered);
    final next = _chain(node);
    final old = _hovered;
    _hovered = node;
    var changed = false;
    for (final element in previous) {
      if (next.contains(element)) continue;
      _arena.stateFlags[element] &= ~StateFlags.hover;
      _markState(element, StateFlags.hover);
      changed = true;
    }
    for (final element in next) {
      if (previous.contains(element)) continue;
      _arena.stateFlags[element] |= StateFlags.hover;
      _markState(element, StateFlags.hover);
      changed = true;
    }
    DomEvent boundary(
      int type,
      int at,
      int related, {
      required bool bubbles,
    }) => DomEvent(
      type,
      at,
      clientX: x,
      clientY: y,
      bubbles: bubbles,
      cancelable: bubbles,
      relatedTarget: related,
      buttons: buttons,
      modifiers: modifiers,
    );
    if (old != DocumentArena.noNode) {
      _dispatch(boundary(Atoms.mouseout, old, node, bubbles: true));
      for (final element in previous) {
        if (next.contains(element)) continue;
        _dispatch(boundary(_mouseLeave, element, node, bubbles: false));
      }
    }
    if (node != DocumentArena.noNode) {
      _dispatch(boundary(Atoms.mouseover, node, old, bubbles: true));
      for (final element in next.reversed) {
        if (previous.contains(element)) continue;
        _dispatch(boundary(_mouseEnter, element, old, bubbles: false));
      }
    }
    if (changed) document.notifyChanged();
    _reportLinkHover(node);
  }

  int _hoveredLink = DocumentArena.noNode;

  /// Tells [onLinkHover] and [onHoveredLinkChanged] about the link around
  /// [node] when it is a new one, and finds the title to show.
  void _reportLinkHover(int node) {
    _hoveredTitle = _titleAt(node);
    final link = _linkElementAt(node);
    if (link == _hoveredLink) return;
    _hoveredLink = link;
    final href = switch (link == DocumentArena.noNode) {
      true => null,
      false => _arena.attribute(link, Atoms.hrefAttr),
    };
    onHoveredLinkChanged?.call(href);
    if (href != null) onLinkHover?.call(href);
  }

  int _linkElementAt(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      final isLink =
          _arena.tagAtom[cursor] == Atoms.a &&
          _arena.hasAttribute(cursor, Atoms.hrefAttr);
      if (isLink) return cursor;
      cursor = _arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  late final int _title = _arena.atoms.intern('title');

  String? _titleAt(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      // An empty title hides the ones around it, as in browsers.
      if (_arena.attribute(cursor, _title) case final title?) {
        return switch (title.trim().isEmpty) {
          true => null,
          false => title,
        };
      }
      cursor = _arena.flatParent(cursor);
    }
    return null;
  }

  /// Dispatches `contextmenu` at the point and says what a menu there can
  /// act on, or `null` when a listener cancelled it to show its own.
  ContextMenuTarget? contextMenuAt(
    double x,
    double y,
    double scrollY, {
    int modifiers = 0,
  }) {
    final node = hitTest(x, y, scrollY);
    final target = switch (node == DocumentArena.noNode) {
      true => document.byTag('body'),
      false => node,
    };
    if (target == DocumentArena.noNode) return const ContextMenuTarget();
    final event = DomEvent(
      _arena.atoms.intern('contextmenu'),
      target,
      clientX: x,
      clientY: y,
      button: 2,
      buttons: 2,
      modifiers: modifiers,
    );
    _dispatch(event);
    if (event.defaultPrevented) return null;
    final editing = activeEditor;
    final editable =
        editing.isEditing && _focusableAncestor(target) == editing.node;
    final image = switch (_arena.tagAtom[target] == Atoms.img) {
      true => _arena.attribute(target, Atoms.srcAttr),
      false => null,
    };
    final link = _linkElementAt(target);
    return ContextMenuTarget(
      link: switch (link) {
        DocumentArena.noNode => null,
        _ => _arena.attribute(link, Atoms.hrefAttr),
      },
      linkReferrerPolicy: referrerPolicyOf(_arena, link),
      image: image,
      editable: editable,
      selectedText: switch (editable) {
        true => editing.selectedText,
        false => selection.text,
      },
    );
  }

  void _setActive(int node, bool active) {
    for (final element in _chain(node)) {
      switch (active) {
        case true:
          _arena.stateFlags[element] |= StateFlags.active;
        case false:
          _arena.stateFlags[element] &= ~StateFlags.active;
      }
      _markState(element, StateFlags.active);
    }
    document.notifyChanged();
  }

  /// Moves focus to [node]. Focus a pointer gave shows only on fields that
  /// take typing, as browsers draw `:focus-visible`.
  void _setFocus(int node, {bool visible = true, bool keyboard = false}) {
    if (node == _focused) return;
    final old = _focused;
    // Leaving a field commits it: `change` comes before `blur`.
    editor.end();
    content.end();
    _focused = node;
    if (old != DocumentArena.noNode) {
      _arena.stateFlags[old] &= ~(StateFlags.focus | StateFlags.focusVisible);
      _markState(old, StateFlags.focus | StateFlags.focusVisible);
      _setFocusWithin(old, false);
      _dispatch(DomEvent(_blur, old, bubbles: false, cancelable: false));
      _dispatch(DomEvent(_focusOut, old, cancelable: false));
    }
    if (node != DocumentArena.noNode) {
      _arena.stateFlags[node] |= switch (visible) {
        true => StateFlags.focus | StateFlags.focusVisible,
        false => StateFlags.focus,
      };
      _markState(node, StateFlags.focus | StateFlags.focusVisible);
      _setFocusWithin(node, true);
      if (_focused == node) editor.begin(node, selectAll: keyboard);
      if (_focused == node && ContentEditor.isHost(_arena, node)) {
        content.begin(node);
      }
      _dispatch(DomEvent(_focus, node, bubbles: false, cancelable: false));
      _dispatch(DomEvent(_focusIn, node, cancelable: false));
    }
    document.notifyChanged();
  }

  /// Sets or clears `:focus-within` on [node] and its flat-tree ancestors.
  void _setFocusWithin(int node, bool within) {
    for (final element in _chain(node)) {
      final had = _arena.stateFlags[element] & StateFlags.focusWithin != 0;
      if (had == within) continue;
      switch (within) {
        case true:
          _arena.stateFlags[element] |= StateFlags.focusWithin;
        case false:
          _arena.stateFlags[element] &= ~StateFlags.focusWithin;
      }
      document.styles.stateChanged(element, StateFlags.focusWithin);
    }
  }

  bool _typesText(int node) {
    if (node == DocumentArena.noNode) return false;
    return switch (_arena.tagAtom[node]) {
      Atoms.textarea => true,
      Atoms.input => _isTextType(node),
      _ => ContentEditor.isHost(_arena, node),
    };
  }

  /// Flags what the change of the [states] bits of [node] restyles, and
  /// its paint, which draws a pressed or focused control.
  void _markState(int node, int states) {
    for (var bit = 1; bit <= states; bit <<= 1) {
      if (states & bit != 0) document.styles.stateChanged(node, bit);
    }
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
    final host = document.scripts ?? document.scriptsForEvent?.call(event);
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
    final link = _linkElementAt(target);
    if (link == DocumentArena.noNode) return null;
    return _arena.attribute(link, Atoms.hrefAttr);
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
          tag == Atoms.select ||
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
  void _click(
    int target, {
    double x = 0,
    double y = 0,
    int button = 0,
    int detail = 1,
    int modifiers = 0,
  }) {
    if (_isDisabledControl(target)) return;
    final activation = _activationTarget(target);
    final undo = _preActivate(activation);
    final click = DomEvent(
      Atoms.click,
      target,
      clientX: x,
      clientY: y,
      button: button,
      detail: detail,
      modifiers: modifiers,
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
      _follow(activation, () {
        switch (onLink) {
          case final link?:
            link(href, arena.attribute(activation, _target));
          case null:
            onNavigate?.call(href);
        }
      });
      return;
    }
    if ((tag == Atoms.input || tag == Atoms.button) && _invokes(activation)) {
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
    if (tag == Atoms.select) {
      openSelect(activation);
      return;
    }
    if (tag == Atoms.summary) _toggleDetails(activation);
  }

  late final int _label = _arena.atoms.intern('label');
  late final int _multiple = _arena.atoms.intern('multiple');

  /// The options of [select] in order, with the groups they are in.
  List<SelectChoice> selectChoices(int select) {
    final arena = _arena;
    final choices = <SelectChoice>[];
    var anySelected = false;
    for (final node in arena.descendants(select)) {
      if (arena.tagAtom[node] != Atoms.option) continue;
      final parent = arena.parentIdx[node];
      final inGroup = arena.tagAtom[parent] == Atoms.optgroup;
      final selected = arena.controls.isSelected(node);
      anySelected = anySelected || selected;
      final label =
          arena.attribute(node, _label) ??
          arena.textContent(node).replaceAll(RegExp(r'\s+'), ' ').trim();
      choices.add(
        SelectChoice(
          option: node,
          label: label,
          selected: selected,
          disabled:
              arena.hasAttribute(node, Atoms.disabled) ||
              (inGroup && arena.hasAttribute(parent, Atoms.disabled)),
          group: switch (inGroup) {
            true => arena.attribute(parent, _label),
            false => null,
          },
        ),
      );
    }
    // A select with nothing chosen shows its first option as chosen.
    if (!anySelected && choices.isNotEmpty) {
      final first = choices.first;
      choices[0] = SelectChoice(
        option: first.option,
        label: first.label,
        selected: true,
        disabled: first.disabled,
        group: first.group,
      );
    }
    return choices;
  }

  /// Asks the host to show [select]'s choices.
  void openSelect(int select) {
    final open = onSelectOpen;
    if (open == null || _isDisabled(select)) return;
    if (_arena.hasAttribute(select, _multiple)) return;
    final box = document.layout.borderBoxInDocument(select);
    _setOpenPicker(select);
    open(
      SelectRequest(
        select: select,
        choices: selectChoices(select),
        left: box.left,
        top: box.top,
        width: box.width,
        height: box.height,
        fontSize: document.layout.style(select).fontSize,
      ),
    );
  }

  /// The choices of the open select are no longer showing: `:open` stops
  /// matching it.
  void closePicker() => _setOpenPicker(DocumentArena.noNode);

  void _setOpenPicker(int select) {
    final controls = _arena.controls;
    final before = controls.openPicker;
    if (before == select) return;
    controls.openPicker = select;
    for (final node in [before, select]) {
      if (node == DocumentArena.noNode) continue;
      _arena.markDirty(node, DirtyFlags.style);
    }
    document.notifyChanged();
  }

  /// Chooses [option] of [select], as picking it from the popup does:
  /// `input` and `change` follow when the choice changed.
  void chooseOption(int select, int option) {
    final arena = _arena;
    final before = [
      for (final choice in selectChoices(select))
        if (choice.selected) choice.option,
    ];
    if (before.length == 1 && before.single == option) return;
    for (final node in arena.descendants(select)) {
      if (arena.tagAtom[node] != Atoms.option) continue;
      arena.controls.setSelected(node, node == option);
    }
    arena.controls.markInteracted(select);
    document.notifyChanged();
    _dispatch(DomEvent(_input, select, cancelable: false));
    _dispatch(DomEvent(Atoms.change, select, cancelable: false));
  }

  /// Moves a closed select to the next or previous choice it can take, as
  /// the arrow keys do. Returns whether it moved.
  bool stepSelect(int select, {required bool forward}) {
    final choices = selectChoices(select);
    final current = choices.indexWhere((choice) => choice.selected);
    final direction = switch (forward) {
      true => 1,
      false => -1,
    };
    var index = current + direction;
    while (index >= 0 && index < choices.length) {
      if (!choices[index].disabled) {
        chooseOption(select, choices[index].option);
        return true;
      }
      index += direction;
    }
    return false;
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
}
