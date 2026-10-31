import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_render/src/paint/html_painter.dart';
import 'package:fluffy_render/src/paint/page_layers.dart';

/// One recorded stretch of the page, from [top] to [bottom] in document y.
final class _Strip {
  _Strip(this.top, this.bottom, this.picture, this.moving);

  final double top;
  final double bottom;
  final ui.Picture picture;
  final MovingBoxes moving;
}

/// Recordings of the page in horizontal strips, replayed while it scrolls.
///
/// The strips cover one unbroken stretch of the document around the view.
/// A frame that scrolls records one new strip at the edge it scrolls
/// towards, as tall as the scroll step, so the cost of a frame follows how
/// far it scrolled instead of arriving all at once when a large recording
/// runs out. A change to the document while the view stands still records
/// exactly the view. Strips are kept under [maxBytes]; the ones farthest
/// from the view go first. Nothing past what layout reached is kept, since
/// layout ahead of the view fills it in later without a change to the
/// document.
final class PageTiles {
  PageTiles({this.maxBytes = 12 * 1024 * 1024});

  /// Recorded bytes kept at most, as the recordings report them.
  final int maxBytes;

  final List<_Strip> _strips = [];
  var _width = 0.0;
  var _zoom = 1.0;
  var _changes = -1;
  var _repaints = -1;
  var _bytes = 0;

  /// The view recorded while it stood still, with its animated boxes on
  /// their own so a frame of their animations replays it.
  PageLayers? _view;
  var _viewRect = ui.Rect.zero;
  var _lastTop = double.nan;

  /// Whether the view last moved down the page, where [recordAhead] goes.
  var _movingDown = true;

  /// Whether a fixed or sticky box inside a clip or layer ties what was
  /// recorded to its scroll offset, so this state of the document is painted
  /// directly.
  var _scrollBound = false;

  /// Strips and views recorded, for tests and profiling.
  int recorded = 0;

  /// Document height recorded so far, for tests and profiling.
  double recordedHeight = 0;

  /// Bytes of the recordings kept now.
  int get bytes => _bytes + (_view?.approximateBytesUsed ?? 0);

  /// Strips kept now.
  int get stripCount => _strips.length;

  /// Paints the document rectangle [visible] from recordings that still hold
  /// for [changes], [repaints] and [zoom], recording what is missing with
  /// [painter].
  void paint(
    ui.Canvas canvas,
    ui.Rect visible, {
    required HtmlPainter painter,
    required int changes,
    required double zoom,
    int repaints = 0,
    double laidOutTo = double.infinity,
  }) {
    final step = switch (_lastTop.isNaN) {
      true => 0.0,
      false => visible.top - _lastTop,
    };
    _lastTop = visible.top;
    if (step != 0) _movingDown = step > 0;
    _sync(visible, changes, repaints, zoom, painter);
    if (_scrollBound) {
      painter.paint(canvas, visible);
      return;
    }
    if (visible.bottom > laidOutTo) {
      painter.paint(canvas, visible);
      return;
    }
    if (_view case final view? when _viewRect == visible) {
      painter.replay(canvas, view);
      painter.paintMoving(
        canvas,
        visible,
        boxes: view.moving,
        recordingsFor: _recordingsKey,
      );
      return;
    }
    final covered =
        _strips.isNotEmpty &&
        _strips.first.top <= visible.top &&
        _strips.last.bottom >= visible.bottom;
    if (!covered && step == 0) {
      _paintView(canvas, visible, painter);
      return;
    }
    if (!_extend(visible, step, painter, laidOutTo)) {
      painter.paint(canvas, visible);
      return;
    }
    final shown = [
      for (final strip in _strips)
        if (strip.bottom > visible.top && strip.top < visible.bottom) strip,
    ];
    for (final strip in shown) {
      canvas.drawPicture(strip.picture);
    }
    painter.paintMoving(
      canvas,
      visible,
      boxes: MovingBoxes.merge(shown.map((strip) => strip.moving)),
      recordingsFor: _recordingsKey,
    );
    _forgetView();
    _trim(visible);
  }

  /// Records, between frames, up to [step] more of the page past the edge
  /// the view last moved towards, while what is recorded ahead of [visible]
  /// is shorter than [distance], so the next frames of a scroll replay
  /// recordings instead of making them. Only a page that is scrolling has
  /// strips to extend; whether anything was recorded.
  bool recordAhead(
    ui.Rect visible, {
    required HtmlPainter painter,
    required int changes,
    required int repaints,
    required double zoom,
    required double distance,
    required double step,
    double laidOutTo = double.infinity,
  }) {
    final current =
        changes == _changes &&
        repaints == _repaints &&
        zoom == _zoom &&
        visible.width == _width;
    if (!current || _scrollBound || _strips.isEmpty) return false;
    if (_bytes >= maxBytes) return false;
    final first = _strips.first;
    final last = _strips.last;
    final showsRecorded =
        first.top <= visible.top && last.bottom >= visible.bottom;
    if (!showsRecorded) return false;
    if (_movingDown) {
      final edge = last.bottom;
      final end = math.min(
        laidOutTo,
        math.min(visible.bottom + distance, edge + step),
      );
      if (end <= edge) return false;
      final made = _record(edge, end, visible, painter, atEnd: true);
      _trim(visible);
      return made;
    }
    final edge = first.top;
    final start = math.max(0.0, math.max(visible.top - distance, edge - step));
    if (start >= edge) return false;
    final made = _record(start, edge, visible, painter, atEnd: false);
    _trim(visible);
    return made;
  }

  /// Told that the page was laid out again: what is recorded goes at the
  /// next frame, unless all that changed lies inside the fixed and sticky
  /// boxes the recordings leave out.
  void relaidOut() => _relaidOut = true;

  var _relaidOut = false;

  /// Drops every recording.
  void forget() {
    _forgetStrips();
    _forgetView();
  }

  void _forgetStrips() {
    for (final strip in _strips) {
      strip.picture.dispose();
    }
    _strips.clear();
    _bytes = 0;
  }

  void dispose() => forget();

  void _forgetView() {
    _view?.dispose();
    _view = null;
  }

  /// The state of the page sticky boxes are recorded for. A change to the
  /// document is left out: the painter keeps the recording of each box
  /// nothing in which changed.
  Object get _recordingsKey => (_repaints, _zoom, _width);

  void _sync(
    ui.Rect visible,
    int changes,
    int repaints,
    double zoom,
    HtmlPainter painter,
  ) {
    final relaidOut = _relaidOut;
    _relaidOut = false;
    final sameView = zoom == _zoom && visible.width == _width;
    final sameContent = changes == _changes && sameView;
    if (sameContent && repaints == _repaints && !relaidOut) return;
    final keeps =
        changes != _changes &&
        sameView &&
        repaints == _repaints &&
        !_scrollBound &&
        painter.changeStaysIn([
          for (final strip in _strips) strip.moving,
          ?_view?.moving,
        ]);
    if (keeps) {
      _changes = changes;
      return;
    }
    if (sameContent && repaints == _repaints) {
      forget();
      return;
    }
    _repaints = repaints;
    // Only animated values moved: the view replays with them.
    if (sameContent && (_view?.replayable ?? false)) {
      _forgetStrips();
      return;
    }
    forget();
    _changes = changes;
    _zoom = zoom;
    _width = visible.width;
    _scrollBound = false;
  }

  /// Records what the strips lack to cover [visible] and, past the edge the
  /// view moves towards, one more [step]; false when the page turned out
  /// tied to its offset.
  bool _extend(
    ui.Rect visible,
    double step,
    HtmlPainter painter,
    double laidOutTo,
  ) {
    // A step longer than the view jumps past anything recorded ahead of it.
    final ahead = switch (step.abs() > visible.height) {
      true => 0.0,
      false => math.max(step.abs(), visible.height / 8),
    };
    final down = step >= 0;
    final want = ui.Rect.fromLTRB(
      visible.left,
      visible.top -
          switch (down) {
            true => 0.0,
            false => ahead,
          },
      visible.right,
      math.min(
        laidOutTo,
        visible.bottom +
            switch (down) {
              true => ahead,
              false => 0.0,
            },
      ),
    );
    final touches =
        _strips.isNotEmpty &&
        _strips.first.top <= visible.bottom &&
        _strips.last.bottom >= visible.top;
    if (!touches) {
      forget();
      return _record(want.top, want.bottom, visible, painter, atEnd: true);
    }
    if (want.bottom > _strips.last.bottom &&
        !_record(
          _strips.last.bottom,
          want.bottom,
          visible,
          painter,
          atEnd: true,
        )) {
      return false;
    }
    if (want.top < _strips.first.top &&
        !_record(want.top, _strips.first.top, visible, painter, atEnd: false)) {
      return false;
    }
    return true;
  }

  void _paintView(ui.Canvas canvas, ui.Rect visible, HtmlPainter painter) {
    _forgetView();
    recorded++;
    recordedHeight += visible.height;
    final layers = painter.paintLayers(visible);
    painter.replay(canvas, layers);
    painter.paintMoving(
      canvas,
      visible,
      boxes: layers.moving,
      recordingsFor: _recordingsKey,
    );
    if (!painter.pageIsScrollFree) {
      layers.dispose();
      _scrollBound = true;
      return;
    }
    _view = layers;
    _viewRect = visible;
  }

  /// Records the strip from [top] to [bottom]; false when the page turned
  /// out tied to its offset.
  bool _record(
    double top,
    double bottom,
    ui.Rect visible,
    HtmlPainter painter, {
    required bool atEnd,
  }) {
    recorded++;
    recordedHeight += bottom - top;
    final region = ui.Rect.fromLTRB(visible.left, top, visible.right, bottom);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..clipRect(region, doAntiAlias: false);
    final moving = painter.paintPage(canvas, region);
    final picture = recorder.endRecording();
    if (!painter.pageIsScrollFree) {
      picture.dispose();
      forget();
      _scrollBound = true;
      return false;
    }
    final strip = _Strip(top, bottom, picture, moving);
    switch (atEnd) {
      case true:
        _strips.add(strip);
      case false:
        _strips.insert(0, strip);
    }
    _bytes += picture.approximateBytesUsed;
    return true;
  }

  /// Drops strips from the end farther from [visible] while over budget,
  /// never one that shows.
  void _trim(ui.Rect visible) {
    while (_bytes > maxBytes && _strips.length > 1) {
      final first = _strips.first;
      final last = _strips.last;
      final aboveBy = visible.top - first.bottom;
      final belowBy = last.top - visible.bottom;
      final dropFirst = aboveBy >= belowBy;
      final dropped = switch (dropFirst) {
        true => first,
        false => last,
      };
      final shows =
          dropped.bottom > visible.top && dropped.top < visible.bottom;
      if (shows) return;
      switch (dropFirst) {
        case true:
          _strips.removeAt(0);
        case false:
          _strips.removeLast();
      }
      _bytes -= dropped.picture.approximateBytesUsed;
      dropped.picture.dispose();
    }
  }
}
