import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/geometry/geometry.dart';

/// What gradients need from the renderer drawing them.
abstract interface class SvgGradientHost {
  DocumentArena get arena;

  /// The computed style of [node].
  ComputedStyle styleOf(int node);

  /// [raw], a length, in user units against [basis] for percentages.
  double parseLength(String raw, double basis);

  double get viewportWidth;
  double get viewportHeight;
}

/// SVG `<linearGradient>` and `<radialGradient>` paint as Chrome draws it:
/// stops and attributes taken from the gradients `href` names when missing,
/// in `gradientUnits`, turned by `gradientTransform`, spread by
/// `spreadMethod`.
final class SvgGradients {
  SvgGradients(this.host);

  final SvgGradientHost host;

  DocumentArena get _arena => host.arena;
  late final AtomTable _atoms = _arena.atoms;
  late final int _x1 = _atoms.intern('x1');
  late final int _y1 = _atoms.intern('y1');
  late final int _x2 = _atoms.intern('x2');
  late final int _y2 = _atoms.intern('y2');
  late final int _cx = _atoms.intern('cx');
  late final int _cy = _atoms.intern('cy');
  late final int _r = _atoms.intern('r');
  late final int _fx = _atoms.intern('fx');
  late final int _fy = _atoms.intern('fy');
  late final int _href = _atoms.intern('href');
  late final int _xlinkHref = _atoms.intern('xlink:href');
  late final int _offset = _atoms.intern('offset');
  late final int _units = _atoms.intern('gradientunits');
  late final int _gradientTransform = _atoms.intern('gradienttransform');
  late final int _spread = _atoms.intern('spreadmethod');

  /// Whether [node] is a gradient element.
  bool isGradient(int node) {
    final name = _atoms.resolve(_arena.tagAtom[node]);
    return name == 'lineargradient' || name == 'radialgradient';
  }

  int _referenced(int node) {
    final href =
        _arena.attribute(node, _href) ?? _arena.attribute(node, _xlinkHref);
    if (href == null || !href.startsWith('#')) return DocumentArena.noNode;
    return _arena.elementById(_atoms.intern(href.substring(1)));
  }

  /// A gradient attribute, following `href` chains to inherit it.
  String? _attribute(int node, int attribute) {
    var current = node;
    for (var hop = 0; hop < 8 && current != DocumentArena.noNode; hop++) {
      final value = _arena.attribute(current, attribute);
      if (value != null) return value;
      current = _referenced(current);
    }
    return null;
  }

  List<(double, int)>? _stopsOf(int node) {
    var current = node;
    for (var hop = 0; hop < 8 && current != DocumentArena.noNode; hop++) {
      final stops = <(double, int)>[];
      var child = _arena.firstChildIdx[current];
      var last = 0.0;
      while (child != DocumentArena.noNode) {
        if (_arena.isElement(child) &&
            _atoms.resolve(_arena.tagAtom[child]) == 'stop') {
          final style = host.styleOf(child);
          final raw = _arena.attribute(child, _offset) ?? '0';
          var offset = host.parseLength(raw, 1);
          if (raw.trim().endsWith('%')) offset = host.parseLength(raw, 1);
          offset = offset.clamp(0.0, 1.0);
          if (offset < last) offset = last;
          last = offset;
          var color = style.numberOf(Prop.stopColor).toInt();
          if (style.kindOf(Prop.stopColor) == ValueKind.currentColor) {
            color = style.color;
          }
          stops.add((
            offset,
            withOpacity(color, style.numberOf(Prop.stopOpacity)).toARGB32(),
          ));
        }
        child = _arena.nextSiblingIdx[child];
      }
      if (stops.isNotEmpty) return stops;
      current = _referenced(current);
    }
    return null;
  }

  /// The shader that paints the gradient [element] over a shape whose box is
  /// [bounds], or `null` when it paints nothing.
  ui.Shader? shaderFor(int element, ui.Rect bounds, double opacity) {
    final name = _atoms.resolve(_arena.tagAtom[element]);
    if (name != 'lineargradient' && name != 'radialgradient') return null;
    final stops = _stopsOf(element);
    if (stops == null) return null;
    if (stops.length == 1) {
      return ui.Gradient.linear(
        ui.Offset.zero,
        const ui.Offset(1, 0),
        [ui.Color(stops.first.$2), ui.Color(stops.first.$2)],
        [0, 1],
      );
    }
    final boxUnits =
        (_attribute(element, _units) ?? 'objectBoundingBox').toLowerCase() !=
        'userspaceonuse';
    if (boxUnits && (bounds.width <= 0 || bounds.height <= 0)) return null;
    double coordinate(int attribute, double fallbackFraction, double basis) {
      final raw = _attribute(element, attribute);
      if (raw == null) return fallbackFraction * basis;
      final percent = raw.trim().endsWith('%');
      final value = host.parseLength(raw, 1);
      return switch ((boxUnits, percent)) {
        (true, true) => value,
        (true, false) => value,
        (false, true) => value * basis,
        (false, false) => host.parseLength(raw, basis),
      };
    }

    final unitX = switch (boxUnits) {
      true => 1.0,
      false => host.viewportWidth,
    };
    final unitY = switch (boxUnits) {
      true => 1.0,
      false => host.viewportHeight,
    };
    var matrix = switch (boxUnits) {
      true => Affine.translate(
        bounds.left,
        bounds.top,
      ).multiply(Affine.scale(bounds.width, bounds.height)),
      false => Affine.identity,
    };
    final extra = _attribute(element, _gradientTransform);
    if (extra != null) matrix = matrix.multiply(Affine.parse(extra));
    final tile = switch ((_attribute(element, _spread) ?? 'pad')
        .toLowerCase()) {
      'reflect' => ui.TileMode.mirror,
      'repeat' => ui.TileMode.repeated,
      _ => ui.TileMode.clamp,
    };
    final colors = [for (final stop in stops) ui.Color(stop.$2)];
    final positions = [for (final stop in stops) stop.$1];
    if (name == 'lineargradient') {
      return ui.Gradient.linear(
        ui.Offset(coordinate(_x1, 0, unitX), coordinate(_y1, 0, unitY)),
        ui.Offset(coordinate(_x2, 1, unitX), coordinate(_y2, 0, unitY)),
        colors,
        positions,
        tile,
        matrix.toMatrix4(),
      );
    }
    final cx = coordinate(_cx, 0.5, unitX);
    final cy = coordinate(_cy, 0.5, unitY);
    final radius = coordinate(
      _r,
      0.5,
      math.sqrt((unitX * unitX + unitY * unitY) / 2),
    );
    final focalX = coordinate(_fx, 0, unitX);
    final focalY = coordinate(_fy, 0, unitY);
    final hasFocal =
        _attribute(element, _fx) != null || _attribute(element, _fy) != null;
    return ui.Gradient.radial(
      ui.Offset(cx, cy),
      radius,
      colors,
      positions,
      tile,
      matrix.toMatrix4(),
      switch (hasFocal) {
        true => ui.Offset(
          switch (_attribute(element, _fx)) {
            null => cx,
            _ => focalX,
          },
          switch (_attribute(element, _fy)) {
            null => cy,
            _ => focalY,
          },
        ),
        false => null,
      },
    );
  }

  /// [argb] with its alpha scaled by [opacity].
  static ui.Color withOpacity(int argb, double opacity) {
    final alpha = (((argb >> 24) & 0xFF) * opacity.clamp(0.0, 1.0)).round();
    return ui.Color((alpha << 24) | (argb & 0x00FFFFFF));
  }
}
