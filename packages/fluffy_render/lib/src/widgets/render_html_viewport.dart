import 'dart:ui' as ui;

import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/paint/box_overlay.dart';
import 'package:fluffy_render/src/paint/html_painter.dart';
import 'package:fluffy_render/src/widgets/find_highlights.dart';
import 'package:fluffy_render/src/widgets/viewport_controller.dart';
import 'package:flutter/rendering.dart';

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

  /// The page recorded for a stretch of the document taller than the view, so
  /// scrolling inside it replays the recording instead of painting again.
  ui.Picture? _page;
  var _pageTop = 0.0;
  var _pageBottom = 0.0;
  var _pageChanges = -1;
  var _pageZoom = 1.0;

  /// How many times the page was recorded, for tests and profiling.
  int pagesRecorded = 0;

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
    if (attached) _document.removeListener(_documentChanged);
    _document = value;
    _forgetPage();
    _painter.dispose();
    _painter = HtmlPainter(value);
    if (attached) value.addListener(_documentChanged);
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
    _controller.addListener(_controllerChanged);
    _findHighlights?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _document.removeListener(_documentChanged);
    _controller.removeListener(_controllerChanged);
    _findHighlights?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _forgetPage();
    _painter.dispose();
    super.dispose();
  }

  void _forgetPage() {
    _page?.dispose();
    _page = null;
  }

  void _documentChanged() => markNeedsLayout();

  var _laidOutZoom = 1.0;

  /// A zoom change reflows the page; a scroll only repaints it, unless it
  /// comes near the part of the page layout has not reached.
  void _controllerChanged() {
    final zoom = _controller.zoom;
    final bottom = _controller.scrollY + size.height / zoom;
    final reflows = zoom != _laidOutZoom || _document.needsLayoutFor(bottom);
    switch (reflows) {
      case true:
        markNeedsLayout();
      case false:
        markNeedsPaint();
    }
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void performLayout() {
    final zoom = _controller.zoom;
    _laidOutZoom = zoom;
    // A new size can move anything, whether or not the document said so.
    _pageChanges = -1;
    final viewHeight = size.height / zoom;
    final height = _document.pump(
      size.width / zoom,
      viewHeight,
      visibleBottom: _controller.scrollY + viewHeight,
    );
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
  }

  /// Paints [visible], from the recorded page when it still holds. A change
  /// to the document records exactly the visible part, so a click or a script
  /// does not pay for more than it shows; the first scroll after it records
  /// more of the view ahead of the scroll, and the frames that follow replay it.
  void _paintPage(Canvas canvas, Rect visible, double zoom) {
    _paintRecorded(canvas, visible, zoom);
    _lastTop = visible.top;
  }

  var _lastTop = 0.0;

  void _paintRecorded(Canvas canvas, Rect visible, double zoom) {
    final stale =
        _document.changeCount != _pageChanges ||
        zoom != _pageZoom ||
        _page == null;
    final inside =
        !stale && visible.top >= _pageTop && visible.bottom <= _pageBottom;
    if (inside) {
      if (_page case final page?) {
        canvas.drawPicture(page);
        _painter.paintMoving(canvas, visible);
        return;
      }
    }
    final scrolled = visible.top != _lastTop && _page != null;
    // Scrolling goes on in the same direction, so most of the margin lies
    // ahead of it.
    final down = visible.top >= _lastTop;
    final ahead = switch (scrolled) {
      true => visible.height * 1.5,
      false => 0.0,
    };
    final behind = switch (scrolled) {
      true => visible.height / 4,
      false => 0.0,
    };
    final region = Rect.fromLTRB(
      visible.left,
      visible.top -
          switch (down) {
            true => behind,
            false => ahead,
          },
      visible.right,
      visible.bottom +
          switch (down) {
            true => ahead,
            false => behind,
          },
    );
    pagesRecorded++;
    final recorder = ui.PictureRecorder();
    _painter.paintPage(Canvas(recorder), region);
    final picture = recorder.endRecording();
    _forgetPage();
    if (!_painter.pageIsScrollFree) {
      // Something moves with the scroll inside a clip or a layer, so the
      // recording only fits this offset: draw it and keep nothing.
      canvas.drawPicture(picture);
      picture.dispose();
      _painter.paintMoving(canvas, visible);
      _pageChanges = -1;
      return;
    }
    _page = picture;
    _pageTop = region.top;
    _pageBottom = region.bottom;
    _pageChanges = _document.changeCount;
    _pageZoom = zoom;
    canvas.drawPicture(picture);
    _painter.paintMoving(canvas, visible);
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

  void _paintScrollbar(Canvas canvas, Offset offset) {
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
