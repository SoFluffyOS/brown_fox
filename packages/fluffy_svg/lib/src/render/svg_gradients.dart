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

  /// The point the `transform-origin` of [node] names, in user units.
  (double, double) transformOriginOf(int node);
}

/// SVG `<linearGradient>` and `<radialGradient>` paint as Chrome draws it:
/// stops and attributes taken from the gradients `href` names when missing
/// (the geometry only from gradients of the same kind), in `gradientUnits`,
/// turned by `gradientTransform` about `transform-origin`, spread by
/// `spreadMethod`, a radial one from its focal circle (`fx`, `fy`, `fr`) to
/// its end circle.
final class SvgGradients {
  SvgGradients(this.host);

  final SvgGradientHost host;

  DocumentArena get _arena => host.arena;
  late final AtomTable _atoms = _arena.atoms;
  late final int _linear = _atoms.intern('lineargradient');
  late final int _radial = _atoms.intern('radialgradient');
  late final int _stop = _atoms.intern('stop');
  late final int _x1 = _atoms.intern('x1');
  late final int _y1 = _atoms.intern('y1');
  late final int _x2 = _atoms.intern('x2');
  late final int _y2 = _atoms.intern('y2');
  late final int _cx = _atoms.intern('cx');
  late final int _cy = _atoms.intern('cy');
  late final int _r = _atoms.intern('r');
  late final int _fx = _atoms.intern('fx');
  late final int _fy = _atoms.intern('fy');
  late final int _fr = _atoms.intern('fr');
  late final int _href = _atoms.intern('href');
  late final int _xlinkHref = _atoms.intern('xlink:href');
  late final int _offset = _atoms.intern('offset');
  late final int _units = _atoms.intern('gradientunits');
  late final int _gradientTransform = _atoms.intern('gradienttransform');
  late final int _spread = _atoms.intern('spreadmethod');

  static const int _maxChain = 16;

  /// Whether [node] is a gradient element.
  bool isGradient(int node) {
    final tag = _arena.tagAtom[node];
    return tag == _linear || tag == _radial;
  }

  /// The gradient [node]'s `href` names, or none when it names anything
  /// else: a chain is only followed through gradients.
  int _referenced(int node) {
    final href =
        _arena.attribute(node, _href) ?? _arena.attribute(node, _xlinkHref);
    if (href == null) return DocumentArena.noNode;
    final trimmed = href.trim();
    if (!trimmed.startsWith('#')) return DocumentArena.noNode;
    final target = _arena.elementById(_atoms.intern(trimmed.substring(1)));
    if (target == DocumentArena.noNode || !isGradient(target)) {
      return DocumentArena.noNode;
    }
    return target;
  }

  /// [node] and the gradients its `href` chain names, each once.
  List<int> _chain(int node) {
    final chain = <int>[];
    var current = node;
    while (current != DocumentArena.noNode &&
        chain.length < _maxChain &&
        !chain.contains(current)) {
      chain.add(current);
      current = _referenced(current);
    }
    return chain;
  }

  /// A gradient attribute, inherited along the `href` chain; with
  /// [sameKind], only from gradients of [node]'s own kind, as the geometry
  /// of a linear gradient means nothing to a radial one.
  String? _attribute(List<int> chain, int attribute, {bool sameKind = false}) {
    final kind = _arena.tagAtom[chain.first];
    for (final node in chain) {
      if (sameKind && _arena.tagAtom[node] != kind) continue;
      final value = _arena.attribute(node, attribute);
      if (value != null) return value;
    }
    return null;
  }

  /// The stops of the first gradient in [chain] that has any, offsets
  /// clamped to 0..1 and never decreasing; an offset that is not a number
  /// or a percentage is 0.
  List<(double, int)> _stopsOf(List<int> chain) {
    for (final node in chain) {
      final stops = <(double, int)>[];
      var child = _arena.firstChildIdx[node];
      var last = 0.0;
      while (child != DocumentArena.noNode) {
        if (_arena.isElement(child) && _arena.tagAtom[child] == _stop) {
          final style = host.styleOf(child);
          final offset = math.max(
            last,
            _offsetOf(_arena.attribute(child, _offset)),
          );
          last = offset;
          final color = switch (style.kindOf(Prop.stopColor)) {
            ValueKind.currentColor => style.color,
            _ => style.numberOf(Prop.stopColor).toInt(),
          };
          stops.add((
            offset,
            withOpacity(color, style.numberOf(Prop.stopOpacity)).toARGB32(),
          ));
        }
        child = _arena.nextSiblingIdx[child];
      }
      if (stops.isNotEmpty) return stops;
    }
    return const [];
  }

  static final RegExp _offsetPattern = RegExp(
    r'^\s*([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)\s*(%?)\s*$',
  );

  static double _offsetOf(String? raw) {
    final match = _offsetPattern.firstMatch(raw ?? '');
    if (match == null) return 0;
    final number = double.tryParse(match.group(1) ?? '') ?? 0;
    final fraction = switch (match.group(2)) {
      '%' => number / 100,
      _ => number,
    };
    return fraction.clamp(0.0, 1.0);
  }

  /// Whether the gradient [element] in `objectBoundingBox` units cannot
  /// paint a shape whose box, [bounds], has no width or no height, so the
  /// paint's fallback color is used instead.
  bool needsFallback(int element, ui.Rect bounds) {
    final chain = _chain(element);
    return _boxUnits(chain) && (bounds.width <= 0 || bounds.height <= 0);
  }

  bool _boxUnits(List<int> chain) =>
      (_attribute(chain, _units) ?? '').trim() != 'userSpaceOnUse';

  /// The shader that paints the gradient [element] over a shape whose box is
  /// [bounds], or `null` when it paints nothing: no stops, a box it cannot
  /// map onto, or a `gradientTransform` that cannot be inverted.
  ui.Shader? shaderFor(
    int element,
    ui.Rect bounds, {
    Affine space = Affine.identity,
  }) {
    if (!isGradient(element)) return null;
    final chain = _chain(element);
    final stops = _stopsOf(chain);
    if (stops.isEmpty) return null;
    final boxUnits = _boxUnits(chain);
    if (boxUnits && (bounds.width <= 0 || bounds.height <= 0)) return null;
    var matrix = switch (boxUnits) {
      true => space.multiply(
        Affine.translate(
          bounds.left,
          bounds.top,
        ).multiply(Affine.scale(bounds.width, bounds.height)),
      ),
      false => space,
    };
    if (_attribute(chain, _gradientTransform) case final raw?) {
      final turn = Affine.parseAttribute(raw);
      final determinant = turn.a * turn.d - turn.b * turn.c;
      if (determinant.abs() < 1e-12) return null;
      final (originX, originY) = host.transformOriginOf(element);
      matrix = matrix.multiply(
        Affine.translate(
          originX,
          originY,
        ).multiply(turn).multiply(Affine.translate(-originX, -originY)),
      );
    }
    if (stops.length == 1) return _solid(stops.first.$2);
    final unitX = switch (boxUnits) {
      true => 1.0,
      false => host.viewportWidth,
    };
    final unitY = switch (boxUnits) {
      true => 1.0,
      false => host.viewportHeight,
    };
    double coordinate(int attribute, double fallbackFraction, double basis) {
      final raw = _attribute(chain, attribute, sameKind: true);
      if (raw == null) return fallbackFraction * basis;
      // In box units a percentage is a fraction of the box, as a number is.
      return host.parseLength(raw, switch (boxUnits) {
        true => 1.0,
        false => basis,
      });
    }

    final tile = switch ((_attribute(chain, _spread) ?? 'pad').trim()) {
      'reflect' => ui.TileMode.mirror,
      'repeat' => ui.TileMode.repeated,
      _ => ui.TileMode.clamp,
    };
    final colors = [for (final stop in stops) ui.Color(stop.$2)];
    final positions = [for (final stop in stops) stop.$1];
    if (_arena.tagAtom[element] == _linear) {
      final start = ui.Offset(
        coordinate(_x1, 0, unitX),
        coordinate(_y1, 0, unitY),
      );
      final end = ui.Offset(
        coordinate(_x2, 1, unitX),
        coordinate(_y2, 0, unitY),
      );
      // A gradient whose ends meet paints its last stop, as Chrome does.
      // Indexed rather than `last`, which on a list of a kind the compiler
      // cannot tell keeps `last` of every typed list in an app.
      if (start == end) return _solid(stops[stops.length - 1].$2);
      return ui.Gradient.linear(
        start,
        end,
        colors,
        positions,
        tile,
        matrix.toMatrix4(),
      );
    }
    final diagonal = math.sqrt((unitX * unitX + unitY * unitY) / 2);
    final cx = coordinate(_cx, 0.5, unitX);
    final cy = coordinate(_cy, 0.5, unitY);
    final radius = coordinate(_r, 0.5, diagonal);
    // An end circle of no size paints the last stop.
    if (radius <= 0) return _solid(stops[stops.length - 1].$2);
    final focalX = switch (_attribute(chain, _fx, sameKind: true)) {
      null => cx,
      _ => coordinate(_fx, 0, unitX),
    };
    final focalY = switch (_attribute(chain, _fy, sameKind: true)) {
      null => cy,
      _ => coordinate(_fy, 0, unitY),
    };
    final focalRadius = math.max(0.0, coordinate(_fr, 0, diagonal));
    final centered = focalX == cx && focalY == cy && focalRadius == 0;
    return ui.Gradient.radial(
      ui.Offset(cx, cy),
      radius,
      colors,
      positions,
      tile,
      matrix.toMatrix4(),
      switch (centered) {
        true => null,
        false => ui.Offset(focalX, focalY),
      },
      focalRadius,
    );
  }

  static ui.Shader _solid(int argb) => ui.Gradient.linear(
    ui.Offset.zero,
    const ui.Offset(1, 0),
    [ui.Color(argb), ui.Color(argb)],
    const [0, 1],
  );

  /// [argb] with its alpha scaled by [opacity].
  static ui.Color withOpacity(int argb, double opacity) {
    final alpha = (((argb >> 24) & 0xFF) * opacity.clamp(0.0, 1.0)).round();
    return ui.Color((alpha << 24) | (argb & 0x00FFFFFF));
  }
}
