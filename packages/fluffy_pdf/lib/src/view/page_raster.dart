import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_pdf/src/engine/engine_client.dart';
import 'package:fluffy_pdf/src/engine/engine_host.dart';
import 'package:fluffy_pdf/src/raster/raster_ticket.dart';
import 'package:fluffy_pdf/src/render/page_picture.dart';

final class _Tile {
  _Tile(this.image, this.rect, this.scale);

  final ui.Image image;

  /// The part of the page it shows, in pixels at [scale].
  final ui.Rect rect;
  final double scale;

  void draw(ui.Canvas canvas, ui.Offset corner, double at) {
    final factor = at / scale;
    canvas.drawImageRect(
      image,
      ui.Offset.zero & ui.Size(image.width.toDouble(), image.height.toDouble()),
      ui.Rect.fromLTRB(
        corner.dx + rect.left * factor,
        corner.dy + rect.top * factor,
        corner.dx + rect.right * factor,
        corner.dy + rect.bottom * factor,
      ),
      ui.Paint()..filterQuality = ui.FilterQuality.low,
    );
  }

  void dispose() => image.dispose();
}

/// Shows a page that is too heavy to be drawn anew for every frame.
///
/// It keeps an image of the whole page, and when that is not sharp enough
/// another one of the part that is in view.
final class PageRaster {
  PageRaster({
    required this.handle,
    required this.index,
    required this.width,
    required this.height,
    required this.paper,
    required this.visible,
    required this.onChange,
  });

  final int handle;
  final int index;

  /// The size of the page in points.
  final double width;
  final double height;

  final int paper;

  /// Finds the part of the page that is in view, in points.
  final ui.Rect Function() visible;

  final void Function() onChange;

  /// The image of the whole page, if it is on its way.
  RasterTicket? ticket;

  /// The image that is waited for.
  RasterTicket? _awaited;

  /// Draws the page if the engine cannot.
  ui.Picture? _picture;

  ui.Picture? get picture => _picture;

  set picture(ui.Picture? value) {
    // Images may have come in since.
    _drop();
    _picture = value;
  }

  double _scale = 0;
  _Tile? _whole;
  _Tile? _detail;
  bool _isBusy = false;
  bool _isDisposed = false;

  bool get hasImage => _whole != null || _detail != null;

  ui.Rect _page(double scale) => ui.Rect.fromLTWH(
    0,
    0,
    math.max(1, (width * scale).roundToDouble()),
    math.max(1, (height * scale).roundToDouble()),
  );

  static bool _isSmall(ui.Rect page) => isSmallRaster(page.width, page.height);

  /// Draws what is missing for the view at [scale] pixels to the point.
  Future<void> update(double scale) async {
    _scale = scale;
    if (_isBusy) return;
    _isBusy = true;
    try {
      while (!_isDisposed) {
        final _Tile tile;
        final bool isWhole;
        final ticket = this.ticket;
        if (ticket != null) {
          this.ticket = null;
          isWhole = true;
          tile = await _receive(ticket);
        } else {
          final job = _nextJob();
          if (job == null) return;
          final (rect, at, isAll) = job;
          isWhole = isAll;
          final drawn = await _draw(rect, at);
          if (drawn == null) return;
          tile = drawn;
        }
        if (_isDisposed) {
          tile.dispose();
          return;
        }
        if (isWhole) {
          _whole?.dispose();
          _whole = tile;
        } else {
          _detail?.dispose();
          _detail = tile;
        }
        onChange();
      }
    } finally {
      _isBusy = false;
    }
  }

  (ui.Rect, double, bool)? _nextJob() {
    final page = _page(_scale);
    final whole = _whole;
    if (whole != null && whole.scale == _scale) return null;
    if (_isSmall(page)) return (page, _scale, true);
    final needed = _needed(_scale);
    final detail = _detail;
    final isSharp =
        needed.isEmpty ||
        (detail != null &&
            detail.scale == _scale &&
            _covers(detail.rect, needed));
    if (!isSharp) {
      // A little more than what is in view lets the page move a bit.
      final rect = needed.inflate(48).intersect(page);
      return (rect, _scale, false);
    }
    if (whole != null) return null;
    final scale = math.sqrt(maxRasterArea / 3 / (width * height));
    return (_page(scale), scale, true);
  }

  static bool _covers(ui.Rect outer, ui.Rect inner) =>
      outer.left <= inner.left &&
      outer.top <= inner.top &&
      outer.right >= inner.right &&
      outer.bottom >= inner.bottom;

  ui.Rect _needed(double scale) {
    final view = visible();
    if (view.isEmpty) return ui.Rect.zero;
    final rect = ui.Rect.fromLTRB(
      (view.left * scale).floorToDouble(),
      (view.top * scale).floorToDouble(),
      (view.right * scale).ceilToDouble(),
      (view.bottom * scale).ceilToDouble(),
    ).intersect(_page(scale));
    if (rect.width < 1 || rect.height < 1) return ui.Rect.zero;
    return rect;
  }

  Future<_Tile?> _draw(ui.Rect rect, double scale) async {
    final width = math.max(1, rect.width.toInt());
    final height = math.max(1, rect.height.toInt());
    final picture = _picture;
    if (picture != null) {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
        ..drawColor(ui.Color(paper), ui.BlendMode.src)
        ..translate(-rect.left, -rect.top)
        ..scale(scale)
        ..drawPicture(picture);
      final scaled = recorder.endRecording();
      final image = scaled.toImageSync(width, height);
      scaled.dispose();
      return _Tile(image, rect, scale);
    }
    final ticket = await EngineClient.instance.raster(
      RasterCall(
        handle,
        index,
        scale,
        left: rect.left.toInt(),
        top: rect.top.toInt(),
        width: width,
        height: height,
        paper: paper,
      ),
    );
    if (ticket == null) return null;
    if (_isDisposed) {
      EngineClient.instance.discard(ticket);
      return null;
    }
    return _receive(ticket);
  }

  Future<_Tile> _receive(RasterTicket ticket) async {
    _awaited = ticket;
    final image = await receive(ticket);
    _awaited = null;
    return _Tile(
      image,
      ui.Rect.fromLTWH(
        ticket.left.toDouble(),
        ticket.top.toDouble(),
        ticket.width.toDouble(),
        ticket.height.toDouble(),
      ),
      ticket.scale,
    );
  }

  /// Draws the page on [canvas] at [scale], with its corner at [corner].
  /// Returns false if more has to be drawn for the view to be sharp.
  bool paint(ui.Canvas canvas, ui.Offset corner, double scale) {
    final whole = _whole;
    final detail = _detail;
    whole?.draw(canvas, corner, scale);
    if (whole == null || whole.scale != scale) {
      detail?.draw(canvas, corner, scale);
    }
    return _isBusy || _nextJob() == null;
  }

  void _drop() {
    _whole?.dispose();
    _detail?.dispose();
    _whole = null;
    _detail = null;
  }

  void dispose() {
    _isDisposed = true;
    _drop();
    final ticket = this.ticket;
    if (ticket != null) EngineClient.instance.discard(ticket);
    final awaited = _awaited;
    if (awaited != null) EngineClient.instance.giveUp(awaited);
  }
}
