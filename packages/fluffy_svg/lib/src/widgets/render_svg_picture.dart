import 'dart:ui' as ui;

import 'package:fluffy_svg/src/document/document.dart';
import 'package:fluffy_svg/src/text/svg_font_families.dart';
import 'package:fluffy_svg/src/widgets/svg_picture_cache.dart';
import 'package:fluffy_svg/src/widgets/svg_raster_cache.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// Lays out and paints a parsed SVG as `RenderImage` lays out a bitmap: a
/// given width and height, else the picture's natural size within the
/// constraints, its aspect ratio kept; the picture fitted into the box by
/// [fit] and [alignment], tinted by [colorFilter].
///
/// With [rasterize] on, the picture is drawn as a bitmap rasterized once
/// at the device pixels it covers (see [SvgRasterCache]) and placed on
/// whole device pixels, as text glyphs are; colors are applied as it is
/// drawn. Larger pictures are drawn as vectors, and those with much to
/// draw from a bitmap too once their size has held for a frame, so zooming
/// makes none; the largest, and any drawn rotated or skewed, stay vectors.
/// A picture a filter blurs is drawn from a bitmap with [rasterize] off
/// too, as its blur would be worked out every frame.
final class RenderSvgPicture extends RenderBox {
  RenderSvgPicture({
    SvgImage? image,
    double? width,
    double? height,
    BoxFit fit = BoxFit.contain,
    AlignmentGeometry alignment = Alignment.center,
    TextDirection? textDirection,
    ColorFilter? colorFilter,
    bool matchTextDirection = false,
    SvgPictureCache? cache,
    double devicePixelRatio = 1,
    bool rasterize = true,
    Color? tint,
    SvgRasterCache? rasterCache,
  }) : _image = image,
       _devicePixelRatio = devicePixelRatio,
       _rasterize = rasterize,
       _tint = tint,
       _rasterCache = rasterCache ?? SvgRasterCache.shared,
       _width = width,
       _height = height,
       _fit = fit,
       _alignment = alignment,
       _textDirection = textDirection,
       _colorFilter = colorFilter,
       _matchTextDirection = matchTextDirection,
       _cache = cache ?? SvgPictureCache.shared;

  SvgImage? _image;

  /// The picture drawn, or null while there is none.
  SvgImage? get image => _image;
  set image(SvgImage? value) {
    if (identical(value, _image)) return;
    final resized =
        value?.width != _image?.width || value?.height != _image?.height;
    if (attached) _unwatch();
    _image = value;
    if (attached) _watch();
    if (resized) {
      markNeedsLayout();
      return;
    }
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _watch();
  }

  @override
  void detach() {
    _unwatch();
    super.detach();
  }

  /// Listens for what makes the cached pictures of the image stale: the
  /// pictures it embeds arriving, and fonts its text is set in arriving.
  void _watch() {
    final picture = _image;
    if (picture == null) return;
    picture.addListener(_stale);
    if (picture.hasText) {
      // The families text is set in are known again before it is redrawn.
      SvgFontFamilies.platform.watchFonts();
      PaintingBinding.instance.systemFonts.addListener(_stale);
    }
  }

  void _unwatch() {
    final picture = _image;
    if (picture == null) return;
    picture.removeListener(_stale);
    PaintingBinding.instance.systemFonts.removeListener(_stale);
  }

  /// Drops the pictures recorded and rasterized before, and paints anew.
  void _stale() {
    final picture = _image;
    if (picture == null) return;
    picture.invalidate();
    _cache.evict(picture);
    _rasterCache.evict(picture);
    markNeedsPaint();
  }

  double? _width;

  /// The width the picture is given, or null to take its own.
  double? get width => _width;
  set width(double? value) {
    if (value == _width) return;
    _width = value;
    markNeedsLayout();
  }

  double? _height;

  /// The height the picture is given, or null to take its own.
  double? get height => _height;
  set height(double? value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  BoxFit _fit;

  /// How the picture fills its box.
  BoxFit get fit => _fit;
  set fit(BoxFit value) {
    if (value == _fit) return;
    _fit = value;
    markNeedsPaint();
  }

  AlignmentGeometry _alignment;

  /// Where the picture sits in its box.
  AlignmentGeometry get alignment => _alignment;
  set alignment(AlignmentGeometry value) {
    if (value == _alignment) return;
    _alignment = value;
    markNeedsPaint();
  }

  TextDirection? _textDirection;

  /// The direction used when [matchTextDirection] is set.
  TextDirection? get textDirection => _textDirection;
  set textDirection(TextDirection? value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsPaint();
  }

  ColorFilter? _colorFilter;

  /// A filter applied to the whole picture.
  ColorFilter? get colorFilter => _colorFilter;
  set colorFilter(ColorFilter? value) {
    if (value == _colorFilter) return;
    _colorFilter = value;
    markNeedsPaint();
  }

  bool _matchTextDirection;

  /// Whether the picture is mirrored in right-to-left text.
  bool get matchTextDirection => _matchTextDirection;
  set matchTextDirection(bool value) {
    if (value == _matchTextDirection) return;
    _matchTextDirection = value;
    markNeedsPaint();
  }

  double _devicePixelRatio;

  /// The device pixel ratio bitmaps are made at.
  double get devicePixelRatio => _devicePixelRatio;
  set devicePixelRatio(double value) {
    if (value == _devicePixelRatio) return;
    _devicePixelRatio = value;
    markNeedsPaint();
  }

  bool _rasterize;

  /// Whether the picture is drawn as a bitmap kept per size, not as vectors.
  bool get rasterize => _rasterize;
  set rasterize(bool value) {
    if (value == _rasterize) return;
    _rasterize = value;
    markNeedsPaint();
  }

  /// The color a picture painted only in `currentColor` is tinted to.
  Color? _tint;

  /// The color a picture painted only in `currentColor` is tinted with.
  Color? get tint => _tint;
  set tint(Color? value) {
    if (value == _tint) return;
    _tint = value;
    markNeedsPaint();
  }

  SvgRasterCache _rasterCache;

  /// Where bitmaps are kept.
  SvgRasterCache get rasterCache => _rasterCache;
  set rasterCache(SvgRasterCache? value) {
    final next = value ?? SvgRasterCache.shared;
    if (identical(next, _rasterCache)) return;
    _rasterCache = next;
    markNeedsPaint();
  }

  ColorFilter? get _effectiveFilter => switch ((_colorFilter, _tint)) {
    (final filter?, _) => filter,
    (null, final color?) => ColorFilter.mode(color, BlendMode.srcIn),
    _ => null,
  };

  SvgPictureCache _cache;

  /// Where vector pictures are kept.
  SvgPictureCache get cache => _cache;
  set cache(SvgPictureCache? value) {
    final next = value ?? SvgPictureCache.shared;
    if (identical(next, _cache)) return;
    _cache = next;
    markNeedsPaint();
  }

  Size? get _natural => switch (_image) {
    final picture? => Size(picture.width, picture.height),
    null => null,
  };

  Size _sizeFor(BoxConstraints constraints) {
    final bounded = BoxConstraints.tightFor(
      width: _width,
      height: _height,
    ).enforce(constraints);
    final natural = _natural;
    if (natural == null || natural.isEmpty) return bounded.smallest;
    return bounded.constrainSizeAndAttemptToPreserveAspectRatio(natural);
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _sizeFor(BoxConstraints.tightForFinite(height: height)).width;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _sizeFor(BoxConstraints.tightForFinite(height: height)).width;

  @override
  double computeMinIntrinsicHeight(double width) =>
      _sizeFor(BoxConstraints.tightForFinite(width: width)).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _sizeFor(BoxConstraints.tightForFinite(width: width)).height;

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => _sizeFor(constraints);

  @override
  void performLayout() {
    size = _sizeFor(constraints);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final picture = _image;
    final natural = _natural;
    if (picture == null || natural == null || size.isEmpty) return;
    if (natural.isEmpty) return;
    final fitted = applyBoxFit(_fit, natural, size);
    final drawn = fitted.destination;
    if (drawn.isEmpty) return;
    final resolved = _alignment.resolve(_textDirection);
    final box = offset & size;
    final target = resolved.inscribe(drawn, box);
    final flipped = _matchTextDirection && _textDirection == TextDirection.rtl;
    final canvas = context.canvas;
    final clipped =
        target.left < box.left ||
        target.top < box.top ||
        target.right > box.right ||
        target.bottom > box.bottom;
    canvas.save();
    if (clipped) canvas.clipRect(box);
    // A blur is worked out again each time vectors are rasterized; a
    // bitmap keeps it.
    final fromBitmap = _rasterize || picture.blurs;
    if (fromBitmap && _drawRaster(canvas, picture, target, flipped)) {
      canvas.restore();
      return;
    }
    if (_effectiveFilter case final filter?) {
      canvas.saveLayer(target, ui.Paint()..colorFilter = filter);
    }
    canvas.translate(target.left, target.top);
    if (flipped) {
      canvas
        ..translate(target.width, 0)
        ..scale(-1, 1);
    }
    final vectors = _cache.pictureOf(picture, target.width, target.height);
    canvas.drawPicture(vectors);
    if (_effectiveFilter != null) canvas.restore();
    canvas.restore();
    final worthKeeping =
        picture.blurs || vectors.approximateBytesUsed >= _detailedBytes;
    if (fromBitmap && worthKeeping) _prepareLarge();
  }

  /// The size of a recorded picture from which drawing its vectors every
  /// frame costs well more than a bitmap: icons record in about 500 bytes,
  /// emoji in 1,000, flags with coats of arms in 30,000 to 100,000.
  static const int _detailedBytes = 16 * 1024;

  /// The device pixels the picture last covered when no bitmap was kept
  /// for it and one may be made, or null.
  (int, int)? _largeSize;
  var _watchingSize = false;

  /// When the frame that set [_largeSize] began.
  var _largeSince = Duration.zero;

  /// Has a bitmap of the picture made once the size it is drawn at has held
  /// for a frame.
  void _prepareLarge() {
    if (_largeSize == null || _watchingSize) return;
    _watchingSize = true;
    final scheduler = SchedulerBinding.instance;
    void watch() {
      final size = _largeSize;
      scheduler
        ..addPostFrameCallback((_) {
          final gone = !attached || size == null || _image == null;
          if (gone) {
            _watchingSize = false;
            return;
          }
          if (_largeSize != size) {
            watch();
            return;
          }
          _watchingSize = false;
          if (_image case final current?) {
            _rasterCache.prepare(
              current,
              size.$1,
              size.$2,
              _settled,
              drawnAt: _largeSince,
            );
          }
        })
        ..scheduleFrame();
    }

    scheduler.addPostFrameCallback((_) => watch());
  }

  /// The bitmap drawn last was replaced by one rasterized ahead of time.
  void _settled() {
    if (attached) markNeedsPaint();
  }

  /// Draws [picture] into [target] as a cached bitmap on whole device
  /// pixels; false when it is to be drawn as vectors.
  bool _drawRaster(
    Canvas canvas,
    SvgImage picture,
    Rect target,
    bool flipped,
  ) {
    _largeSize = null;
    final m = canvas.getTransform();
    final upright = m[1] == 0 && m[4] == 0 && m[0] > 0 && m[5] > 0;
    if (!upright) return false;
    final scaleX = m[0] * _devicePixelRatio;
    final scaleY = m[5] * _devicePixelRatio;
    final pixelWidth = (target.width * scaleX).round();
    final pixelHeight = (target.height * scaleY).round();
    final raster =
        _rasterCache.rasterOf(picture, pixelWidth, pixelHeight) ??
        _rasterCache.keptOf(picture, pixelWidth, pixelHeight);
    if (raster == null) {
      if (_rasterCache.canPrepare(pixelWidth, pixelHeight)) {
        _largeSize = (pixelWidth, pixelHeight);
        _largeSince = SchedulerBinding.instance.currentSystemFrameTimeStamp;
      }
      return false;
    }
    _rasterCache.onSettled(picture, pixelWidth, pixelHeight, _settled);
    // Whole device pixels, relative to the layer, as glyphs are placed.
    final deviceLeft = ((m[12] + target.left * m[0]) * _devicePixelRatio)
        .roundToDouble();
    final deviceTop = ((m[13] + target.top * m[5]) * _devicePixelRatio)
        .roundToDouble();
    final dest = Rect.fromLTWH(
      (deviceLeft / _devicePixelRatio - m[12]) / m[0],
      (deviceTop / _devicePixelRatio - m[13]) / m[5],
      pixelWidth / scaleX,
      pixelHeight / scaleY,
    );
    // One bitmap pixel to a device pixel: sampled without filtering, the
    // bitmap lands on whole pixels wherever the layer is, as Flutter's own
    // raster cache and a glyph do. Filtered, a layer placed between pixels
    // blurred its edges and blended every pixel twice over; drawn with
    // antialiasing, its edges were still cut across pixels.
    final paint = Paint()
      ..filterQuality = FilterQuality.none
      ..isAntiAlias = false;
    if (_effectiveFilter case final filter?) paint.colorFilter = filter;
    if (flipped) {
      canvas
        ..translate(dest.left * 2 + dest.width, 0)
        ..scale(-1, 1);
    }
    canvas.drawImageRect(
      raster,
      Rect.fromLTWH(0, 0, pixelWidth.toDouble(), pixelHeight.toDouble()),
      dest,
      paint,
    );
    return true;
  }
}
