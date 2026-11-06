import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';

/// The font sizes a length in a clip shape resolves `em` and `rem` with.
typedef ClipFonts = ({double fontSize, double rootFontSize});

/// A shape `clip-path` or `clip` cuts a box to, parsed once per distinct
/// value and placed on a box's border box when painted.
sealed class ClipShape {
  const ClipShape();

  /// The `clip-path` [text]: `inset()`, `circle()`, `ellipse()` or
  /// `polygon()`; `null` for `none` and for what is not drawn here, such as a
  /// `url()` reference.
  static ClipShape? parsePath(String text) {
    final value = text.trim().toLowerCase();
    final open = value.indexOf('(');
    if (open <= 0 || !value.endsWith(')')) return null;
    final name = value.substring(0, open).trim();
    final body = value.substring(open + 1, value.length - 1).trim();
    return switch (name) {
      'inset' => _InsetShape.parse(body),
      'circle' => _EllipseShape.parse(body, circle: true),
      'ellipse' => _EllipseShape.parse(body, circle: false),
      'polygon' => _PolygonShape.parse(body),
      _ => null,
    };
  }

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
