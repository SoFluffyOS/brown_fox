import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/interaction/interaction.dart';
import 'package:fluffy_render/src/widgets/render_html_viewport.dart';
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

  @override
  State<HtmlView> createState() => _HtmlViewState();
}

class _HtmlViewState extends State<HtmlView>
    with SingleTickerProviderStateMixin {
  late HtmlViewportController _controller;
  late InteractionController _interaction;
  late Ticker _ticker;
  final FocusNode _focus = FocusNode(debugLabel: 'HtmlView');
  MouseCursor _cursor = SystemMouseCursors.basic;
  var _ownsController = false;
  var _hoverNode = -1;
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
    if (!identical(oldWidget.controller, widget.controller)) {
      if (_ownsController) _controller.dispose();
      _setUpController();
    }
  }

  @override
  void dispose() {
    widget.document.removeListener(_documentChanged);
    _ticker.dispose();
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
    widget.document.notifyChanged();
    if (!_needsFrame) _ticker.stop();
  }

  bool get _inspecting =>
      widget.inspectMode ||
      HardwareKeyboard.instance.isControlPressed ||
      HardwareKeyboard.instance.isMetaPressed;

  void _hover(PointerEvent event) {
    if (widget.inspectMode) {
      final node = _interaction.hitTest(
        event.localPosition.dx,
        event.localPosition.dy,
        _controller.scrollY,
      );
      if (node != _hoverNode) {
        setState(() => _hoverNode = node);
        widget.onHoverNode?.call(node);
      }
      return;
    }
    final kw = _interaction.pointerMove(
      event.localPosition.dx,
      event.localPosition.dy,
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
    if (_inspecting) {
      final node = _interaction.hitTest(
        event.localPosition.dx,
        event.localPosition.dy,
        _controller.scrollY,
      );
      if (node != DocumentArena.noNode) widget.onInspect?.call(node);
      return;
    }
    _interaction.pointerDown(
      event.localPosition.dx,
      event.localPosition.dy,
      _controller.scrollY,
      button: _button(event.buttons),
    );
  }

  void _up(PointerUpEvent event) {
    if (_inspecting) return;
    _interaction.pointerUp(
      event.localPosition.dx,
      event.localPosition.dy,
      _controller.scrollY,
      button: _button(switch (event.buttons) {
        0 => kPrimaryButton,
        final buttons => buttons,
      }),
    );
  }

  int _button(int buttons) => switch (buttons) {
    kSecondaryButton => 2,
    kMiddleMouseButton => 1,
    _ => 0,
  };

  void _signal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (resolved) {
      if (resolved is PointerScrollEvent) {
        final delta = resolved.scrollDelta;
        final position = resolved.localPosition;
        final moved = _interaction.wheel(
          position.dx,
          position.dy,
          _controller.scrollY,
          delta.dx,
          delta.dy,
        );
        if (!moved) _controller.scrollBy(delta.dy);
      }
    });
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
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
        onPointerMove: _hover,
        onPointerSignal: _signal,
        child: _HtmlViewport(
          document: widget.document,
          controller: _controller,
          highlightNode: switch (widget.inspectMode) {
            true => _hoverNode,
            false => widget.highlightNode,
          },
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
  });

  final FluffyDocument document;
  final HtmlViewportController controller;
  final int highlightNode;

  @override
  RenderHtmlViewport createRenderObject(BuildContext context) =>
      RenderHtmlViewport(
        document: document,
        controller: controller,
        highlightNode: highlightNode,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHtmlViewport renderObject,
  ) {
    renderObject
      ..document = document
      ..controller = controller
      ..highlightNode = highlightNode;
  }
}
