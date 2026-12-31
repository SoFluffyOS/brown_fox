import 'dart:async';
import 'dart:math' as math;

import 'package:fluffy_pdf/src/api/pdf_document.dart';
import 'package:fluffy_pdf/src/api/pdf_view_controller.dart';
import 'package:fluffy_pdf/src/document/pdf_exception.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/text/page_lines.dart';
import 'package:fluffy_pdf/src/view/page_layout.dart';
import 'package:fluffy_pdf/src/view/pdf_editing.dart';
import 'package:fluffy_pdf/src/view/pdf_surface.dart';
import 'package:fluffy_pdf/src/view/selection_driver.dart';
import 'package:fluffy_pdf/src/view/selection_toolbar.dart';
import 'package:fluffy_pdf/src/view/text_finder.dart';
import 'package:fluffy_pdf/src/view/text_marks.dart';
import 'package:fluffy_pdf/src/view/text_selection.dart';
import 'package:fluffy_pdf/src/view/trackpad_scroll.dart';
import 'package:fluffy_pdf/src/view/view_editor.dart';
import 'package:fluffy_pdf/src/view/view_keys.dart';
import 'package:fluffy_pdf/src/view/view_layers.dart';
import 'package:fluffy_pdf/src/view/view_motion.dart';
import 'package:fluffy_pdf/src/view/view_scrollbar.dart';
import 'package:fluffy_pdf/src/view/viewport.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Shows a document as pages that can be scrolled or turned, and zoomed.
final class PdfView extends StatefulWidget {
  /// Opens and shows [source], and closes it with the view.
  const PdfView(
    PdfSourceRef this.source, {
    this.password = '',
    this.loadingBuilder,
    this.passwordBuilder,
    this.controller,
    this.initialPage = 0,
    this.fit = PdfFit.width,
    this.maxZoom = 8,
    this.pageGap = 8,
    this.pageColor = const Color(0xFFFFFFFF),
    this.onLink,
    this.onPageChanged,
    this.errorBuilder,
    this.scrollDirection = Axis.vertical,
    this.isPaged = false,
    this.spread = PdfSpread.single,
    this.readingDirection = TextDirection.ltr,
    this.minZoom = 1,
    this.initialZoom = 1,
    this.isScrollable = true,
    this.hasDoubleTapZoom = true,
    this.followsLinks = true,
    this.matchColor = const Color(0x66FFD400),
    this.currentMatchColor = const Color(0x99FF8A00),
    this.onReady,
    this.onTap,
    this.onZoomChanged,
    this.onSelectionChanged,
    this.pageOverlayBuilder,
    this.editing,
    this.isDark = false,
    this.isSelectable = true,
    this.hasScrollbar = true,
    this.trackpadScrollBuilder,
    this.toolbarBuilder,
    this.focusNode,
    this.autofocus = false,
    super.key,
  }) : document = null;

  /// Shows a [document] that is already open, and leaves it open.
  const PdfView.document(
    PdfDocument this.document, {
    this.controller,
    this.initialPage = 0,
    this.fit = PdfFit.width,
    this.maxZoom = 8,
    this.pageGap = 8,
    this.pageColor = const Color(0xFFFFFFFF),
    this.onLink,
    this.onPageChanged,
    this.errorBuilder,
    this.scrollDirection = Axis.vertical,
    this.isPaged = false,
    this.spread = PdfSpread.single,
    this.readingDirection = TextDirection.ltr,
    this.minZoom = 1,
    this.initialZoom = 1,
    this.isScrollable = true,
    this.hasDoubleTapZoom = true,
    this.followsLinks = true,
    this.matchColor = const Color(0x66FFD400),
    this.currentMatchColor = const Color(0x99FF8A00),
    this.onReady,
    this.onTap,
    this.onZoomChanged,
    this.onSelectionChanged,
    this.pageOverlayBuilder,
    this.editing,
    this.isDark = false,
    this.isSelectable = true,
    this.hasScrollbar = true,
    this.trackpadScrollBuilder,
    this.toolbarBuilder,
    this.focusNode,
    this.autofocus = false,
    super.key,
  }) : source = null,
       password = '',
       loadingBuilder = null,
       passwordBuilder = null;

  final PdfSourceRef? source;
  final PdfDocument? document;
  final String password;
  final PdfViewController? controller;

  /// The page to start at, counted from 0.
  final int initialPage;
  final PdfFit fit;

  /// Where the next page is. Sideways, pages are always seen whole.
  final Axis scrollDirection;

  /// Whether the view stops at each page, as when leafing through a book.
  final bool isPaged;

  /// How many pages are side by side.
  final PdfSpread spread;

  /// Whether the next page is to the right or, as in Arabic and Hebrew
  /// documents, to the left. Matters sideways and for pages side by side.
  final TextDirection readingDirection;
  final double maxZoom;

  /// 1 is when the pages fit the view. Less shows more of them.
  final double minZoom;
  final double initialZoom;

  /// Whether fingers, the mouse and keys move and zoom the view. The
  /// controller always can.
  final bool isScrollable;
  final bool hasDoubleTapZoom;

  /// The space between two pages when the view is not zoomed.
  final double pageGap;

  /// The color of the paper.
  final Color pageColor;

  /// Called for links that lead out of the document. The view follows the
  /// others itself, unless [followsLinks] is false.
  final void Function(String uri)? onLink;
  final bool followsLinks;
  final void Function(int page)? onPageChanged;

  /// Called once the document is open.
  final void Function(PdfDocument document)? onReady;

  /// Called for a tap on a page that is not on a link, with the place on it in
  /// points.
  final void Function(int page, Offset at)? onTap;
  final void Function(double zoom)? onZoomChanged;

  /// Called when text is selected or no longer is. The controller has the text.
  final void Function()? onSelectionChanged;

  /// The colors of what a search found, and of the match that is shown.
  final Color matchColor;
  final Color currentMatchColor;

  /// Builds what lies over the page at an index, in a box as large as the page
  /// is on the screen.
  final Widget? Function(BuildContext context, int page)? pageOverlayBuilder;

  /// Builds what is shown while the document is opened. Of a download, it is
  /// told which share has arrived, if that is known.
  final Widget Function(BuildContext context, double? share)? loadingBuilder;

  /// Builds a question for the password. Without it, a document that needs
  /// another one than [password] is an error.
  final PdfPasswordBuilder? passwordBuilder;

  /// Builds what is shown when the document cannot be opened. The error is a
  /// `PdfException`.
  final Widget Function(BuildContext context, Object error)? errorBuilder;

  /// Lets people fill in forms and mark text. Without it, the view only shows
  /// them.
  final PdfEditing? editing;

  /// Shows the pages light on dark. Photos keep their colors, but not scans of
  /// a whole page. Null does what the system is set to.
  final bool? isDark;

  /// Whether text can be selected: with a long press, or by dragging a mouse.
  final bool isSelectable;
  final bool hasScrollbar;

  /// Scrolls with a trackpad the way the rest of an app does, instead of the
  /// view's own. Asked for once, when the view is made. A view that stops at
  /// each page turns them its own way.
  final PdfTrackpadScrollBuilder? trackpadScrollBuilder;

  /// Builds the buttons shown for a selection, to match the rest of an app.
  final PdfToolbarBuilder? toolbarBuilder;

  /// The focus for the keys that scroll, select and copy.
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  State<PdfView> createState() => _PdfViewState();
}

/// Builds a question for a password. [isWrong] tells that one was tried in
/// vain. [open] tries another.
typedef PdfPasswordBuilder =
    Widget Function(
      BuildContext context, {
      required bool isWrong,
      required void Function(String password) open,
    });

final class _PdfViewState extends State<PdfView>
    with TickerProviderStateMixin, WidgetsBindingObserver
    implements PdfViewHandle {
  PdfDocument? _opened;
  PdfViewport? _viewport;
  SelectionDriver? _driver;
  PdfTextFinder? _finder;
  TextMarks? _marks;
  ViewEditor? _editor;

  /// Whether what touches the pages draws on them.
  bool _isDrawing = false;

  /// Whether the gesture draws or moves something, so that the pages stay.
  bool _isHeld = false;

  /// Whether the gesture moves the pages.
  bool _isScaling = false;
  StreamSubscription<Set<int>>? _changes;
  Object? _error;
  Size _size = Size.zero;
  double _pixelRatio = 1;
  bool _isOpening = false;
  bool _isDark = false;

  /// Which share of a download has arrived.
  final ValueNotifier<double?> _share = ValueNotifier(null);

  /// The password that was typed in.
  String? _password;
  double _lastZoom = 1;
  bool _hadSelection = false;
  final Stopwatch _sinceWheel = Stopwatch()..start();

  /// Counts the documents, so that one that opens too late is dropped.
  int _turn = 0;

  late final ViewMotion _motion;

  double _startZoom = 1;
  Offset _lastFocal = Offset.zero;
  Offset _down = Offset.zero;

  /// What the last gesture came from.
  PointerDeviceKind? _device;
  MouseCursor _cursor = MouseCursor.defer;
  FocusNode? _ownFocus;
  final Map<int, List<PageLink>> _links = {};
  final Map<int, Future<List<PageLink>>> _readingLinks = {};

  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  PdfDocument get document {
    final document = _opened;
    if (document == null) throw StateError('No document is open.');
    return document;
  }

  @override
  int get page => _viewport?.page ?? widget.initialPage;

  @override
  double get zoom => _viewport?.zoom ?? 1;

  @override
  Offset get offset => _viewport?.offset ?? Offset.zero;

  @override
  PdfViewport? get viewport => _viewport;

  @override
  ViewEditor? get editor => _editor;

  @override
  SelectionDriver? get driver => _driver;

  @override
  PdfTextFinder? get finder => _finder;

  @override
  void initState() {
    super.initState();
    // Not when first used: that may be while closing, which is too late.
    _motion = ViewMotion(this, trackpad: widget.trackpadScrollBuilder);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pixelRatio = MediaQuery.devicePixelRatioOf(context);
    _findBrightness();
    _colorMarks();
  }

  void _findBrightness() {
    _isDark =
        widget.isDark ??
        MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    _viewport?.isDark = _isDark;
  }

  void _colorMarks() {
    _marks
      ?..matchColor = widget.matchColor
      ..currentMatchColor = widget.currentMatchColor;
    final color = DefaultSelectionStyle.of(context).selectionColor;
    if (color != null) _marks?.selectionColor = color;
  }

  PageArrangement get _arrangement => PageArrangement(
    fit: widget.fit,
    gap: widget.pageGap,
    axis: widget.scrollDirection,
    isPaged: widget.isPaged,
    spread: widget.spread,
    direction: widget.readingDirection,
  );

  @override
  void didUpdateWidget(PdfView old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller?.detach(this);
      if (_opened != null) widget.controller?.attach(this);
    }
    _viewport
      ?..maxZoom = widget.maxZoom
      ..minZoom = widget.minZoom
      ..resize(_size, _pixelRatio, _arrangement)
      ..repaint();
    _findBrightness();
    _colorMarks();
    _setUpEditor();
    if (!widget.isSelectable) _driver?.clear();
    final isSame =
        old.source == widget.source &&
        old.password == widget.password &&
        identical(old.document, widget.document) &&
        old.pageColor == widget.pageColor;
    if (isSame) return;
    _password = null;
    _close(old);
    _start();
  }

  @override
  void didHaveMemoryPressure() => _viewport?.freeMemory();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _close(widget);
    _motion.dispose();
    _share.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  void _close(PdfView widget) {
    _turn++;
    _motion
      ..halt()
      ..viewport = null;
    widget.controller?.detach(this);
    _marks?.changes.removeListener(_marksChanged);
    _marks = null;
    unawaited(_changes?.cancel());
    _changes = null;
    _dropEditor();
    _driver?.dispose();
    _driver?.selection.dispose();
    _driver = null;
    _finder?.dispose();
    _finder = null;
    _viewport?.dispose();
    _viewport = null;
    // The view closes what it opened.
    if (widget.document == null) unawaited(_opened?.close());
    _opened = null;
    _error = null;
    _isOpening = false;
    _hadSelection = false;
    _links.clear();
    _readingLinks.clear();
  }

  /// Opens the document once it is known how wide its pages will be, so that
  /// the first page can come along with the answer.
  void _start() {
    if (_isOpening || _opened != null || _error != null) return;
    if (_size.isEmpty) return;
    _isOpening = true;
    _share.value = null;
    final turn = _turn;
    final source = widget.source;
    final arrangement = _arrangement;
    // Otherwise the size of the page decides how large it is shown.
    final isPlain =
        !arrangement.showsWholePages && arrangement.spread == PdfSpread.single;
    final opening = switch (source) {
      null => Future.value(widget.document),
      _ => PdfDocument.openForView(
        source,
        password: _password ?? widget.password,
        firstPage: widget.initialPage,
        paper: widget.pageColor.toARGB32(),
        viewWidth: switch (isPlain) {
          true => _size.width * _pixelRatio * widget.initialZoom,
          false => 0,
        },
        onProgress: (share) {
          if (!mounted || turn != _turn) return false;
          _share.value = share;
          return true;
        },
      ),
    };
    unawaited(
      opening.then(
        (document) => _show(document, turn),
        onError: (Object error) => _fail(error, turn),
      ),
    );
  }

  void _show(PdfDocument? document, int turn) {
    if (document == null) return;
    if (!mounted || turn != _turn) {
      if (widget.document == null) unawaited(document.close());
      return;
    }
    final selection = PdfTextSelection(document);
    final finder = PdfTextFinder(document);
    final marks = TextMarks(selection, finder);
    marks.changes.addListener(_marksChanged);
    final viewport =
        PdfViewport(
            document.opened,
            maxZoom: widget.maxZoom,
            minZoom: widget.minZoom,
            paper: widget.pageColor,
          )
          ..startAt(widget.initialPage, zoom: widget.initialZoom)
          ..onPage = _pageChanged
          ..isDark = _isDark;
    // Not left to the next layout, so that the first page is recorded by the
    // time the next frame is drawn.
    viewport
      ..resize(_size, _pixelRatio, _arrangement)
      ..addListener(_viewportChanged);
    _lastZoom = viewport.zoom;
    _motion.viewport = viewport;
    final driver = SelectionDriver(viewport, selection, _motion);
    viewport.overlay = (canvas, page) {
      _editor?.paint(canvas, page);
      marks.paint(canvas, page);
    };
    setState(() {
      _isOpening = false;
      _opened = document;
      _viewport = viewport;
      _finder = finder;
      _marks = marks;
      _driver = driver;
    });
    _colorMarks();
    // Changes show no matter who made them.
    _changes = document.changedPages.listen(viewport.reload);
    _setUpEditor();
    widget.controller?.attach(this);
    widget.onReady?.call(document);
  }

  /// Makes the editor what the widget wants it to be.
  void _setUpEditor() {
    final editing = widget.editing;
    final document = _opened;
    final viewport = _viewport;
    final driver = _driver;
    if (document == null || viewport == null || driver == null) return;
    if (editing == null) return _dropEditor();
    if (_editor case final editor?) {
      editor.options = editing;
    } else {
      final editor = _editor = editing.edit(document, viewport, driver)
        ..addListener(_editorChanged);
      driver.onEnded = editor.selectionEnded;
    }
    _editor?.onUri = widget.onLink;
  }

  void _dropEditor() {
    final editor = _editor;
    if (editor == null) return;
    _editor = null;
    _isDrawing = false;
    _driver?.onEnded = null;
    editor
      ..removeListener(_editorChanged)
      ..dispose();
    _viewport?.repaint();
  }

  void _editorChanged() {
    final isDrawing = _editor?.isDrawing ?? false;
    if (isDrawing != _isDrawing) setState(() => _isDrawing = isDrawing);
    _viewport?.repaint();
    widget.controller?.changed();
  }

  /// Tells the app when the zoom is another.
  void _viewportChanged() {
    final zoom = this.zoom;
    if (zoom == _lastZoom) return;
    _lastZoom = zoom;
    scheduleMicrotask(() {
      if (mounted) widget.onZoomChanged?.call(zoom);
    });
  }

  void _tryPassword(String password) {
    _close(widget);
    setState(() => _password = password);
    _start();
  }

  void _fail(Object error, int turn) {
    if (!mounted || turn != _turn) return;
    setState(() {
      _isOpening = false;
      _error = error;
    });
  }

  void _marksChanged() {
    _viewport?.repaint();
    widget.controller?.changed();
    final hasSelection = !(_driver?.selection.isEmpty ?? true);
    if (!hasSelection && !_hadSelection) return;
    _hadSelection = hasSelection;
    widget.onSelectionChanged?.call();
  }

  void _pageChanged(int page) {
    // This can happen during layout, when nobody may be told yet.
    scheduleMicrotask(() {
      if (!mounted) return;
      widget.onPageChanged?.call(page);
      widget.controller?.changed();
    });
  }

  void _layout(Size size) {
    _size = size;
    final viewport = _viewport;
    if (viewport == null) return _start();
    viewport.resize(size, _pixelRatio, _arrangement);
  }

  // What the controller asks for.

  @override
  void show(int? page, {double? x, double? y, double? zoom}) {
    final viewport = _viewport;
    if (viewport == null) return;
    _motion.halt();
    viewport.isMoving = false;
    if (zoom != null) {
      viewport.zoomTo(zoom, _size.center(Offset.zero));
      widget.controller?.changed();
    }
    if (page != null) viewport.jumpTo(page, x: x, y: y);
  }

  @override
  Future<void> animate(
    int? page, {
    required Duration duration,
    required Curve curve,
    double? x,
    double? y,
    double? zoom,
  }) {
    if (duration <= Duration.zero) {
      show(page, x: x, y: y, zoom: zoom);
      return Future.value();
    }
    if (zoom != null) {
      return _animateZoom(zoom, _size.center(Offset.zero), duration, curve);
    }
    return _motion.showPage(
      page ?? this.page,
      x: x,
      y: y,
      duration: duration,
      curve: curve,
    );
  }

  Future<void> _animateZoom(
    double zoom,
    Offset focal,
    Duration duration,
    Curve curve,
  ) async {
    await _motion.zoom(zoom, focal, duration: duration, curve: curve);
    if (mounted) widget.controller?.changed();
  }

  @override
  Future<void> search(
    String query, {
    required bool matchesCase,
    required bool isWholeWord,
  }) async => _finder?.search(
    query,
    page: page,
    matchesCase: matchesCase,
    isWholeWord: isWholeWord,
    onFirst: _showMatch,
  );

  @override
  void moveMatch(int step) {
    final match = _finder?.move(step);
    if (match != null) _showMatch(match);
  }

  void _showMatch(PdfMatch match) {
    final viewport = _viewport;
    if (viewport == null || match.boxes.length < 4) return;
    final [left, top, right, bottom, ...] = match.boxes;
    _motion.halt();
    viewport
      ..isMoving = false
      ..moveTo(
        viewport.offsetToShow(
          match.page,
          Rect.fromLTRB(left, top, right, bottom),
        ),
      );
  }

  // Gestures.

  void _pointerDown(PointerDownEvent event) {
    _device = event.kind;
    _down = event.localPosition;
    if (!_focus.hasFocus) _focus.requestFocus();
    // A finger stops the page, as it would a sheet of paper.
    if (_motion.isActive) {
      _motion.halt();
      _viewport?.isMoving = false;
    }
    _isHeld = _editor?.pointerDown(event) ?? false;
    final driver = _driver;
    if (driver == null || !_isMouse || _isHeld) return;
    if (event.buttons != kPrimaryButton || driver.selection.isEmpty) return;
    if (HardwareKeyboard.instance.isShiftPressed) {
      driver.extendTo(event.localPosition);
      return;
    }
    driver.clear();
  }

  /// A finger that only stopped a page being turned must not leave it halfway.
  void _pointerUp(PointerEvent event) {
    switch (event) {
      case PointerUpEvent():
        _editor?.pointerUp(event);
      case _:
        _editor?.pointerCancel();
    }
    scheduleMicrotask(_settle);
  }

  void _settle() {
    final viewport = _viewport;
    if (viewport == null || !viewport.isPaged || _motion.isActive) return;
    if (!viewport.isMoving) _motion.release(Offset.zero);
  }

  bool get _isMouse => _device == PointerDeviceKind.mouse;

  bool get _isTrackpad => _device == PointerDeviceKind.trackpad;

  bool get _selectsByDragging => _isMouse && widget.isSelectable;

  void _scaleStart(ScaleStartDetails details) {
    _isScaling = !_isHeld;
    if (_isHeld) return;
    if (_selectsByDragging) {
      _beginSelection();
      return;
    }
    if (!widget.isScrollable) return;
    _motion.halt();
    _startZoom = zoom;
    _lastFocal = details.localFocalPoint;
    _viewport?.isMoving = true;
  }

  void _beginSelection() {
    final driver = _driver;
    if (driver == null) return;
    // Shift goes on with what is selected.
    if (driver.selection.isEmpty) return driver.begin(_down);
    driver.resume();
  }

  void _scaleUpdate(ScaleUpdateDetails details) {
    final viewport = _viewport;
    if (viewport == null || !_isScaling) return;
    final focal = details.localFocalPoint;
    if (_selectsByDragging) {
      _driver?.dragTo(focal);
      return;
    }
    if (!widget.isScrollable) return;
    if (details.scale == 1 && viewport.zoom == _startZoom) {
      _motion.follow(_lastFocal - focal, isTrackpad: _isTrackpad);
    } else {
      viewport.zoomTo(_startZoom * details.scale, focal, from: _lastFocal);
    }
    _lastFocal = focal;
  }

  void _scaleEnd(ScaleEndDetails details) {
    final viewport = _viewport;
    if (viewport == null || !_isScaling) return;
    _isScaling = false;
    if (_selectsByDragging) {
      _driver?.end();
      return;
    }
    if (!widget.isScrollable) return;
    if (viewport.zoom != _startZoom) widget.controller?.changed();
    _motion.release(
      -details.velocity.pixelsPerSecond,
      isTrackpad: _isTrackpad,
    );
  }

  bool get _hasDoubleTap =>
      !_isDrawing &&
      (widget.isSelectable || (widget.hasDoubleTapZoom && widget.isScrollable));

  Future<void> _doubleTapped() async {
    final viewport = _viewport;
    if (viewport == null) return;
    if (_selectsByDragging) {
      final hasWord =
          await _driver?.selectWordAt(_down, isTouch: false) ?? false;
      if (hasWord && mounted) _editor?.selectionEnded();
      return;
    }
    if (!widget.hasDoubleTapZoom || !widget.isScrollable) return;
    final isZoomed = viewport.zoom > 1.01;
    final zoom = switch (isZoomed) {
      true => 1.0,
      false => math.min(2.5, widget.maxZoom),
    };
    const duration = Duration(milliseconds: 200);
    unawaited(_animateZoom(zoom, _down, duration, Curves.easeOut));
  }

  Future<void> _longPressed(LongPressStartDetails details) async {
    final driver = _driver;
    if (driver == null) return;
    if (_isMouse) return _beginSelection();
    final turn = _turn;
    final hasWord = await driver.selectWordAt(
      details.localPosition,
      isTouch: true,
    );
    if (!hasWord || !mounted || turn != _turn) return;
    unawaited(Feedback.forLongPress(context));
  }

  void _longPressMoved(LongPressMoveUpdateDetails details) {
    final driver = _driver;
    if (driver == null || driver.selection.isEmpty) return;
    if (!driver.isDragging) driver.resume();
    driver.dragTo(details.localPosition);
  }

  Future<void> _secondaryTapped(TapUpDetails details) async {
    final driver = _driver;
    if (driver == null) return;
    final turn = _turn;
    if (driver.selection.isEmpty) {
      final hasWord = await driver.selectWordAt(
        details.localPosition,
        isTouch: false,
      );
      if (!hasWord || !mounted || turn != _turn) return;
    }
    driver.showMenu(details.localPosition);
  }

  void _signal(PointerSignalEvent event) {
    final viewport = _viewport;
    if (viewport == null || !widget.isScrollable) return;
    if (event is PointerScaleEvent) {
      _motion.halt();
      viewport.zoomTo(viewport.zoom * event.scale, event.localPosition);
      widget.controller?.changed();
      return;
    }
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final keys = HardwareKeyboard.instance;
      if (keys.isControlPressed || keys.isMetaPressed) {
        _motion.halt();
        final factor = math.exp(-event.scrollDelta.dy / 400);
        viewport.zoomTo(viewport.zoom * factor, event.localPosition);
        widget.controller?.changed();
        return;
      }
      if (viewport.isPaged) return _wheelTurned(event.scrollDelta);
      _motion.halt();
      viewport.isMoving = false;
      var delta = event.scrollDelta;
      // A Mac does this itself.
      if (keys.isShiftPressed && delta.dx == 0) delta = Offset(delta.dy, 0);
      // A wheel only turns one way, whatever way the pages go.
      if (viewport.layout.isSideways && delta.dx == 0) {
        delta = switch (widget.readingDirection) {
          TextDirection.ltr => Offset(delta.dy, 0),
          TextDirection.rtl => Offset(-delta.dy, 0),
        };
      }
      viewport.moveTo(viewport.offset + delta);
    });
  }

  /// Turns one page for a turn of the wheel, however many events it sends.
  void _wheelTurned(Offset delta) {
    final viewport = _viewport;
    if (viewport == null) return;
    final isSameTurn = _sinceWheel.elapsedMilliseconds < 180;
    _sinceWheel.reset();
    if (_motion.isActive) return;
    if (viewport.moveWithinRow(viewport.offset + delta) || isSameTurn) return;
    final isMirrored =
        delta.dx.abs() > delta.dy.abs() &&
        widget.readingDirection == TextDirection.rtl;
    final step = switch (delta.dx + delta.dy > 0) {
      true => 1,
      false => -1,
    };
    _motion.turnPage(switch (isMirrored) {
      true => -step,
      false => step,
    });
  }

  // Links.

  /// The links on [page] if they have been read. Reads them otherwise.
  List<PageLink>? _linksOf(int page) {
    final links = _links[page];
    if (links == null) unawaited(_readLinks(page));
    return links;
  }

  Future<List<PageLink>> _readLinks(int page) =>
      _readingLinks[page] ??= _fetchLinks(page);

  Future<List<PageLink>> _fetchLinks(int page) async {
    final turn = _turn;
    try {
      final links = await document.links(page);
      if (!mounted || turn != _turn) return const [];
      _links[page] = links;
      // Screen readers are told about them.
      if (links.isNotEmpty) setState(() {});
      return links;
    } on Object {
      // A page that cannot be read leads nowhere.
      return const [];
    }
  }

  static PageLink? _linkAt(List<PageLink>? links, Offset at) {
    if (links == null) return null;
    for (final link in links) {
      final area = Rect.fromLTRB(link.left, link.top, link.right, link.bottom);
      if (area.inflate(0.01).contains(at)) return link;
    }
    return null;
  }

  Future<void> _tapped(TapUpDetails details) async {
    // Links under a drawing are not for the pen.
    if (_editor?.takeDrawn() ?? false) return;
    final driver = _driver;
    if (driver != null && !driver.selection.isEmpty) {
      driver.clear();
      return;
    }
    final hit = _viewport?.hit(details.localPosition);
    if (hit == null) return;
    final (page, at) = hit;
    final turn = _turn;
    final links = await _readLinks(page);
    if (!mounted || turn != _turn) return;
    final link = _linkAt(links, at);
    if (link != null) return _open(link);
    final isUsed = await _editor?.tap(page, at) ?? false;
    if (isUsed || !mounted || turn != _turn) return;
    widget.onTap?.call(page, at);
  }

  void _open(PageLink link) {
    final uri = link.uri;
    if (uri != null) {
      widget.onLink?.call(uri);
      return;
    }
    if (widget.followsLinks) show(link.page, x: link.x, y: link.y);
  }

  void _hovered(PointerHoverEvent event) {
    final cursor = _cursorAt(event.localPosition);
    if (cursor != _cursor) setState(() => _cursor = cursor);
  }

  MouseCursor _cursorAt(Offset position) {
    final hit = _viewport?.hit(position);
    if (hit == null) return MouseCursor.defer;
    final (page, at) = hit;
    if (_linkAt(_linksOf(page), at) != null) return SystemMouseCursors.click;
    if (_editor?.cursorAt(page, at) case final cursor?) return cursor;
    if (!widget.isSelectable) return MouseCursor.defer;
    final text = _driver?.selection.textOf(page);
    final isOnText = text != null && text.letterAt(at.dx, at.dy, slack: 1) >= 0;
    return switch (isOnText) {
      true => SystemMouseCursors.text,
      false => MouseCursor.defer,
    };
  }

  // Keys and screen readers.

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final viewport = _viewport;
    final driver = _driver;
    if (viewport == null || driver == null) return KeyEventResult.ignored;
    // What is typed into a field is not for the pages.
    if (!_focus.hasPrimaryFocus) return KeyEventResult.ignored;
    if (_editor?.handleKey(event) ?? false) return KeyEventResult.handled;
    final isUsed = handleViewKey(
      event,
      viewport: viewport,
      motion: _motion,
      driver: driver,
      isSelectable: widget.isSelectable,
      isScrollable: widget.isScrollable,
    );
    return switch (isUsed) {
      true => KeyEventResult.handled,
      false => KeyEventResult.ignored,
    };
  }

  void _scrollBy(double share) {
    final viewport = _viewport;
    if (viewport == null) return;
    _motion.halt();
    if (viewport.isPaged) return _motion.turnPage(share.sign.toInt());
    viewport.moveTo(
      viewport.offset +
          switch (viewport.layout.isSideways) {
            true => Offset(_size.width * share, 0),
            false => Offset(0, _size.height * share),
          },
    );
  }

  Widget _buildPages() => Semantics(
    container: true,
    explicitChildNodes: true,
    onScrollUp: () => _scrollBy(0.8),
    onScrollDown: () => _scrollBy(-0.8),
    onScrollLeft: switch (widget.scrollDirection) {
      Axis.horizontal => () => _scrollBy(0.8),
      Axis.vertical => null,
    },
    onScrollRight: switch (widget.scrollDirection) {
      Axis.horizontal => () => _scrollBy(-0.8),
      Axis.vertical => null,
    },
    child: MouseRegion(
      cursor: _cursor,
      onHover: _hovered,
      child: Listener(
        onPointerSignal: _signal,
        onPointerDown: _pointerDown,
        onPointerMove: (event) => _editor?.pointerMove(event),
        onPointerUp: _pointerUp,
        onPointerCancel: _pointerUp,
        onPointerPanZoomStart: (event) => _device = event.kind,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onScaleStart: _scaleStart,
          onScaleUpdate: _scaleUpdate,
          onScaleEnd: _scaleEnd,
          // Without it, a tap doesn't have to wait for another.
          onDoubleTap: switch (_hasDoubleTap) {
            true => _doubleTapped,
            false => null,
          },
          onTapUp: (details) => unawaited(_tapped(details)),
          onLongPressStart: switch (widget.isSelectable && !_isDrawing) {
            true => (details) => unawaited(_longPressed(details)),
            false => null,
          },
          onLongPressMoveUpdate: _longPressMoved,
          onLongPressEnd: (_) => _driver?.end(),
          onSecondaryTapUp: switch (widget.isSelectable) {
            true => (details) => unawaited(_secondaryTapped(details)),
            false => null,
          },
          child: PdfSurface(
            viewport: _viewport,
            pixelRatio: _pixelRatio,
            onLayout: _layout,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (error != null) {
      final question = widget.passwordBuilder;
      final kind = switch (error) {
        PdfException(:final error) => error,
        _ => null,
      };
      final isLocked =
          kind == PdfError.passwordRequired ||
          kind == PdfError.passwordIncorrect;
      if (question != null && isLocked) {
        return question(
          context,
          isWrong: kind == PdfError.passwordIncorrect,
          open: _tryPassword,
        );
      }
      return widget.errorBuilder?.call(context, error) ??
          const SizedBox.expand();
    }
    final viewport = _viewport;
    final driver = _driver;
    final editor = _editor;
    final style = DefaultSelectionStyle.of(context);
    return Focus(
      focusNode: _focus,
      autofocus: widget.autofocus,
      includeSemantics: false,
      onKeyEvent: _key,
      child: Stack(
        alignment: Alignment.topLeft,
        fit: StackFit.expand,
        children: [
          _buildPages(),
          if (viewport != null && driver != null)
            ViewLayers(
              viewport: viewport,
              driver: driver,
              handleColor: style.cursorColor ?? const Color(0xFF2F7CF6),
              linksOf: _linksOf,
              onLink: _open,
              toolbarBuilder: widget.toolbarBuilder,
              pageOverlayBuilder: widget.pageOverlayBuilder,
              editor: editor,
            ),
          if (editor != null) ?widget.editing?.layer(editor),
          if (viewport == null)
            if (widget.loadingBuilder case final build?)
              ValueListenableBuilder(
                valueListenable: _share,
                builder: (context, share, _) => build(context, share),
              ),
          if (viewport != null && widget.hasScrollbar)
            ViewScrollbar(
              viewport: viewport,
              color: switch (_isDark) {
                true => const Color(0x99FFFFFF),
                false => const Color(0x80000000),
              },
              onDrag: _motion.halt,
              onDragEnd: _settle,
            ),
        ],
      ),
    );
  }
}
