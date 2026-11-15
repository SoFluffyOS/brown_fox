import 'dart:async';

import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/paint/box_overlay.dart';
import 'package:fluffy_render/src/paint/html_painter.dart';
import 'package:fluffy_render/src/widgets/find_highlights.dart';
import 'package:fluffy_render/src/widgets/idle_layout.dart';
import 'package:fluffy_render/src/widgets/page_tiles.dart';
import 'package:fluffy_render/src/widgets/viewport_controller.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// Shows a [FluffyDocument]: lays it out for the box it is given, paints the
/// visible part at the controller's scroll offset, and draws a scrollbar.
/// A dirty document asks for a relayout; only dirty boxes are laid out again.
class RenderHtmlViewport extends RenderBox {
  RenderHtmlViewport({
    required FluffyDocument document,
    required HtmlViewportController controller,
    int highlightNode = -1,
    FindHighlights? findHighlights,
  }) : _document = document,
       _findHighlights = findHighlights,
       _highlightNode = highlightNode,
       _controller = controller,
       _painter = HtmlPainter(document);

  FluffyDocument _document;
  HtmlViewportController _controller;
  HtmlPainter _painter;

  /// The page recorded in bands, so scrolling replays what it showed before
  /// and records only what scrolls in.
  final PageTiles _tiles = PageTiles();

  /// How many bands or views of the page were recorded, for tests and
  /// profiling.
  int get pagesRecorded => _tiles.recorded;

  /// Document height recorded so far, for tests and profiling.
  double get recordedHeight => _tiles.recordedHeight;

  /// Bytes of the recordings kept for scrolling.
  int get recordedBytes => _tiles.bytes;

  FindHighlights? _findHighlights;
  final Paint _findPaint = Paint();
  final Paint _thumb = Paint();
  final BoxModelOverlay _overlay = BoxModelOverlay();
  int _highlightNode;

  /// The element whose box model is drawn over the page, or `-1`.
  int get highlightNode => _highlightNode;

  set highlightNode(int value) {
    if (value == _highlightNode) return;
    _highlightNode = value;
    markNeedsPaint();
  }

  /// Matches painted over the page.
  FindHighlights? get findHighlights => _findHighlights;

  set findHighlights(FindHighlights? value) {
    if (identical(value, _findHighlights)) return;
    if (attached) _findHighlights?.removeListener(markNeedsPaint);
    _findHighlights = value;
    if (attached) value?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  FluffyDocument get document => _document;

  set document(FluffyDocument value) {
    if (identical(value, _document)) return;
    if (attached) {
      _document.removeListener(_documentChanged);
      _document.repaints.removeListener(markNeedsPaint);
    }
    _document = value;
    // A page just shown is handled as one that moves: it is about to be.
    _lastMove
      ..reset()
      ..start();
    _forgetPage();
    _painter.dispose();
    _painter = HtmlPainter(value);
    if (attached) {
      value.addListener(_documentChanged);
      value.repaints.addListener(markNeedsPaint);
    }
    markNeedsLayout();
  }

  HtmlViewportController get controller => _controller;

  set controller(HtmlViewportController value) {
    if (identical(value, _controller)) return;
    if (attached) _controller.removeListener(_controllerChanged);
    _controller = value;
    if (attached) value.addListener(_controllerChanged);
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _document.addListener(_documentChanged);
    _document.repaints.addListener(markNeedsPaint);
    _controller.addListener(_controllerChanged);
    _findHighlights?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    idleLayout.cancel();
    _cancelRecordAhead();
    _document.removeListener(_documentChanged);
    _document.repaints.removeListener(markNeedsPaint);
    _controller.removeListener(_controllerChanged);
    _findHighlights?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    idleLayout.cancel();
    _cancelRecordAhead();
    _tiles.dispose();
    _painter.dispose();
    super.dispose();
  }

  void _forgetPage() => _tiles.forget();

  void _documentChanged() => markNeedsLayout();

  var _laidOutZoom = 1.0;
  var _laidOutSize = Size.zero;

  /// Since the view last scrolled or zoomed. A restyle is cut over frames
  /// only while the page moves, when a frame that waits for it would show;
  /// otherwise it runs in one frame and the page settles sooner.
  final Stopwatch _lastMove = Stopwatch();
  static const _moving = Duration(milliseconds: 500);

  /// A zoom change reflows the page; a scroll only repaints it, unless it
  /// comes near the part of the page layout has not reached.
  void _controllerChanged() {
    _lastMove
      ..reset()
      ..start();
    idleLayout.yieldToInput();
    final zoom = _controller.zoom;
    final bottom = _controller.scrollY + size.height / zoom;
    // While a script task is stopped half-way the page scrolls over what
    // it laid out before; the rest comes when the task is done.
    final reaches =
        !_document.isTaskStopped && _document.needsLayoutFor(bottom);
    // Fixed boxes placed against anchors pick their positions by the view.
    final engine = _document.layout..setPageScroll(_controller.scrollY);
    final choosesByView = engine.anchorScrolls.followsPage;
    final reflows = zoom != _laidOutZoom || reaches || choosesByView;
    switch (reflows) {
      case true:
        markNeedsLayout();
      case false:
        markNeedsPaint();
    }
  }

  /// The page paints into a layer of its own, so a frame of the page does
  /// not repaint what is around it, and the window around it does not
  /// record the page again.
  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void performLayout() {
    final zoom = _controller.zoom;
    final resized = zoom != _laidOutZoom || size != _laidOutSize;
    _laidOutZoom = zoom;
    _laidOutSize = size;
    final viewHeight = size.height / zoom;
    final height = _document.pump(
      size.width / zoom,
      viewHeight,
      visibleBottom: _controller.scrollY + viewHeight,
      sliced:
          _document.restyleInSlices ||
          (_lastMove.isRunning && _lastMove.elapsed < _moving),
    );
    // A restyle left for the next frame goes on there; this one shows the
    // page as laid out before, from what was recorded of it.
    final restyling = _document.restyleLeft;
    if (restyling) {
      SchedulerBinding.instance.scheduleFrameCallback((_) {
        if (attached) markNeedsLayout();
      });
    }
    // A new size can move anything, whether or not the document said so.
    if (resized) _forgetPage();
    if (!resized && !restyling) _tiles.relaidOut();
    _controller.updateExtent(height, size.height / zoom);
    _findHighlights?.layoutChanged((size.width / zoom, zoom));
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final scrollY = _controller.scrollY;
    final zoom = _controller.zoom;
    canvas.save();
    canvas.clipRect(offset & size);
    canvas.translate(offset.dx, offset.dy);
    canvas.scale(zoom);
    canvas.translate(0, -scrollY);
    final visible = Rect.fromLTWH(
      0,
      scrollY,
      size.width / zoom,
      size.height / zoom,
    );
    _paintPage(canvas, visible, zoom);
    _overlay.paint(canvas, _document, _highlightNode, visible);
    _paintFindMatches(canvas, visible);
    canvas.restore();
    _paintScrollbar(canvas, offset);
    _document.markPainted();
    idleLayout.framePainted(_document);
    _scheduleRecordAhead();
  }

  /// Records the page past the edge a scroll moves towards between frames,
  /// a band at a time, so a frame of the scroll replays recordings.
  Timer? _recordAhead;

  /// How far past the view a scroll finds the page recorded, in views.
  static const _recordedAheadViews = 1.0;

  /// The most one band recorded between frames covers, in views.
  static const _bandViews = 0.5;

  void _scheduleRecordAhead() {
    _recordAhead?.cancel();
    _recordAhead = Timer(Duration.zero, _recordAheadBand);
  }

  void _cancelRecordAhead() {
    _recordAhead?.cancel();
    _recordAhead = null;
  }

  void _recordAheadBand() {
    _recordAhead = null;
    if (!attached || !hasSize || _document.isDisposed) return;
    final zoom = _controller.zoom;
    final view = size.height / zoom;
    final visible = Rect.fromLTWH(
      0,
      _controller.scrollY,
      size.width / zoom,
      view,
    );
    final recorded = _tiles.recordAhead(
      visible,
      painter: _painter,
      changes: _document.changeCount,
      repaints: _document.repaintCount,
      zoom: zoom,
      distance: view * _recordedAheadViews,
      step: view * _bandViews,
      laidOutTo: _document.layout.deferral.laidOutTo,
    );
    if (recorded) _recordAhead = Timer(Duration.zero, _recordAheadBand);
  }

  /// Lays out the page below the view between frames.
  late final IdleLayout idleLayout = IdleLayout(onLaidOut: _laidOutAhead);

  /// Idle layout corrected estimates below the view, which moves nothing
  /// shown but the scrollbar.
  void _laidOutAhead(double height) {
    if ((height - _controller.contentHeight).abs() < 0.5) return;
    _controller.updateExtent(height, size.height / _controller.zoom);
    markNeedsPaint();
  }

  /// Paints [visible] from the recorded strips that still hold, recording
  /// the ones that scroll in.
  void _paintPage(Canvas canvas, Rect visible, double zoom) {
    _tiles.paint(
      canvas,
      visible,
      painter: _painter,
      changes: _document.changeCount,
      repaints: _document.repaintCount,
      zoom: zoom,
      laidOutTo: _document.layout.deferral.laidOutTo,
    );
  }

  void _paintFindMatches(Canvas canvas, Rect visible) {
    final highlights = _findHighlights;
    if (highlights == null) return;
    final matches = highlights.matches;
    for (var index = 0; index < matches.length; index++) {
      final isCurrent = index == highlights.current;
      _findPaint.color = switch (isCurrent) {
        true => const Color(0xB3FF9632),
        false => const Color(0x80FFE600),
      };
      for (final rect in matches[index].rects) {
        if (rect.bottom < visible.top || rect.top > visible.bottom) continue;
        canvas.drawRect(rect, _findPaint);
      }
    }
  }

  /// The bar along the bottom of a page wider than the view.
  void _paintAcrossScrollbar(Canvas canvas, Offset offset) {
    final engine = _document.layout;
    final (least, most) = engine.acrossRange;
    final reach = most - least;
    if (reach <= 0) return;
    final track = size.width;
    final content = engine.documentWidth * _controller.zoom;
    final thumbWidth = (track * track / content).clamp(24.0, track);
    final travel = track - thumbWidth;
    final left = travel * ((engine.scrolledAcross - least) / reach);
    _thumb.color = const Color(0x66808080);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          offset.dx + left + 2,
          offset.dy + size.height - 8,
          thumbWidth - 4,
          6,
        ),
        const Radius.circular(3),
      ),
      _thumb,
    );
  }

  void _paintScrollbar(Canvas canvas, Offset offset) {
    _paintAcrossScrollbar(canvas, offset);
    final maxScroll = _controller.maxScroll;
    if (maxScroll <= 0) return;
    final track = size.height;
    final content = _controller.contentHeight * _controller.zoom;
    final thumbHeight = (track * track / content).clamp(24.0, track);
    final travel = track - thumbHeight;
    final top = travel * (_controller.scrollY / maxScroll);
    _thumb.color = const Color(0x66808080);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          offset.dx + size.width - 8,
          offset.dy + top + 2,
          6,
          thumbHeight - 4,
        ),
        const Radius.circular(3),
      ),
      _thumb,
    );
  }
}
