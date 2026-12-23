import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_svg/src/geometry/geometry.dart';

final RegExp _at = RegExp(r'\bat\b');

final RegExp _round = RegExp(r'\bround\b');

/// The boxes a CSS basic shape given as an SVG element's `clip-path` is laid
/// out in, in its user space.
typedef SvgShapeBoxes = ({ui.Rect fill, ui.Rect stroke, ui.Rect view});

/// The path of the CSS basic shape [value] (`circle()`, `ellipse()`,
/// `inset()` or `polygon()`, with a reference box or not) for an SVG
/// element whose [boxes] it is laid out in, as Chrome clips by it: the
/// element's own boxes stand for the CSS boxes it has none of, so
/// `border-box`, the default, is its `fill-box`. [length] reads a length
/// against a basis for percentages. `null` when [value] is no basic shape.
ui.Path? svgBasicShape(
  String value,
  SvgShapeBoxes boxes,
  double Function(String raw, double basis) length,
) {
  final match = _shape.firstMatch(value.trim());
  if (match == null) return null;
  final before = (match.group(1) ?? '').trim();
  final name = match.group(2) ?? '';
  final arguments = (match.group(3) ?? '').trim();
  final after = (match.group(4) ?? '').trim();
  if (before.isNotEmpty && after.isNotEmpty) return null;
  final named = switch (before.isEmpty) {
    true => after,
    false => before,
  };
  final box = switch (named) {
    'stroke-box' => boxes.stroke,
    'view-box' => boxes.view,
    '' ||
    'fill-box' ||
    'border-box' ||
    'padding-box' ||
    'content-box' ||
    'margin-box' => boxes.fill,
    _ => null,
  };
  if (box == null) return null;
  return switch (name) {
    'circle' || 'ellipse' => _ellipse(name == 'circle', arguments, box, length),
    'inset' => _inset(arguments, box, length),
    'polygon' => _polygon(arguments, box, length),
    _ => null,
  };
}

final RegExp _shape = RegExp(
  r'^([a-z-]*)\s*(circle|ellipse|inset|polygon)\(([^)]*)\)\s*([a-z-]*)$',
);

ui.Path? _ellipse(
  bool circle,
  String arguments,
  ui.Rect box,
  double Function(String raw, double basis) length,
) {
  final parts = arguments.split(_at);
  if (parts.length > 2) return null;
  final radii = parts.first.trim().split(svgSpaces)
    ..removeWhere((word) => word.isEmpty);
  final (cx, cy) = switch (parts.length) {
    2 => _position(parts[1].trim(), box, length),
    _ => (box.center.dx, box.center.dy),
  };
  final left = (cx - box.left).abs();
  final right = (box.right - cx).abs();
  final top = (cy - box.top).abs();
  final bottom = (box.bottom - cy).abs();
  double radius(String word, double near, double far, double basis) =>
      switch (word) {
        'closest-side' => near,
        'farthest-side' => far,
        _ => length(word, basis),
      };
  if (circle) {
    if (radii.length > 1) return null;
    final word = switch (radii.isEmpty) {
      true => 'closest-side',
      false => radii.first,
    };
    final diagonal =
        math.sqrt(box.width * box.width + box.height * box.height) / math.sqrt2;
    final r = radius(
      word,
      [left, right, top, bottom].reduce(math.min),
      [left, right, top, bottom].reduce(math.max),
      diagonal,
    );
    return ui.Path()
      ..addOval(ui.Rect.fromCircle(center: ui.Offset(cx, cy), radius: r));
  }
  if (radii.length == 1 || radii.length > 2) return null;
  final (wordX, wordY) = switch (radii.length) {
    2 => (radii[0], radii[1]),
    _ => ('closest-side', 'closest-side'),
  };
  final rx = radius(
    wordX,
    math.min(left, right),
    math.max(left, right),
    box.width,
  );
  final ry = radius(
    wordY,
    math.min(top, bottom),
    math.max(top, bottom),
    box.height,
  );
  return ui.Path()..addOval(
    ui.Rect.fromCenter(
      center: ui.Offset(cx, cy),
      width: rx * 2,
      height: ry * 2,
    ),
  );
}

/// A `<position>` of one or two words in [box].
(double, double) _position(
  String text,
  ui.Rect box,
  double Function(String raw, double basis) length,
) {
  final words = text.split(svgSpaces)..removeWhere((word) => word.isEmpty);
  var horizontal = 'center';
  var vertical = 'center';
  if (words.length == 1) {
    final word = words.first;
    if (word == 'top' || word == 'bottom') {
      vertical = word;
    } else {
      horizontal = word;
    }
  } else if (words.length >= 2) {
    final swapped = words[0] == 'top' || words[0] == 'bottom';
    horizontal = switch (swapped) {
      true => words[1],
      false => words[0],
    };
    vertical = switch (swapped) {
      true => words[0],
      false => words[1],
    };
  }
  double along(String word, double start, double size) => switch (word) {
    'left' || 'top' => start,
    'center' => start + size / 2,
    'right' || 'bottom' => start + size,
    _ => start + length(word, size),
  };
  return (
    along(horizontal, box.left, box.width),
    along(vertical, box.top, box.height),
  );
}

ui.Path? _inset(
  String arguments,
  ui.Rect box,
  double Function(String raw, double basis) length,
) {
  final words =
      arguments
          .split(_round)
          .first
          .trim()
          .split(
            svgSpaces,
          )
        ..removeWhere((word) => word.isEmpty);
  if (words.isEmpty || words.length > 4) return null;
  String at(int index) => switch (words.length) {
    1 => words[0],
    2 => words[index % 2],
    3 =>
      words[switch (index) {
        3 => 1,
        _ => index,
      }],
    _ => words[index],
  };
  final top = length(at(0), box.height);
  final right = length(at(1), box.width);
  final bottom = length(at(2), box.height);
  final left = length(at(3), box.width);
  final inner = ui.Rect.fromLTRB(
    box.left + left,
    box.top + top,
    box.right - right,
    box.bottom - bottom,
  );
  if (inner.width <= 0 || inner.height <= 0) return ui.Path();
  return ui.Path()..addRect(inner);
}

ui.Path? _polygon(
  String arguments,
  ui.Rect box,
  double Function(String raw, double basis) length,
) {
  var points = arguments.split(',').map((part) => part.trim()).toList();
  var rule = ui.PathFillType.nonZero;
  if (points.isNotEmpty &&
      (points.first == 'evenodd' || points.first == 'nonzero')) {
    if (points.first == 'evenodd') rule = ui.PathFillType.evenOdd;
    points = points.sublist(1);
  }
  final path = ui.Path()..fillType = rule;
  for (var index = 0; index < points.length; index++) {
    final pair = points[index].split(svgSpaces);
    if (pair.length != 2) return null;
    final x = box.left + length(pair[0], box.width);
    final y = box.top + length(pair[1], box.height);
    switch (index == 0) {
      case true:
        path.moveTo(x, y);
      case false:
        path.lineTo(x, y);
    }
  }
  return path..close();
}
