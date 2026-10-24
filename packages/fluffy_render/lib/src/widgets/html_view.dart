import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/interaction/interaction.dart';
import 'package:fluffy_render/src/widgets/find_highlights.dart';
import 'package:fluffy_render/src/widgets/render_html_viewport.dart';
import 'package:fluffy_render/src/widgets/scroll_gestures.dart';
import 'package:fluffy_render/src/widgets/viewport_controller.dart';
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

  @override
  State<HtmlView> createState() => _HtmlViewState();
}

class _HtmlViewState extends State<HtmlView> with TickerProviderStateMixin {
  late HtmlViewportController _controller;
  late InteractionController _interaction;
  late Ticker _ticker;
  late final ScrollGestures _gestures = ScrollGestures(
    vsync: this,
    scrollAt: _scrollAt,
    onPinch: widget.onPinch,
  );
  final FocusNode _focus = FocusNode(debugLabel: 'HtmlView');
  MouseCursor _cursor = SystemMouseCursors.basic;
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
    widget.document.addListener(_documentChanged);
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
    widget.onInteraction?.call(_interaction);
  }

  @override
  void didUpdateWidget(HtmlView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.document, widget.document)) {
      oldWidget.document.removeListener(_documentChanged);
      widget.document.addListener(_documentChanged);
      _documentTime = Duration.zero;
      _tickBase = Duration.zero;
      _setUpInteraction();
      _documentChanged();
    }
    _interaction.onNavigate = widget.onNavigate;
    _gestures.onPinch = widget.onPinch;
    if (!identical(oldWidget.controller, widget.controller)) {
      if (_ownsController) _controller.dispose();
      _setUpController();
    }
  }

  @override
  void dispose() {
    widget.document.removeListener(_documentChanged);
    _ticker.dispose();
    _gestures.dispose();
    _focus.dispose();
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

  void _documentChanged() {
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
    );
    final next = _cursorFor(kw);
    if (next != _cursor) setState(() => _cursor = next);
  }

  MouseCursor _cursorFor(int keyword) => switch (keyword) {
    Kw.pointer => SystemMouseCursors.click,
    Kw.text => SystemMouseCursors.text,
    Kw.move => SystemMouseCursors.move,
    Kw.notAllowed => SystemMouseCursors.forbidden,
    Kw.grab => SystemMouseCursors.grab,
    Kw.crosshair => SystemMouseCursors.precise,
    Kw.help => SystemMouseCursors.help,
    Kw.wait => SystemMouseCursors.wait,
    _ => SystemMouseCursors.basic,
  };

  void _down(PointerDownEvent event) {
    _focus.requestFocus();
    _gestures.stop();
    if (event.kind == PointerDeviceKind.touch) _gestures.touchDown(event);
    final zoom = _controller.zoom;
    final x = event.localPosition.dx / zoom;
    final y = event.localPosition.dy / zoom;
    _pressedButton = _button(event.buttons);
    if (_inspecting) {
      final node = _interaction.hitTest(x, y, _controller.scrollY);
      if (node != DocumentArena.noNode) widget.onInspect?.call(node);
      return;
    }
    _interaction.pointerDown(x, y, _controller.scrollY, button: _pressedButton);
  }

  void _move(PointerMoveEvent event) {
    final scrolls =
        event.kind == PointerDeviceKind.touch && _gestures.touchMove(event);
    if (scrolls) return;
    _hover(event);
  }

  void _up(PointerUpEvent event) {
    final scrolled =
        event.kind == PointerDeviceKind.touch && _gestures.touchUp(event);
    if (scrolled) {
      _interaction.cancelPress();
      _pressedButton = 0;
      return;
    }
    if (_inspecting) return;
    final zoom = _controller.zoom;
    // The button is already released when the pointer goes up, so the
    // event cannot say which one it was.
    _interaction.pointerUp(
      event.localPosition.dx / zoom,
      event.localPosition.dy / zoom,
      _controller.scrollY,
      button: _pressedButton,
      background: !widget.modifierInspects && _modifierHeld,
    );
    _pressedButton = 0;
  }

  int _button(int buttons) => switch (buttons) {
    kSecondaryButton => 2,
    kMiddleMouseButton => 1,
    _ => 0,
  };

  void _cancel(PointerCancelEvent event) {
    if (event.kind != PointerDeviceKind.touch) return;
    _gestures.touchCancel();
    _interaction.cancelPress();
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
        _scrollAt(resolved.localPosition, resolved.scrollDelta);
      }
    });
  }

  /// Scrolls the innermost scroll box under [position] that can move, or
  /// the page when none can. Both are in view pixels.
  void _scrollAt(Offset position, Offset delta) {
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
    if (!moved) _controller.scrollBy(pageDelta.dy);
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    // A chord or function key belongs to whoever hosts the view, such as a
    // browser's tab shortcuts; the page only sees plain typing.
    if (_isShortcut(event)) return KeyEventResult.ignored;
    final editing = _interaction.focused != DocumentArena.noNode;
    final key = event.logicalKey;
    if (!editing) {
      final handled = _scrollKey(key);
      if (handled) return KeyEventResult.handled;
    }
    _interaction.keyDown(
      _keyName(key),
      character: event.character,
      shift: HardwareKeyboard.instance.isShiftPressed,
    );
    return KeyEventResult.handled;
  }

  static final Set<LogicalKeyboardKey> _functionKeys = {
    LogicalKeyboardKey.f1,
    LogicalKeyboardKey.f2,
    LogicalKeyboardKey.f3,
    LogicalKeyboardKey.f4,
    LogicalKeyboardKey.f5,
    LogicalKeyboardKey.f6,
    LogicalKeyboardKey.f7,
    LogicalKeyboardKey.f8,
    LogicalKeyboardKey.f9,
    LogicalKeyboardKey.f10,
    LogicalKeyboardKey.f11,
    LogicalKeyboardKey.f12,
  };

  bool _isShortcut(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (_functionKeys.contains(event.logicalKey)) return true;
    final control = keyboard.isControlPressed;
    final alt = keyboard.isAltPressed;
    // AltGr arrives as Ctrl and Alt together with a typed character.
    final isAltGr = control && alt && event.character != null;
    if (isAltGr) return false;
    return control || alt || keyboard.isMetaPressed;
  }

  bool _scrollKey(LogicalKeyboardKey key) {
    final page = _controller.viewportHeight * 0.9;
    if (key == LogicalKeyboardKey.pageDown || key == LogicalKeyboardKey.space) {
      _controller.scrollBy(page);
      return true;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      _controller.scrollBy(-page);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _controller.scrollBy(40);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _controller.scrollBy(-40);
      return true;
    }
    if (key == LogicalKeyboardKey.home) {
      _controller.scrollTo(0);
      return true;
    }
    if (key == LogicalKeyboardKey.end) {
      _controller.scrollTo(_controller.maxScroll);
      return true;
    }
    return false;
  }

  String _keyName(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.backspace) return 'Backspace';
    if (key == LogicalKeyboardKey.enter) return 'Enter';
    if (key == LogicalKeyboardKey.tab) return 'Tab';
    if (key == LogicalKeyboardKey.escape) return 'Escape';
    return key.keyLabel;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focus,
    onKeyEvent: _key,
    child: MouseRegion(
      cursor: _cursor,
      onHover: _hover,
      onExit: (_) => _interaction.pointerLeave(),
      child: Listener(
        onPointerDown: _down,
        onPointerUp: _up,
        onPointerMove: _move,
        onPointerCancel: _cancel,
        onPointerSignal: _signal,
        onPointerPanZoomStart: _gestures.panZoomStart,
        onPointerPanZoomUpdate: _gestures.panZoomUpdate,
        onPointerPanZoomEnd: _gestures.panZoomEnd,
        child: _HtmlViewport(
          document: widget.document,
          controller: _controller,
          highlightNode: switch (widget.inspectMode) {
            true => _hoverNode,
            false => widget.highlightNode,
          },
          findHighlights: widget.findHighlights,
        ),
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
