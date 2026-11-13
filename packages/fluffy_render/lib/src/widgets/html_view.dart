import 'dart:async';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/interaction/interaction.dart';
import 'package:fluffy_render/src/paint/paint.dart';
import 'package:fluffy_render/src/widgets/dom_keys.dart';
import 'package:fluffy_render/src/widgets/find_highlights.dart';
import 'package:fluffy_render/src/widgets/page_clipboard.dart';
import 'package:fluffy_render/src/widgets/page_keyboard.dart';
import 'package:fluffy_render/src/widgets/page_swipe.dart';
import 'package:fluffy_render/src/widgets/page_text_input.dart';
import 'package:fluffy_render/src/widgets/pointer_input_reader.dart';
import 'package:fluffy_render/src/widgets/render_html_viewport.dart';
import 'package:fluffy_render/src/widgets/scroll_gestures.dart';
import 'package:fluffy_render/src/widgets/select_popup.dart';
import 'package:fluffy_render/src/widgets/smooth_scroll.dart';
import 'package:fluffy_render/src/widgets/title_tip.dart';
import 'package:fluffy_render/src/widgets/viewport_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A scrollable, interactive view of a [FluffyDocument], drawn without a
/// WebView. Handles the pointer, wheel and keyboard, and drives the script
/// engine's timers while it has work.
class HtmlView extends StatefulWidget {
  const HtmlView({
    required this.document,
    this.controller,
    this.onNavigate,
    this.onInteraction,
    this.highlightNode = -1,
    this.inspectMode = false,
    this.onInspect,
    this.onHoverNode,
    this.modifierInspects = true,
    this.findHighlights,
    this.onPinch,
    this.onPinchEnd,
    this.onSwipe,
    this.onContextMenu,
    this.onHoverLink,
    this.showTitles = true,
    this.clipboard = const PlainTextClipboard(),
    super.key,
  });

  final FluffyDocument document;
  final HtmlViewportController? controller;

  /// Called with the `href` of a clicked link.
  final void Function(String href)? onNavigate;

  /// Called with the interaction controller once it exists, so a host can
  /// reach hit testing and focus.
  final void Function(InteractionController controller)? onInteraction;

  /// The element whose box model is drawn over the page, or `-1`.
  final int highlightNode;

  /// While true, pointer moves highlight elements and a click reports the
  /// element instead of clicking it.
  final bool inspectMode;

  /// Called with the element a Ctrl or Cmd click, or an inspect-mode click,
  /// landed on: a host jumps to its source.
  final void Function(int node)? onInspect;

  /// Called as the pointer moves over elements in inspect mode.
  final void Function(int node)? onHoverNode;

  /// Whether holding Ctrl or Cmd turns clicks into inspector picks. A host
  /// that is a browser sets it to `false`, and a modified click on a link
  /// opens it in the background instead.
  final bool modifierInspects;

  /// Matches of a find to paint over the page.
  final FindHighlights? findHighlights;

  /// Called with the scale of a trackpad pinch since it began; a pinch never
  /// scrolls, so a host can zoom with it.
  final void Function(double scale)? onPinch;

  /// Called when the fingers of a pinch lift, so a host that zooms in steps
  /// starts counting again.
  final void Function()? onPinchEnd;

  /// Called after a two-finger swipe sideways that no scroll box took and
  /// the page did not follow, for a host to go back or forward.
  final void Function(PageSwipe swipe)? onSwipe;

  /// Called after a right click (or a Ctrl click on macOS) that no page
  /// script cancelled, with what is under the pointer and where the pointer
  /// is on screen, for the host to show its context menu.
  final void Function(ContextMenuTarget target, Offset globalPosition)?
  onContextMenu;

  /// Called with the `href` of the link under the pointer as it changes,
  /// `null` when it leaves links, for a status bubble.
  final void Function(String? href)? onHoverLink;

  /// Whether resting the pointer on an element shows its `title`.
  final bool showTitles;

  /// Where copies of the page's text go; [PlainTextClipboard] keeps only
  /// the text.
  final PageClipboard clipboard;

  /// How long a field's caret stays on, then off, as it blinks.
  static const Duration caretBlink = Duration(milliseconds: 530);

  @override
  State<HtmlView> createState() => _HtmlViewState();
}

class _HtmlViewState extends State<HtmlView> with TickerProviderStateMixin {
  late HtmlViewportController _controller;
  late InteractionController _interaction;
  late PointerInputReader _inputs;
  late Ticker _ticker;
  late Ticker _autoScroll;
  Offset? _dragAt;
  var _autoScrolled = Duration.zero;

  /// How far past the edge the pointer must be for a selection drag to
  /// scroll at the fastest, and how fast that is, in pixels a second.
  static const double _autoScrollReach = 100;
  static const double _autoScrollSpeed = 1200;
  late final ScrollGestures _gestures = ScrollGestures(
    vsync: this,
    scrollAt: _scrollAt,
    onPinch: widget.onPinch,
    onPinchEnd: widget.onPinchEnd,
    onSwipe: widget.onSwipe,
  );
  late final SmoothScroll _smooth = SmoothScroll(
    vsync: this,
    apply: _applyScroll,
  );
  final FocusNode _focus = FocusNode(debugLabel: 'HtmlView');
  late final PageTextInput _textInput = PageTextInput(
    onSelector: (name) => _keyboard.selector(name),
    geometry: _fieldPlacement,
  );
  late final PageKeyboard _keyboard = PageKeyboard(
    interaction: () => _interaction,
    textInput: _textInput,
    scrollKey: _scrollKey,
    copyPage: () => _interaction.selection.text,
    copyPageHtml: () => SelectionHtml.of(_interaction.selection),
    clipboard: () => widget.clipboard,
    selectAllPage: () => _interaction.selection.selectAll(),
  );
  MouseCursor _cursor = SystemMouseCursors.basic;
  var _clickCount = 0;
  Duration? _lastDownTime;
  var _lastDownPosition = Offset.zero;
  var _lastDownButton = -1;
  Timer? _titleTimer;
  String? _titleText;
  String? _titleShown;
  var _titleAt = Offset.zero;

  /// How long the pointer rests before a title shows.
  static const Duration titleDelay = Duration(milliseconds: 600);

  /// How soon a press must follow the last to count as a double click, the
  /// system default on macOS and Windows.
  static const Duration doubleClickTime = Duration(milliseconds: 500);
  var _ownsController = false;
  var _hoverNode = -1;
  var _pressedButton = 0;
  var _tickBase = Duration.zero;
  var _documentTime = Duration.zero;

  @override
  void initState() {
    super.initState();
    _setUpController();
    _setUpInteraction();
    _ticker = createTicker(_onTick);
    _autoScroll = createTicker(_autoScrollTick);
    widget.document.addListener(_documentChanged);
    _focus.addListener(_focusChanged);
    _controller.addListener(_syncTextInput);
    _controller.addListener(_syncDisplay);
    _documentChanged();
  }

  void _setUpController() {
    final provided = widget.controller;
    _ownsController = provided == null;
    _controller = provided ?? HtmlViewportController();
  }

  void _setUpInteraction() {
    _interaction = InteractionController(
      widget.document,
      onNavigate: widget.onNavigate,
    );
    _interaction
      ..onHoveredLinkChanged = ((href) => widget.onHoverLink?.call(href))
      ..onSelectOpen = _openSelect;
    _inputs = PointerInputReader(_interaction.pointers);
    widget.onInteraction?.call(_interaction);
  }

  @override
  void didUpdateWidget(HtmlView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.document, widget.document)) {
      _textInput.close();
      oldWidget.document.removeListener(_documentChanged);
      widget.document.addListener(_documentChanged);
      _documentTime = Duration.zero;
      _tickBase = Duration.zero;
      _setUpInteraction();
      _documentChanged();
    }
    _interaction.onNavigate = widget.onNavigate;
    _gestures
      ..onPinch = widget.onPinch
      ..onPinchEnd = widget.onPinchEnd
      ..onSwipe = widget.onSwipe;
    if (!identical(oldWidget.controller, widget.controller)) {
      _controller
        ..removeListener(_syncTextInput)
        ..removeListener(_syncDisplay);
      if (_ownsController) _controller.dispose();
      _setUpController();
      _controller
        ..addListener(_syncTextInput)
        ..addListener(_syncDisplay);
    }
  }

  @override
  void dispose() {
    widget.document.removeListener(_documentChanged);
    _textInput.close();
    _titleTimer?.cancel();
    _blink?.cancel();
    _ticker.dispose();
    _gestures.dispose();
    _smooth.dispose();
    _autoScroll.dispose();
    _focus.removeListener(_focusChanged);
    _focus.dispose();
    _controller
      ..removeListener(_syncTextInput)
      ..removeListener(_syncDisplay);
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  bool get _needsFrame =>
      (widget.document.scripts?.needsFrame ?? false) ||
      widget.document.animations.active;

  void _wake() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _documentChanged();
    });
  }

  void _focusChanged() {
    if (_focus.hasFocus) {
      _syncTextInput();
      return;
    }
    _textInput.close();
    _syncCaret();
  }

  /// Keeps the platform's text input on the page's focused field, and its
  /// idea of the field's text, selection and place up to date.
  void _syncTextInput() {
    if (!mounted) return;
    _syncCaret();
    if (!_focus.hasFocus) return;
    _textInput.sync(_interaction.activeEditor);
  }

  Timer? _blink;
  EditingValue? _blinkValue;

  /// Blinks the caret of the focused field while the view has the keyboard,
  /// starting again solid after each edit or move, and hides it while the
  /// keyboard is elsewhere.
  void _syncCaret() {
    final editor = _interaction.activeEditor;
    final blinks = _focus.hasFocus && editor.isEditing && editor.hasCaretOnly;
    if (!blinks) {
      _blink?.cancel();
      _blink = null;
      _showCaret(_focus.hasFocus);
      return;
    }
    final value = editor.editingValue;
    if (_blink != null && value == _blinkValue) return;
    _blinkValue = value;
    _showCaret(true);
    _blink?.cancel();
    _blink = Timer.periodic(HtmlView.caretBlink, (_) {
      _showCaret(!FieldGeometry.of(widget.document.layout).caretShown);
    });
  }

  void _showCaret(bool shown) {
    final document = widget.document;
    if (document.isDisposed) return;
    final geometry = FieldGeometry.of(document.layout);
    if (geometry.caretShown == shown) return;
    geometry.caretShown = shown;
    final field = _interaction.activeEditor.node;
    if (field == DocumentArena.noNode) return;
    document.arena.markDirty(field, DirtyFlags.paint);
    document.notifyChanged();
  }

  /// The focused field's size, its transform to the view and the caret in
  /// it, for the platform's input method windows.
  (Size, Matrix4, Rect)? _fieldPlacement() {
    final field = _interaction.fieldRect;
    final caret = _interaction.caretRect;
    final box = context.findRenderObject();
    if (field == null || caret == null) return null;
    if (box is! RenderBox || !box.hasSize) return null;
    final zoom = _controller.zoom;
    final transform = box.getTransformTo(null)
      ..multiply(
        Matrix4.translationValues(
          field.left * zoom,
          (field.top - _controller.scrollY) * zoom,
          0,
        ),
      )
      ..multiply(Matrix4.diagonal3Values(zoom, zoom, 1));
    return (
      Size(field.width, field.height),
      transform,
      Rect.fromLTWH(
        caret.left - field.left,
        caret.top - field.top,
        caret.width,
        caret.height,
      ),
    );
  }

  /// Whether the view may read inherited widgets, which it may not while
  /// it is first set up.
  var _hasDependencies = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hasDependencies = true;
    _syncDisplay();
  }

  /// Tells the page's scripts and its text how many physical pixels a CSS
  /// pixel takes, the zoom included, so canvases are drawn at the screen's
  /// density.
  void _syncDisplay() {
    if (!mounted || !_hasDependencies) return;
    final ratio =
        (MediaQuery.maybeDevicePixelRatioOf(context) ?? 1) * _controller.zoom;
    // Text decorations snap to the screen's pixels.
    widget.document.layout.deviceScale = ratio;
    if (widget.document.scripts case final DisplayHost display) {
      display.setDevicePixelRatio(ratio);
    }
  }

  void _documentChanged() {
    _interaction.connectScripts();
    _syncDisplay();
    if (_interaction.autofocus()) _focus.requestFocus();
    _syncTextInput();
    widget.document.animations.onActive = _wake;
    if (!_needsFrame || _ticker.isActive) return;
    _tickBase = Duration.zero;
    _ticker.start();
  }

  void _onTick(Duration elapsed) {
    if (widget.document.isDisposed) {
      _ticker.stop();
      return;
    }
    _documentTime += elapsed - _tickBase;
    _tickBase = elapsed;
    widget.document.scripts?.tick(_documentTime);
    widget.document.animations.tick(_documentTime.inMicroseconds / 1000);
    widget.document.notifyTick();
    if (!_needsFrame) _ticker.stop();
  }

  bool get _modifierHeld =>
      HardwareKeyboard.instance.isControlPressed ||
      HardwareKeyboard.instance.isMetaPressed;

  bool get _inspecting =>
      widget.inspectMode || (widget.modifierInspects && _modifierHeld);

  void _hover(PointerEvent event) {
    if (widget.inspectMode) {
      final node = _interaction.hitTest(
        event.localPosition.dx / _controller.zoom,
        event.localPosition.dy / _controller.zoom,
        _controller.scrollY,
      );
      if (node != _hoverNode) {
        setState(() => _hoverNode = node);
        widget.onHoverNode?.call(node);
      }
      return;
    }
    final kw = _interaction.pointerMove(
      event.localPosition.dx / _controller.zoom,
      event.localPosition.dy / _controller.zoom,
      _controller.scrollY,
      input: _inputs.mouseOrPen(event, _controller.zoom),
      buttons: _heldButtons(event),
      modifiers: DomKeys.modifiers(),
    );
    final next = _cursorFor(kw);
    if (next != _cursor) setState(() => _cursor = next);
    _restTitle(_interaction.hoveredTitle, event.localPosition);
  }

  /// The buttons held at [event]. A pen's tip touching is the primary button,
  /// though Flutter says none.
  int _heldButtons(PointerEvent event) => switch ((event.buttons, event.down)) {
    (0, true) => kPrimaryButton,
    (final held, _) => held,
  };

  /// Waits for the pointer to rest on an element with a `title`, then shows
  /// it; moving to another title or away hides it.
  void _restTitle(String? title, Offset at) {
    if (!widget.showTitles) return;
    if (title == _titleText) {
      if (_titleShown == null) _titleAt = at;
      return;
    }
    _titleText = title;
    _titleAt = at;
    _titleTimer?.cancel();
    _hideTitle();
    if (title == null) return;
    _titleTimer = Timer(titleDelay, () {
      if (!mounted || _titleText != title) return;
      setState(() => _titleShown = title);
    });
  }

  void _hideTitle() {
    if (_titleShown == null) return;
    setState(() => _titleShown = null);
  }

  void _leave() {
    _interaction.pointerLeave();
    _titleTimer?.cancel();
    _titleText = null;
    _hideTitle();
  }

  MouseCursor _cursorFor(int keyword) => switch (keyword) {
    Kw.pointer => SystemMouseCursors.click,
    Kw.text => SystemMouseCursors.text,
    Kw.verticalText => SystemMouseCursors.verticalText,
    Kw.move || Kw.allScroll => SystemMouseCursors.move,
    Kw.notAllowed => SystemMouseCursors.forbidden,
    Kw.noDrop => SystemMouseCursors.noDrop,
    Kw.grab => SystemMouseCursors.grab,
    Kw.grabbing => SystemMouseCursors.grabbing,
    Kw.crosshair => SystemMouseCursors.precise,
    Kw.cell => SystemMouseCursors.cell,
    Kw.help => SystemMouseCursors.help,
    Kw.wait => SystemMouseCursors.wait,
    Kw.progress => SystemMouseCursors.progress,
    Kw.zoomIn => SystemMouseCursors.zoomIn,
    Kw.zoomOut => SystemMouseCursors.zoomOut,
    Kw.copy => SystemMouseCursors.copy,
    Kw.alias => SystemMouseCursors.alias,
    Kw.contextMenu => SystemMouseCursors.contextMenu,
    Kw.colResize => SystemMouseCursors.resizeColumn,
    Kw.rowResize => SystemMouseCursors.resizeRow,
    Kw.nResize => SystemMouseCursors.resizeUp,
    Kw.eResize => SystemMouseCursors.resizeRight,
    Kw.sResize => SystemMouseCursors.resizeDown,
    Kw.wResize => SystemMouseCursors.resizeLeft,
    Kw.neResize => SystemMouseCursors.resizeUpRight,
    Kw.nwResize => SystemMouseCursors.resizeUpLeft,
    Kw.seResize => SystemMouseCursors.resizeDownRight,
    Kw.swResize => SystemMouseCursors.resizeDownLeft,
    Kw.ewResize => SystemMouseCursors.resizeLeftRight,
    Kw.nsResize => SystemMouseCursors.resizeUpDown,
    Kw.neswResize => SystemMouseCursors.resizeUpRightDownLeft,
    Kw.nwseResize => SystemMouseCursors.resizeUpLeftDownRight,
    Kw.none => SystemMouseCursors.none,
    _ => SystemMouseCursors.basic,
  };

  void _down(PointerDownEvent event) {
    _focus.requestFocus();
    _titleTimer?.cancel();
    _hideTitle();
    _gestures.stop();
    _smooth.stop();
    if (event.kind == PointerDeviceKind.touch) {
      _gestures.touchDown(
        event,
        allowed: _interaction.touchActionAt(
          event.localPosition.dx / _controller.zoom,
          event.localPosition.dy / _controller.zoom,
          _controller.scrollY,
        ),
      );
    }
    final zoom = _controller.zoom;
    final x = event.localPosition.dx / zoom;
    final y = event.localPosition.dy / zoom;
    _pressedButton = _button(event.buttons);
    _countClick(event);
    if (_inspecting) {
      final node = _interaction.hitTest(x, y, _controller.scrollY);
      if (node != DocumentArena.noNode) widget.onInspect?.call(node);
      return;
    }
    // A touch with a button of its own, as a Ctrl press on a Mac is, goes
    // the way of a mouse press.
    if (event.kind == PointerDeviceKind.touch && _pressedButton == 0) {
      final cancelled = _interaction.touchDown(
        _inputs.landing(event, zoom),
        x,
        y,
        _controller.scrollY,
        modifiers: DomKeys.modifiers(),
      );
      if (cancelled) _gestures.refuse();
      return;
    }
    _interaction.pointerDown(
      x,
      y,
      _controller.scrollY,
      button: _pressedButton,
      clickCount: _clickCount,
      modifiers: DomKeys.modifiers(),
      buttons: _heldButtons(event),
      extend: HardwareKeyboard.instance.isShiftPressed,
      input: _inputs.mouseOrPen(event, zoom),
    );
    _syncTextInput();
    if (_pressedButton == 2) _openContextMenu(event, x, y);
  }

  void _openContextMenu(PointerDownEvent event, double x, double y) {
    final show = widget.onContextMenu;
    if (show == null) return;
    final target = _interaction.contextMenuAt(
      x,
      y,
      _controller.scrollY,
      modifiers: DomKeys.modifiers(),
    );
    if (target == null) return;
    show(
      target.withActions(
        copy: _keyboard.copy,
        cut: _keyboard.cut,
        paste: _keyboard.paste,
        selectAll: _keyboard.selectAll,
      ),
      event.position,
    );
  }

  SelectRequest? _selectRequest;

  void _openSelect(SelectRequest request) {
    if (!mounted) return;
    setState(() => _selectRequest = request);
  }

  void _closeSelect() {
    _interaction.closePicker();
    setState(() => _selectRequest = null);
    _focus.requestFocus();
  }

  Rect _selectAnchor(SelectRequest request) {
    final zoom = _controller.zoom;
    return Rect.fromLTWH(
      request.left * zoom,
      (request.top - _controller.scrollY) * zoom,
      request.width * zoom,
      request.height * zoom,
    );
  }

  /// The text editing intents an app menu sends to whatever has focus, such
  /// as the Edit menu of macOS, done to the page's field or selection.
  late final Map<Type, Action<Intent>> _editActions = {
    CopySelectionTextIntent: CallbackAction<CopySelectionTextIntent>(
      onInvoke: (intent) {
        switch (intent.collapseSelection) {
          case true:
            _keyboard.cut();
          case false:
            _keyboard.copy();
        }
        _syncTextInput();
        return null;
      },
    ),
    PasteTextIntent: CallbackAction<PasteTextIntent>(
      onInvoke: (_) {
        _keyboard.paste();
        return null;
      },
    ),
    SelectAllTextIntent: CallbackAction<SelectAllTextIntent>(
      onInvoke: (_) {
        _keyboard.selectAll();
        _syncTextInput();
        return null;
      },
    ),
    UndoTextIntent: CallbackAction<UndoTextIntent>(
      onInvoke: (_) {
        _keyboard.undo();
        _syncTextInput();
        return null;
      },
    ),
    RedoTextIntent: CallbackAction<RedoTextIntent>(
      onInvoke: (_) {
        _keyboard.redo();
        _syncTextInput();
        return null;
      },
    ),
  };

  /// Counts quick presses in one place, for double and triple clicks.
  void _countClick(PointerDownEvent event) {
    final last = _lastDownTime;
    final quick =
        last != null &&
        event.timeStamp - last <= doubleClickTime &&
        (event.localPosition - _lastDownPosition).distance <= kDoubleTapSlop &&
        _pressedButton == _lastDownButton;
    _clickCount = switch (quick) {
      true => _clickCount + 1,
      false => 1,
    };
    _lastDownTime = event.timeStamp;
    _lastDownPosition = event.localPosition;
    _lastDownButton = _pressedButton;
  }

  void _move(PointerMoveEvent event) {
    if (_inputs.touch(event) != null) {
      _touchMoved(event);
      return;
    }
    final scrolls =
        event.kind == PointerDeviceKind.touch && _gestures.touchMove(event);
    if (scrolls) return;
    _hover(event);
    _dragAt = event.localPosition;
    final dragging =
        event.kind != PointerDeviceKind.touch &&
        _interaction.isDraggingSelection;
    if (dragging && _pastEdge(event.localPosition) != 0) {
      if (!_autoScroll.isActive) {
        _autoScrolled = Duration.zero;
        _autoScroll.start();
      }
    }
  }

  /// A finger moved. The page hears `pointermove` and `touchmove` until the
  /// finger starts a scroll, which takes the touch from the pointer events
  /// with `pointercancel`; a page that cancels `touchmove` keeps the scroll
  /// from starting. The touch events go on during the scroll.
  void _touchMoved(PointerMoveEvent event) {
    if (_inspecting) {
      _gestures.touchMove(event);
      return;
    }
    final zoom = _controller.zoom;
    final input = _inputs.touch(event);
    if (input == null) return;
    final at = event.localPosition;
    final x = at.dx / zoom;
    final y = at.dy / zoom;
    if (_inputs.isCancelled(event)) {
      _gestures.touchMove(event);
      _interaction.touchScrolled(
        input,
        x,
        y,
        _controller.scrollY,
        modifiers: DomKeys.modifiers(),
      );
      return;
    }
    final prevented = _interaction.touchMove(
      input,
      x,
      y,
      _controller.scrollY,
      modifiers: DomKeys.modifiers(),
    );
    if (prevented) _gestures.refuse();
    if (!_gestures.touchMove(event)) return;
    _inputs.markCancelled(event);
    _interaction.touchCancel(
      input,
      x,
      y,
      _controller.scrollY,
      modifiers: DomKeys.modifiers(),
      scroll: true,
    );
  }

  /// How far the pointer is above (negative) or below the view, or `0`.
  double _pastEdge(Offset position) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return 0;
    final height = box.size.height;
    return switch (position.dy) {
      < 0 => position.dy,
      final y when y > height => y - height,
      _ => 0,
    };
  }

  /// Scrolls while a selection is dragged past the top or bottom of the
  /// view, faster the farther the pointer is, extending the selection.
  void _autoScrollTick(Duration elapsed) {
    final at = _dragAt;
    final over = switch (at) {
      final position? => _pastEdge(position),
      null => 0.0,
    };
    if (at == null || over == 0 || !_interaction.isDraggingSelection) {
      _autoScroll.stop();
      return;
    }
    final seconds = (elapsed - _autoScrolled).inMicroseconds / 1e6;
    _autoScrolled = elapsed;
    final share = (over.abs() / _autoScrollReach).clamp(0.1, 1.0);
    final step = over.sign * share * _autoScrollSpeed * seconds;
    _controller.scrollBy(step / _controller.zoom);
    final zoom = _controller.zoom;
    _interaction.pointerMove(at.dx / zoom, at.dy / zoom, _controller.scrollY);
  }

  void _up(PointerUpEvent event) {
    _autoScroll.stop();
    _dragAt = null;
    final zoom = _controller.zoom;
    if (_inputs.touch(event) != null) {
      _touchLifted(event, zoom);
      return;
    }
    final scrolled =
        event.kind == PointerDeviceKind.touch && _gestures.touchUp(event);
    if (scrolled) {
      _interaction.cancelPress();
      _pressedButton = 0;
      return;
    }
    if (_inspecting) return;
    // The button is already released when the pointer goes up, so the
    // event cannot say which one it was.
    _interaction.pointerUp(
      event.localPosition.dx / zoom,
      event.localPosition.dy / zoom,
      _controller.scrollY,
      button: _pressedButton,
      background: !widget.modifierInspects && _modifierHeld,
      clickCount: _clickCount,
      modifiers: DomKeys.modifiers(),
      input: _inputs.mouseOrPen(event, zoom),
    );
    _pressedButton = 0;
    _syncTextInput();
  }

  void _touchLifted(PointerUpEvent event, double zoom) {
    final scrolled = _gestures.touchUp(event);
    final input = _inputs.touch(event);
    final cancelled = _inputs.wasCancelled(event);
    _inputs.lifted(event);
    _pressedButton = 0;
    if (input == null || _inspecting) return;
    final at = event.localPosition;
    if (scrolled || cancelled) {
      _interaction.touchUp(
        input,
        at.dx / zoom,
        at.dy / zoom,
        _controller.scrollY,
        tap: false,
        scrolled: true,
        modifiers: DomKeys.modifiers(),
      );
      return;
    }
    _interaction.touchUp(
      input,
      at.dx / zoom,
      at.dy / zoom,
      _controller.scrollY,
      tap: !_gestures.slopped,
      modifiers: DomKeys.modifiers(),
      clickCount: _clickCount,
      background: !widget.modifierInspects && _modifierHeld,
      extend: HardwareKeyboard.instance.isShiftPressed,
    );
    _syncTextInput();
  }

  int _button(int buttons) => switch (buttons) {
    kSecondaryButton => 2,
    kMiddleMouseButton => 1,
    // A Ctrl click is the right click of a one-button Mac mouse.
    kPrimaryButton when _isMac && HardwareKeyboard.instance.isControlPressed =>
      2,
    _ => 0,
  };

  bool get _isMac => defaultTargetPlatform == TargetPlatform.macOS;

  void _cancel(PointerCancelEvent event) {
    if (event.kind != PointerDeviceKind.touch) return;
    _gestures.touchCancel();
    final input = _inputs.touch(event);
    final told = _inputs.wasCancelled(event);
    _inputs.lifted(event);
    if (input == null) {
      _interaction.cancelPress();
      return;
    }
    if (told) {
      _interaction.touches.cancel(input, modifiers: DomKeys.modifiers());
      _interaction.cancelPress();
      return;
    }
    final at = event.localPosition;
    final zoom = _controller.zoom;
    _interaction.touchCancel(
      input,
      at.dx / zoom,
      at.dy / zoom,
      _controller.scrollY,
      modifiers: DomKeys.modifiers(),
    );
  }

  void _signal(PointerSignalEvent event) {
    // A finger on the trackpad stops the page from coasting.
    if (event is PointerScrollInertiaCancelEvent) {
      _gestures.stop();
      return;
    }
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (resolved) {
      if (resolved is PointerScrollEvent) {
        _gestures.stop();
        _smooth.stop();
        _scrollAt(resolved.localPosition, resolved.scrollDelta);
      }
    });
  }

  /// Scrolls the innermost scroll box under [position] that can move, or
  /// the page when none can. Both are in view pixels. Answers whether a box
  /// moved.
  bool _scrollAt(Offset position, Offset delta) {
    _hideTitle();
    final zoom = _controller.zoom;
    final pageDelta = delta / zoom;
    final pagePosition = position / zoom;
    final moved = _interaction.wheel(
      pagePosition.dx,
      pagePosition.dy,
      _controller.scrollY,
      pageDelta.dx,
      pageDelta.dy,
    );
    if (moved) return true;
    // A page written down scrolls across.
    if (widget.document.scrollAcross(pageDelta.dx, pageDelta.dy)) return true;
    _controller.scrollBy(pageDelta.dy);
    return false;
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) =>
      _keyboard.handle(event);

  /// How far an arrow key scrolls.
  static const double arrowStep = 40;

  /// The share of the view a page key scrolls, leaving some of what was
  /// shown in sight, as browsers do.
  static const double pageShare = 0.875;

  bool _applyScroll(int scroller, Offset step) {
    if (scroller != DocumentArena.noNode) {
      return _interaction.scrollBox(scroller, step.dx, step.dy);
    }
    if (step.dx != 0 && widget.document.scrollAcross(step.dx, 0)) return true;
    final before = _controller.scrollY;
    _controller.scrollBy(step.dy);
    return _controller.scrollY != before;
  }

  /// Scrolls for a key the page left alone: arrows by a step, Space, Shift
  /// Space and the page keys by most of a view, Home and End to the ends,
  /// in the scroll box the keyboard is in, gliding there. With Cmd the up
  /// and down arrows go to the ends and with Option they page, as in Safari
  /// and Chrome on a Mac; Cmd with left or right is the browser's history
  /// key, so it never scrolls.
  bool _scrollKey(LogicalKeyboardKey key, int modifiers) {
    final shift = modifiers & DomEvent.shiftKey != 0;
    final command = modifiers & DomEvent.metaKey != 0;
    final option = modifiers & DomEvent.altKey != 0;
    final direction = switch (key) {
      LogicalKeyboardKey.arrowDown when command => (0.0, 1.0, _Reach.end),
      LogicalKeyboardKey.arrowUp when command => (0.0, -1.0, _Reach.end),
      LogicalKeyboardKey.arrowRight ||
      LogicalKeyboardKey.arrowLeft when command => null,
      LogicalKeyboardKey.arrowDown when option => (0.0, 1.0, _Reach.page),
      LogicalKeyboardKey.arrowUp when option => (0.0, -1.0, _Reach.page),
      LogicalKeyboardKey.arrowDown => (0.0, 1.0, _Reach.step),
      LogicalKeyboardKey.arrowUp => (0.0, -1.0, _Reach.step),
      LogicalKeyboardKey.arrowRight => (1.0, 0.0, _Reach.step),
      LogicalKeyboardKey.arrowLeft => (-1.0, 0.0, _Reach.step),
      LogicalKeyboardKey.pageDown => (0.0, 1.0, _Reach.page),
      LogicalKeyboardKey.pageUp => (0.0, -1.0, _Reach.page),
      LogicalKeyboardKey.space when shift => (0.0, -1.0, _Reach.page),
      LogicalKeyboardKey.space => (0.0, 1.0, _Reach.page),
      LogicalKeyboardKey.home => (0.0, -1.0, _Reach.end),
      LogicalKeyboardKey.end => (0.0, 1.0, _Reach.end),
      _ => null,
    };
    if (direction == null) return false;
    final (dx, dy, reach) = direction;
    final scroller = _interaction.scrollerFor(dx, dy);
    final isPage = scroller == DocumentArena.noNode;
    // The page itself only scrolls up and down.
    if (isPage && dy == 0) return false;
    final metrics = switch (isPage) {
      true => (
        scroll: Offset(0, _controller.scrollY),
        range: Rect.fromLTRB(0, 0, 0, _controller.maxScroll),
        height: _controller.viewportHeight,
      ),
      false => _interaction.scrollerMetrics(scroller),
    };
    // Home and End go to the top and bottom of the range, which runs up
    // from 0 in a box whose lines run up.
    final delta = switch (reach) {
      _Reach.step => Offset(dx * arrowStep, dy * arrowStep),
      _Reach.page => Offset(0, dy * metrics.height * pageShare),
      _Reach.end => Offset(0, switch (dy > 0) {
        true => metrics.range.bottom - metrics.scroll.dy,
        false => metrics.range.top - metrics.scroll.dy,
      }),
    };
    _smooth.scrollBy(
      scroller,
      delta,
      instant: MediaQuery.maybeDisableAnimationsOf(context) ?? false,
    );
    return true;
  }

  @override
  Widget build(BuildContext context) => Actions(
    actions: _editActions,
    child: Focus(
      focusNode: _focus,
      onKeyEvent: _key,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          MouseRegion(
            cursor: _cursor,
            onHover: _hover,
            onExit: (_) => _leave(),
            child: Listener(
              onPointerDown: _down,
              onPointerUp: _up,
              onPointerMove: _move,
              onPointerCancel: _cancel,
              onPointerSignal: _signal,
              onPointerPanZoomStart: _gestures.panZoomStart,
              onPointerPanZoomUpdate: _gestures.panZoomUpdate,
              onPointerPanZoomEnd: _gestures.panZoomEnd,
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  _HtmlViewport(
                    document: widget.document,
                    controller: _controller,
                    highlightNode: switch (widget.inspectMode) {
                      true => _hoverNode,
                      false => widget.highlightNode,
                    },
                    findHighlights: widget.findHighlights,
                  ),
                  if (_titleShown case final title?)
                    Positioned.fill(
                      child: TitleTip(text: title, at: _titleAt),
                    ),
                ],
              ),
            ),
          ),
          if (_selectRequest case final request?)
            Positioned.fill(
              child: SelectPopup(
                request: request,
                anchor: _selectAnchor(request),
                scale: _controller.zoom,
                onChosen: (option) {
                  _interaction.chooseOption(request.select, option);
                  _closeSelect();
                },
                onClose: _closeSelect,
              ),
            ),
        ],
      ),
    ),
  );
}

class _HtmlViewport extends LeafRenderObjectWidget {
  const _HtmlViewport({
    required this.document,
    required this.controller,
    required this.highlightNode,
    required this.findHighlights,
  });

  final FluffyDocument document;
  final HtmlViewportController controller;
  final int highlightNode;
  final FindHighlights? findHighlights;

  @override
  RenderHtmlViewport createRenderObject(BuildContext context) =>
      RenderHtmlViewport(
        document: document,
        controller: controller,
        highlightNode: highlightNode,
        findHighlights: findHighlights,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHtmlViewport renderObject,
  ) {
    renderObject
      ..document = document
      ..controller = controller
      ..highlightNode = highlightNode
      ..findHighlights = findHighlights;
  }
}

/// How far a scrolling key goes.
enum _Reach { step, page, end }
