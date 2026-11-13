import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/paint/box_decoration.dart';
import 'package:fluffy_render/src/text/device_units.dart';

/// The font sizes a length in a clip shape resolves `em` and `rem` with.
typedef ClipFonts = ({double fontSize, double rootFontSize});

/// The box of an element a `clip-path` is placed on.
enum ClipBox { margin, border, padding, content }

/// A `clip-path`: a [shape] placed on the reference [box], or that box's
/// own rounded outline without a shape.
typedef ClipPathValue = ({ClipShape? shape, ClipBox box});

/// The outlines `clip-path` and `clip` cut boxes to, each distinct value
/// parsed once, for the painter and for hit testing alike.
final class ClipShapes {
  final Map<int, ClipPathValue?> _paths = {};
  final Map<int, ClipShape?> _rects = {};
  final BoxDecorationPainter _corners = BoxDecorationPainter();

  /// The outline `clip-path`, or `clip` on an absolutely positioned box,
  /// cuts the border box [box] of [style] to, or `null` when nothing does.
  ui.Path? pathOf(
    ComputedStyle style,
    AtomTable atoms,
    ui.Rect box,
    DeviceUnits units, {
    required double rootFontSize,
  }) {
    final pathAtom = style.rawAtom(Prop.clipPath);
    final rectAtom = style.rawAtom(Prop.clip);
    if (pathAtom < 0 && rectAtom < 0) return null;
    final value = switch (pathAtom < 0) {
      true => null,
      false => _paths.putIfAbsent(
        pathAtom,
        () => ClipShape.parseClipPath(atoms.resolve(pathAtom)),
      ),
    };
    final positioned =
        style.position == Kw.absolute || style.position == Kw.fixed;
    final rect = switch (rectAtom < 0 || !positioned) {
      true => null,
      false => _rects.putIfAbsent(
        rectAtom,
        () => ClipShape.parseRect(atoms.resolve(rectAtom)),
      ),
    };
    if (value == null && rect == null) return null;
    final fonts = (fontSize: style.fontSize, rootFontSize: rootFontSize);
    final cut = rect?.pathOn(box, fonts);
    final outline = switch (value) {
      final clipPath? => _outline(clipPath, style, box, units, fonts),
      null => null,
    };
    return switch ((cut, outline)) {
      (final first?, final second?) => ui.Path.combine(
        ui.PathOperation.intersect,
        first,
        second,
      ),
      (final first?, null) => first,
      (null, final second?) => second,
      _ => null,
    };
  }

  /// The outline of [value] on the border box [box] of [style]: its shape
  /// on its reference box, or that box with its rounded corners.
  ui.Path _outline(
    ClipPathValue value,
    ComputedStyle style,
    ui.Rect box,
    DeviceUnits units,
    ClipFonts fonts,
  ) {
    final rounded = _corners.roundedBox(
      style,
      box.left,
      box.top,
      box.width,
      box.height,
    );
    final reference = switch (value.box) {
      ClipBox.border => rounded,
      ClipBox.margin => () {
        final metrics = BoxMetrics(style, box.width, units);
        // Inset by the negative margins: out, the corners growing with them.
        return _corners.contentBox(
          rounded,
          -metrics.marginLeft,
          -metrics.marginTop,
          -metrics.marginRight,
          -metrics.marginBottom,
        );
      }(),
      ClipBox.padding => _corners.paddingBox(style, rounded),
      ClipBox.content => () {
        final metrics = BoxMetrics(style, box.width, units);
        return _corners.contentBox(
          _corners.paddingBox(style, rounded),
          metrics.paddingLeft,
          metrics.paddingTop,
          metrics.paddingRight,
          metrics.paddingBottom,
        );
      }(),
    };
    return switch (value.shape) {
      final shape? => shape.pathOn(reference.outerRect, fonts),
      null => ui.Path()..addRRect(reference),
    };
  }
}

/// A shape `clip-path` or `clip` cuts a box to, parsed once per distinct
/// value and placed on a box's border box when painted.
sealed class ClipShape {
  const ClipShape();

  /// The `clip-path` [text]: `inset()`, `xywh()`, `rect()`, `circle()`,
  /// `ellipse()` or `polygon()`; `null` for `none` and for what is not drawn here, such as a
  /// `url()` reference.
  static ClipShape? parsePath(String text) {
    final value = text.trim().toLowerCase();
    final open = value.indexOf('(');
    if (open <= 0 || !value.endsWith(')')) return null;
    final name = value.substring(0, open).trim();
    final body = value.substring(open + 1, value.length - 1).trim();
    return switch (name) {
      'inset' => _InsetShape.parse(body),
      'xywh' => _EdgesShape.parse(body, xywh: true),
      'rect' => _EdgesShape.parse(body, xywh: false),
      'circle' => _EllipseShape.parse(body, circle: true),
      'ellipse' => _EllipseShape.parse(body, circle: false),
      'polygon' => _PolygonShape.parse(body),
      _ => null,
    };
  }

  /// The `clip-path` [text] with its reference box: a box before or after
  /// the shape, or a box alone; `null` for `none` and for what is not drawn
  /// here.
  static ClipPathValue? parseClipPath(String text) {
    final value = text.trim().toLowerCase();
    final open = value.indexOf('(');
    if (open < 0) {
      return switch (_boxOf(value)) {
        final box? => (shape: null, box: box),
        null => null,
      };
    }
    final close = value.lastIndexOf(')');
    if (close < open) return null;
    final head = value.substring(0, open).trim();
    final space = head.lastIndexOf(' ');
    final before = switch (space < 0) {
      true => '',
      false => head.substring(0, space).trim(),
    };
    final after = value.substring(close + 1).trim();
    if (before.isNotEmpty && after.isNotEmpty) return null;
    final word = switch (before.isEmpty) {
      true => after,
      false => before,
    };
    final box = switch (word.isEmpty) {
      true => ClipBox.border,
      false => _boxOf(word),
    };
    if (box == null) return null;
    final shape = parsePath(value.substring(space + 1, close + 1));
    if (shape == null) return null;
    return (shape: shape, box: box);
  }

  /// The reference box [word] names; SVG's boxes are the border box of an
  /// HTML element.
  static ClipBox? _boxOf(String word) => switch (word) {
    'margin-box' => ClipBox.margin,
    'border-box' || 'fill-box' || 'stroke-box' || 'view-box' => ClipBox.border,
    'padding-box' => ClipBox.padding,
    'content-box' => ClipBox.content,
    _ => null,
  };

  /// The `clip` [text] of an absolutely positioned box: `rect()` with four
  /// lengths or `auto`, by commas or spaces; `null` for `auto`.
  static ClipShape? parseRect(String text) {
    final value = text.trim().toLowerCase();
    if (!value.startsWith('rect(') || !value.endsWith(')')) return null;
    final words = _words(value.substring(5, value.length - 1));
    if (words.length != 4) return null;
    final edges = <CssValue?>[];
    for (final word in words) {
      if (word == 'auto') {
        edges.add(null);
        continue;
      }
      final length = ValueParser.length(word);
      if (length == null) return null;
      edges.add(length);
    }
    return _RectShape(edges[0], edges[1], edges[2], edges[3]);
  }

  /// The outline of the shape on the border box [box].
  ui.Path pathOn(ui.Rect box, ClipFonts fonts);
}

List<String> _words(String text) =>
    text.split(RegExp(r'[\s,]+')).where((word) => word.isNotEmpty).toList();

double _resolve(CssValue value, double basis, ClipFonts fonts) =>
    value.px +
    value.percent * basis / 100 +
    (value.em + value.ch * defaultChEms) * fonts.fontSize +
    value.rem * fonts.rootFontSize;

final class _RectShape extends ClipShape {
  const _RectShape(this.top, this.right, this.bottom, this.left);

  final CssValue? top;
  final CssValue? right;
  final CssValue? bottom;
  final CssValue? left;

  @override
  ui.Path pathOn(ui.Rect box, ClipFonts fonts) {
    double edge(CssValue? value, double fallback) => switch (value) {
      final length? => _resolve(length, 0, fonts),
      null => fallback,
    };
    final rect = ui.Rect.fromLTRB(
      box.left + edge(left, 0),
      box.top + edge(top, 0),
      box.left + edge(right, box.width),
      box.top + edge(bottom, box.height),
    );
    final empty = rect.width <= 0 || rect.height <= 0;
    return ui.Path()..addRect(switch (empty) {
      true => ui.Rect.fromLTWH(box.left, box.top, 0, 0),
      false => rect,
    });
  }
}

final class _InsetShape extends ClipShape {
  const _InsetShape(this.sides, this.radius);

  /// Top, right, bottom and left.
  final List<CssValue> sides;
  final CssValue? radius;

  static ClipShape? parse(String body) {
    final parts = body.split(' round ');
    final words = _words(parts.first);
    if (words.isEmpty || words.length > 4) return null;
    final lengths = <CssValue>[];
    for (final word in words) {
      final length = ValueParser.length(word);
      if (length == null) return null;
      lengths.add(length);
    }
    final sides = switch (lengths.length) {
      1 => [lengths[0], lengths[0], lengths[0], lengths[0]],
      2 => [lengths[0], lengths[1], lengths[0], lengths[1]],
      3 => [lengths[0], lengths[1], lengths[2], lengths[1]],
      _ => lengths,
    };
    final radius = switch (parts.length > 1) {
      true => switch (_words(parts[1])) {
        [final first, ...] => ValueParser.length(first),
        _ => null,
      },
      false => null,
    };
    return _InsetShape(sides, radius);
  }

  @override
  ui.Path pathOn(ui.Rect box, ClipFonts fonts) {
    final top = _resolve(sides[0], box.height, fonts);
    final right = _resolve(sides[1], box.width, fonts);
    final bottom = _resolve(sides[2], box.height, fonts);
    final left = _resolve(sides[3], box.width, fonts);
    final rect = ui.Rect.fromLTRB(
      box.left + left,
      box.top + top,
      box.right - right,
      box.bottom - bottom,
    );
    return _roundedRect(rect, box, radius, fonts);
  }
}

/// [rect] cut from [box] with corners of [radius], or nothing at the box's
/// corner when it is empty.
ui.Path _roundedRect(
  ui.Rect rect,
  ui.Rect box,
  CssValue? radius,
  ClipFonts fonts,
) {
  if (rect.width <= 0 || rect.height <= 0) {
    return ui.Path()..addRect(ui.Rect.fromLTWH(box.left, box.top, 0, 0));
  }
  final corner = switch (radius) {
    final value? => _resolve(value, box.width, fonts),
    null => 0.0,
  };
  if (corner <= 0) return ui.Path()..addRect(rect);
  return ui.Path()
    ..addRRect(ui.RRect.fromRectAndRadius(rect, ui.Radius.circular(corner)));
}

/// `xywh()`, a rectangle at x and y of a width and a height, and `rect()`,
/// one by its top, right, bottom and left edges from the box's top left
/// corner, `auto` at the box's own edge; either with rounded corners.
final class _EdgesShape extends ClipShape {
  const _EdgesShape(this.values, this.radius, {required this.xywh});

  /// x, y, width and height, or top, right, bottom and left (`null` for
  /// `auto`).
  final List<CssValue?> values;
  final CssValue? radius;
  final bool xywh;

  static ClipShape? parse(String body, {required bool xywh}) {
    final parts = body.split(' round ');
    final words = _words(parts.first);
    if (words.length != 4) return null;
    final values = <CssValue?>[];
    for (final word in words) {
      if (word == 'auto' && !xywh) {
        values.add(null);
        continue;
      }
      final length = ValueParser.length(word);
      if (length == null) return null;
      values.add(length);
    }
    if (xywh && (_negative(values[2]) || _negative(values[3]))) return null;
    final radius = switch (parts.length > 1) {
      true => switch (_words(parts[1])) {
        [final first, ...] => ValueParser.length(first),
        _ => null,
      },
      false => null,
    };
    return _EdgesShape(values, radius, xywh: xywh);
  }

  static bool _negative(CssValue? value) =>
      value != null && (value.px < 0 || value.percent < 0);

  @override
  ui.Path pathOn(ui.Rect box, ClipFonts fonts) {
    double at(int index, double basis, double fallback) =>
        switch (values[index]) {
          final value? => _resolve(value, basis, fonts),
          null => fallback,
        };
    final rect = switch (xywh) {
      true => ui.Rect.fromLTWH(
        box.left + at(0, box.width, 0),
        box.top + at(1, box.height, 0),
        at(2, box.width, 0),
        at(3, box.height, 0),
      ),
      false => ui.Rect.fromLTRB(
        box.left + at(3, box.width, 0),
        box.top + at(0, box.height, 0),
        box.left + at(1, box.width, box.width),
        box.top + at(2, box.height, box.height),
      ),
    };
    return _roundedRect(rect, box, radius, fonts);
  }
}

final class _EllipseShape extends ClipShape {
  const _EllipseShape(this.radii, this.centre);

  /// One radius for a circle, two for an ellipse; `null` is the default
  /// `closest-side`.
  final List<CssValue?> radii;

  /// The horizontal and vertical position of the centre.
  final (CssValue, CssValue) centre;

  static const CssValue _half = CssValue.percent(50);

  static ClipShape? parse(String body, {required bool circle}) {
    final at = body.split(RegExp(r'\bat\b'));
    final radiusWords = _words(at.first);
    final count = switch (circle) {
      true => 1,
      false => 2,
    };
    final radii = <CssValue?>[];
    for (final word in radiusWords) {
      final value = switch (word) {
        'closest-side' || 'farthest-side' => null,
        _ => ValueParser.length(word),
      };
      final known = value != null || word.endsWith('-side');
      if (!known) return null;
      radii.add(value);
    }
    while (radii.length < count) {
      radii.add(null);
    }
    if (radii.length > count) return null;
    final centre = switch (at.length > 1) {
      true => _position(_words(at[1])),
      false => (_half, _half),
    };
    if (centre == null) return null;
    return _EllipseShape(radii, centre);
  }

  static (CssValue, CssValue)? _position(List<String> words) {
    CssValue? axis(String word) => switch (word) {
      'left' || 'top' => const CssValue.percent(0),
      'right' || 'bottom' => const CssValue.percent(100),
      'center' => _half,
      _ => ValueParser.length(word),
    };
    if (words.isEmpty) return (_half, _half);
    final first = words[0];
    final second = switch (words.length) {
      1 => 'center',
      _ => words[1],
    };
    final swapped = first == 'top' || first == 'bottom';
    final (horizontal, vertical) = switch (swapped) {
      true => (second, first),
      false => (first, second),
    };
    final x = axis(horizontal);
    final y = axis(vertical);
    if (x == null || y == null) return null;
    return (x, y);
  }

  @override
  ui.Path pathOn(ui.Rect box, ClipFonts fonts) {
    final (centreX, centreY) = centre;
    final cx = box.left + _resolve(centreX, box.width, fonts);
    final cy = box.top + _resolve(centreY, box.height, fonts);
    final closestX = math.min(cx - box.left, box.right - cx).abs();
    final closestY = math.min(cy - box.top, box.bottom - cy).abs();
    final reference = math.sqrt(
      (box.width * box.width + box.height * box.height) / 2,
    );
    double radius(CssValue? value, double closest, double basis) =>
        switch (value) {
          final length? => _resolve(length, basis, fonts),
          null => closest,
        };
    final (rx, ry) = switch (radii.length) {
      1 => (
        radius(radii[0], math.min(closestX, closestY), reference),
        radius(radii[0], math.min(closestX, closestY), reference),
      ),
      _ => (
        radius(radii[0], closestX, box.width),
        radius(radii[1], closestY, box.height),
      ),
    };
    return ui.Path()..addOval(
      ui.Rect.fromCenter(
        center: ui.Offset(cx, cy),
        width: rx * 2,
        height: ry * 2,
      ),
    );
  }
}

final class _PolygonShape extends ClipShape {
  const _PolygonShape(this.points, this.evenOdd);

  final List<(CssValue, CssValue)> points;
  final bool evenOdd;

  static ClipShape? parse(String body) {
    final pairs = body.split(',').map((pair) => pair.trim()).toList();
    var evenOdd = false;
    if (pairs.isNotEmpty &&
        (pairs.first == 'evenodd' || pairs.first == 'nonzero')) {
      evenOdd = pairs.first == 'evenodd';
      pairs.removeAt(0);
    }
    final points = <(CssValue, CssValue)>[];
    for (final pair in pairs) {
      final words = _words(pair);
      if (words.length != 2) return null;
      final x = ValueParser.length(words[0]);
      final y = ValueParser.length(words[1]);
      if (x == null || y == null) return null;
      points.add((x, y));
    }
    if (points.length < 3) return null;
    return _PolygonShape(points, evenOdd);
  }

  @override
  ui.Path pathOn(ui.Rect box, ClipFonts fonts) {
    final path = ui.Path()
      ..fillType = switch (evenOdd) {
        true => ui.PathFillType.evenOdd,
        false => ui.PathFillType.nonZero,
      };
    for (var index = 0; index < points.length; index++) {
      final (x, y) = points[index];
      final px = box.left + _resolve(x, box.width, fonts);
      final py = box.top + _resolve(y, box.height, fonts);
      switch (index) {
        case 0:
          path.moveTo(px, py);
        default:
          path.lineTo(px, py);
      }
    }
    return path..close();
  }
}
