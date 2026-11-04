import 'dart:ui' as ui;

import 'package:fluffy_svg/src/document/document.dart';
import 'package:fluffy_svg/src/widgets/svg_picture_cache.dart';
import 'package:flutter/rendering.dart';

/// Lays out and paints a parsed SVG as `RenderImage` lays out a bitmap: a
/// given width and height, else the picture's natural size within the
/// constraints, its aspect ratio kept; the picture fitted into the box by
/// [fit] and [alignment], tinted by [colorFilter].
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
  }) : _image = image,
       _width = width,
       _height = height,
       _fit = fit,
       _alignment = alignment,
       _textDirection = textDirection,
       _colorFilter = colorFilter,
       _matchTextDirection = matchTextDirection,
       _cache = cache ?? SvgPictureCache.shared;

  SvgImage? _image;
  SvgImage? get image => _image;
  set image(SvgImage? value) {
    if (identical(value, _image)) return;
    final resized =
        value?.width != _image?.width || value?.height != _image?.height;
    _image = value;
    if (resized) {
      markNeedsLayout();
      return;
    }
    markNeedsPaint();
  }

  double? _width;
  double? get width => _width;
  set width(double? value) {
    if (value == _width) return;
    _width = value;
    markNeedsLayout();
  }

  double? _height;
  double? get height => _height;
  set height(double? value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  BoxFit _fit;
  BoxFit get fit => _fit;
  set fit(BoxFit value) {
    if (value == _fit) return;
    _fit = value;
    markNeedsPaint();
  }

  AlignmentGeometry _alignment;
  AlignmentGeometry get alignment => _alignment;
  set alignment(AlignmentGeometry value) {
    if (value == _alignment) return;
    _alignment = value;
    markNeedsPaint();
  }

  TextDirection? _textDirection;
  TextDirection? get textDirection => _textDirection;
  set textDirection(TextDirection? value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsPaint();
  }

  ColorFilter? _colorFilter;
  ColorFilter? get colorFilter => _colorFilter;
  set colorFilter(ColorFilter? value) {
    if (value == _colorFilter) return;
    _colorFilter = value;
    markNeedsPaint();
  }

  bool _matchTextDirection;
  bool get matchTextDirection => _matchTextDirection;
  set matchTextDirection(bool value) {
    if (value == _matchTextDirection) return;
    _matchTextDirection = value;
    markNeedsPaint();
  }

  SvgPictureCache _cache;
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
    if (_colorFilter case final filter?) {
      canvas.saveLayer(target, ui.Paint()..colorFilter = filter);
    }
    canvas.translate(target.left, target.top);
    if (flipped) {
      canvas
        ..translate(target.width, 0)
        ..scale(-1, 1);
    }
    canvas.drawPicture(
      _cache.pictureOf(picture, target.width, target.height),
    );
    if (_colorFilter != null) canvas.restore();
    canvas.restore();
  }
}
