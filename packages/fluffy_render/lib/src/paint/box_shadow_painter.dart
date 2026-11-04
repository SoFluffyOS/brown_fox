import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

/// The root font size and viewport that relative shadow lengths resolve
/// against.
typedef ShadowUnits = ({
  double rootFontSize,
  double viewportWidth,
  double viewportHeight,
});

/// One `box-shadow` entry, its lengths still in their units and its color
/// `null` for `currentcolor`.
final class _Shadow {
  const _Shadow({
    required this.dx,
    required this.dy,
    required this.blur,
    required this.spread,
    required this.color,
    required this.inset,
  });

  final CssValue dx;
  final CssValue dy;
  final CssValue blur;
  final CssValue spread;
  final int? color;
  final bool inset;
}

/// Draws `box-shadow` as Chrome does: a shadow is its box grown by the
/// spread, moved by the offset and blurred with a standard deviation of
/// half the blur radius; an outer one never shows inside the border box,
/// an inset one only inside the padding box. The first shadow is on top.
final class BoxShadowPainter {
  BoxShadowPainter(this.atoms, this.units);

  final AtomTable atoms;

  /// The sizes relative lengths resolve against, read when painting.
  final ShadowUnits Function() units;

  final Map<int, List<_Shadow>> _cache = {};
  final ui.Paint _paint = ui.Paint();

  /// Whether [style] has a shadow that draws.
  bool hasShadow(ComputedStyle style) {
    final atom = style.rawAtom(Prop.boxShadow);
    if (atom < 0) return false;
    return _shadowsOf(atom).isNotEmpty;
  }

  /// Outer shadows of [style] around [box], its border box. [clip], when
  /// given, cuts them to a rectangle, as a fragment of a sliced inline box
  /// shows only its part of the shadow of the whole box.
  void paintOuter(
    ui.Canvas canvas,
    ComputedStyle style,
    ui.RRect box, {
    ui.Rect? clip,
  }) {
    final atom = style.rawAtom(Prop.boxShadow);
    if (atom < 0) return;
    final shadows = _shadowsOf(atom);
    for (var index = shadows.length - 1; index >= 0; index--) {
      final shadow = shadows[index];
      if (shadow.inset) continue;
      final color = shadow.color ?? style.color;
      if (color >> 24 == 0) continue;
      final dx = _px(shadow.dx, style);
      final dy = _px(shadow.dy, style);
      final blur = math.max(0.0, _px(shadow.blur, style));
      final shape = _spread(box, _px(shadow.spread, style)).shift(
        ui.Offset(dx, dy),
      );
      if (shape.outerRect.isEmpty) continue;
      final outside = ui.Path()
        ..fillType = ui.PathFillType.evenOdd
        ..addRect(
          shape.outerRect
              .inflate(blur * 2 + 2)
              .expandToInclude(box.outerRect.inflate(2)),
        )
        ..addRRect(box);
      canvas.save();
      if (clip != null) canvas.clipRect(clip);
      canvas.clipPath(outside);
      _paint
        ..color = ui.Color(color)
        ..maskFilter = _blur(blur);
      canvas.drawRRect(shape, _paint);
      _paint.maskFilter = null;
      canvas.restore();
    }
  }

  /// Inset shadows of [style] inside [padding], its padding box.
  void paintInset(
    ui.Canvas canvas,
    ComputedStyle style,
    ui.RRect padding, {
    ui.Rect? clip,
  }) {
    final atom = style.rawAtom(Prop.boxShadow);
    if (atom < 0) return;
    final shadows = _shadowsOf(atom);
    for (var index = shadows.length - 1; index >= 0; index--) {
      final shadow = shadows[index];
      if (!shadow.inset) continue;
      final color = shadow.color ?? style.color;
      if (color >> 24 == 0) continue;
      final dx = _px(shadow.dx, style);
      final dy = _px(shadow.dy, style);
      final blur = math.max(0.0, _px(shadow.blur, style));
      final hole = _spread(padding, -_px(shadow.spread, style)).shift(
        ui.Offset(dx, dy),
      );
      final outer = padding.outerRect.inflate(
        blur * 2 + dx.abs() + dy.abs() + 40,
      );
      final frame = ui.Path()
        ..fillType = ui.PathFillType.evenOdd
        ..addRect(outer);
      if (!hole.outerRect.isEmpty) frame.addRRect(hole);
      canvas.save();
      if (clip != null) canvas.clipRect(clip);
      canvas.clipRRect(padding);
      _paint
        ..color = ui.Color(color)
        ..maskFilter = _blur(blur);
      canvas.drawPath(frame, _paint);
      _paint.maskFilter = null;
      canvas.restore();
    }
  }

  /// Chrome blurs a shadow with a standard deviation of half its radius.
  static ui.MaskFilter? _blur(double radius) => switch (radius > 0) {
    true => ui.MaskFilter.blur(ui.BlurStyle.normal, radius / 2),
    false => null,
  };

  double _px(CssValue value, ComputedStyle style) {
    if (!value.isRelative) return value.px;
    final sizes = units();
    return value.resolvePx(
      fontSize: style.fontSize,
      rootFontSize: sizes.rootFontSize,
      viewportWidth: sizes.viewportWidth,
      viewportHeight: sizes.viewportHeight,
    );
  }

  /// [box] grown by [amount], or shrunk when it is negative. Growing keeps
  /// square corners square and, as CSS asks for a spread, rounds a corner
  /// whose radius is under the spread by less than the spread:
  /// `r + s * (1 + (r / s - 1)^3)`. Shrinking takes the amount off each
  /// radius.
  static ui.RRect _spread(ui.RRect box, double amount) {
    if (amount == 0) return box;
    final rect = box.outerRect.inflate(amount);
    if (rect.width <= 0 || rect.height <= 0) {
      return ui.RRect.fromRectAndRadius(
        ui.Rect.fromCenter(center: rect.center, width: 0, height: 0),
        ui.Radius.zero,
      );
    }
    double radius(double value) {
      if (amount < 0) return math.max(0, value + amount);
      if (value >= amount) return value + amount;
      final ratio = value / amount - 1;
      return value + amount * (1 + ratio * ratio * ratio);
    }

    ui.Radius corner(double x, double y) => switch (x <= 0 || y <= 0) {
      true => ui.Radius.zero,
      false => ui.Radius.elliptical(radius(x), radius(y)),
    };

    return ui.RRect.fromRectAndCorners(
      rect,
      topLeft: corner(box.tlRadiusX, box.tlRadiusY),
      topRight: corner(box.trRadiusX, box.trRadiusY),
      bottomRight: corner(box.brRadiusX, box.brRadiusY),
      bottomLeft: corner(box.blRadiusX, box.blRadiusY),
    );
  }

  List<_Shadow> _shadowsOf(int atom) {
    final cached = _cache[atom];
    if (cached != null) return cached;
    final text = atoms.resolve(atom).trim();
    final result = <_Shadow>[];
    if (text.toLowerCase() != 'none') {
      for (final part in _commas(text)) {
        if (_parse(part) case final shadow?) result.add(shadow);
      }
    }
    return _cache[atom] = result;
  }

  static _Shadow? _parse(String part) {
    var inset = false;
    final lengths = <CssValue>[];
    int? color;
    for (final word in ValueParser.tokens(part)) {
      final lower = word.trim().toLowerCase();
      if (lower == 'inset') {
        inset = true;
        continue;
      }
      if (ValueParser.length(lower) case final value?) {
        lengths.add(value);
        continue;
      }
      if (lower == 'currentcolor') continue;
      if (CssColor.parse(lower) case final parsed?) color = parsed;
    }
    if (lengths.length < 2 || lengths.length > 4) return null;
    const zero = CssValue.px(0);
    return _Shadow(
      dx: lengths[0],
      dy: lengths[1],
      blur: switch (lengths.length > 2) {
        true => lengths[2],
        false => zero,
      },
      spread: switch (lengths.length > 3) {
        true => lengths[3],
        false => zero,
      },
      color: color,
      inset: inset,
    );
  }

  static List<String> _commas(String text) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    for (var index = 0; index < text.length; index++) {
      switch (text[index]) {
        case '(':
          depth++;
        case ')':
          depth--;
        case ',' when depth == 0:
          parts.add(text.substring(start, index).trim());
          start = index + 1;
      }
    }
    parts.add(text.substring(start).trim());
    return parts;
  }
}
