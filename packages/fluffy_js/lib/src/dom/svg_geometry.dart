import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// An affine transform `[a c e; b d f; 0 0 1]`, as SVG writes one.
typedef SvgMatrix = (
  double a,
  double b,
  double c,
  double d,
  double e,
  double f,
);

/// `getBBox` and `getComputedTextLength` of SVG elements: the box the page
/// lays out for the element, measured back into the element's own user
/// space through the transforms and view boxes above it.
final class SvgGeometry {
  SvgGeometry(this.ctx);

  final DomContext ctx;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  static const SvgMatrix identity = (1, 0, 0, 1, 0, 0);

  late final int _svg = arena.atoms.intern('svg');
  late final int _viewBox = arena.atoms.intern('viewbox');
  late final int _aspect = arena.atoms.intern('preserveaspectratio');
  late final int _transform = arena.atoms.intern('transform');
  late final int _x = arena.atoms.intern('x');
  late final int _y = arena.atoms.intern('y');

  /// Puts the methods on `SVGGraphicsElement.prototype` [graphics].
  void install(JsObject graphics) {
    vm.method(graphics, 'getBBox', (thisValue, _) {
      final box = bboxOf(_node(thisValue));
      return ctx.makeRect?.call(box.x, box.y, box.width, box.height);
    });
    vm.method(
      graphics,
      'getComputedTextLength',
      (thisValue, _) => bboxOf(_node(thisValue)).width,
    );
  }

  int _node(Object? value) {
    final node = ctx.unwrap(value);
    if (node == DocumentArena.noNode) {
      vm.throwError('TypeError', 'Illegal invocation');
    }
    return node;
  }

  /// The box of [node] in its own user space.
  DomBox bboxOf(int node) {
    const none = (x: 0.0, y: 0.0, width: 0.0, height: 0.0);
    if (node == DocumentArena.noNode) return none;
    if (_shapeBox(node) case final box?) return box;
    ctx.environment.ensureLayoutFor(node);
    if (ctx.environment.svgUserBox(node) case final box?) return box;
    final rects = ctx.environment.clientRects(node);
    if (rects.isEmpty) return none;
    final bounds = DomContext.boundsOf(rects);
    final matrix = screenMatrix(node);
    final inverse = _invert(matrix);
    if (inverse == null) return none;
    final corners = [
      _apply(inverse, bounds.x, bounds.y),
      _apply(inverse, bounds.x + bounds.width, bounds.y),
      _apply(inverse, bounds.x, bounds.y + bounds.height),
      _apply(inverse, bounds.x + bounds.width, bounds.y + bounds.height),
    ];
    final xs = [for (final (x, _) in corners) x];
    final ys = [for (final (_, y) in corners) y];
    final left = xs.reduce(math.min);
    final top = ys.reduce(math.min);
    return (
      x: left,
      y: top,
      width: xs.reduce(math.max) - left,
      height: ys.reduce(math.max) - top,
    );
  }

  /// The box a basic shape's attributes give it in its own user space,
  /// exact whatever turns it; `null` for other elements or lengths in
  /// percentages.
  DomBox? _shapeBox(int node) {
    double? read(String name) {
      final text = arena.attribute(node, arena.atoms.intern(name));
      if (text == null) return 0;
      final trimmed = text.trim().replaceFirst(RegExp(r'px$'), '');
      if (trimmed.isEmpty) return 0;
      return double.tryParse(trimmed);
    }

    final tag = arena.atoms.resolve(arena.tagAtom[node]);
    final List<double?> values = switch (tag) {
      'rect' || 'image' || 'foreignobject' => [
        read('x'),
        read('y'),
        read('width'),
        read('height'),
      ],
      'circle' => [read('cx'), read('cy'), read('r'), read('r')],
      'ellipse' => [read('cx'), read('cy'), read('rx'), read('ry')],
      'line' => [read('x1'), read('y1'), read('x2'), read('y2')],
      _ => const [],
    };
    if (values.isEmpty || values.contains(null)) return null;
    final [a, b, c, d] = [for (final value in values) value ?? 0];
    return switch (tag) {
      'circle' || 'ellipse' => (
        x: a - c,
        y: b - d,
        width: 2 * c,
        height: 2 * d,
      ),
      'line' => (
        x: math.min(a, c),
        y: math.min(b, d),
        width: (c - a).abs(),
        height: (d - b).abs(),
      ),
      _ => (x: a, y: b, width: c, height: d),
    };
  }

  /// The transform from [node]'s user space to the document: the outermost
  /// `<svg>`'s place and view box, then every transform and nested view box
  /// down to [node], its own transform included.
  SvgMatrix screenMatrix(int node) {
    final chain = <int>[];
    var cursor = node;
    var outer = DocumentArena.noNode;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      chain.add(cursor);
      if (arena.tagAtom[cursor] == _svg) outer = cursor;
      cursor = arena.flatParent(cursor);
    }
    if (outer == DocumentArena.noNode) return identity;
    var matrix = identity;
    for (final element in chain.reversed.skipWhile((item) => item != outer)) {
      if (arena.tagAtom[element] == _svg) {
        matrix = _multiply(matrix, _viewport(element, element == outer));
      }
      if (arena.attribute(element, _transform) case final text?) {
        matrix = _multiply(matrix, parseTransform(text));
      }
    }
    return matrix;
  }

  /// Where an `<svg>` puts its view box: on the page for the outermost one,
  /// at its `x` and `y` inside another.
  SvgMatrix _viewport(int svg, bool outermost) {
    ctx.environment.ensureLayoutFor(svg);
    final rects = ctx.environment.clientRects(svg);
    final box = switch (rects.isEmpty) {
      true => (x: 0.0, y: 0.0, width: 0.0, height: 0.0),
      false => DomContext.boundsOf(rects),
    };
    final (left, top) = switch (outermost) {
      true => (box.x, box.y),
      false => (
        _number(arena.attribute(svg, _x)),
        _number(arena.attribute(svg, _y)),
      ),
    };
    final place = (1.0, 0.0, 0.0, 1.0, left, top);
    final view = _numbers(arena.attribute(svg, _viewBox) ?? '');
    if (view.length != 4 || view[2] <= 0 || view[3] <= 0) return place;
    final [minX, minY, viewWidth, viewHeight] = view;
    final aspect = (arena.attribute(svg, _aspect) ?? '').trim().toLowerCase();
    var scaleX = box.width / viewWidth;
    var scaleY = box.height / viewHeight;
    var shiftX = 0.0;
    var shiftY = 0.0;
    if (!aspect.startsWith('none')) {
      final slice = aspect.contains('slice');
      final scale = switch (slice) {
        true => math.max(scaleX, scaleY),
        false => math.min(scaleX, scaleY),
      };
      scaleX = scale;
      scaleY = scale;
      final align = switch (aspect.isEmpty) {
        true => 'xmidymid',
        false => aspect.split(RegExp(r'\s+')).first,
      };
      final roomX = box.width - viewWidth * scale;
      final roomY = box.height - viewHeight * scale;
      shiftX = switch (align) {
        _ when align.startsWith('xmid') => roomX / 2,
        _ when align.startsWith('xmax') => roomX,
        _ => 0,
      };
      shiftY = switch (align) {
        _ when align.endsWith('ymid') => roomY / 2,
        _ when align.endsWith('ymax') => roomY,
        _ => 0,
      };
    }
    return _multiply(place, (
      scaleX,
      0,
      0,
      scaleY,
      shiftX - minX * scaleX,
      shiftY - minY * scaleY,
    ));
  }

  /// The matrix an SVG `transform` attribute names; the identity for what
  /// it cannot read.
  static SvgMatrix parseTransform(String text) {
    var matrix = identity;
    for (final match in _function.allMatches(text)) {
      final name = (match[1] ?? '').toLowerCase();
      final args = _numbers(match[2] ?? '');
      double arg(int index, [double fallback = 0]) =>
          switch (index < args.length) {
            true => args[index],
            false => fallback,
          };
      final SvgMatrix step = switch (name) {
        'matrix' when args.length == 6 => (
          args[0],
          args[1],
          args[2],
          args[3],
          args[4],
          args[5],
        ),
        'translate' => (1, 0, 0, 1, arg(0), arg(1)),
        'scale' => (arg(0, 1), 0, 0, arg(1, arg(0, 1)), 0, 0),
        'rotate' => _rotate(arg(0), arg(1), arg(2)),
        'skewx' => (1, 0, math.tan(arg(0) * math.pi / 180), 1, 0, 0),
        'skewy' => (1, math.tan(arg(0) * math.pi / 180), 0, 1, 0, 0),
        _ => identity,
      };
      matrix = _multiply(matrix, step);
    }
    return matrix;
  }

  static SvgMatrix _rotate(double degrees, double cx, double cy) {
    final radians = degrees * math.pi / 180;
    final cos = math.cos(radians);
    final sin = math.sin(radians);
    return _multiply(
      _multiply((1, 0, 0, 1, cx, cy), (cos, sin, -sin, cos, 0, 0)),
      (1, 0, 0, 1, -cx, -cy),
    );
  }

  static final RegExp _function = RegExp(r'([a-zA-Z]+)\s*\(([^)]*)\)');
  static final RegExp _numberPattern = RegExp(
    r'[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?',
  );

  static List<double> _numbers(String text) => [
    for (final match in _numberPattern.allMatches(text))
      double.tryParse(match[0] ?? '') ?? 0,
  ];

  static double _number(String? text) => switch (text) {
    null => 0,
    final value => double.tryParse(value.trim().replaceAll('px', '')) ?? 0,
  };

  static SvgMatrix _multiply(SvgMatrix left, SvgMatrix right) {
    final (a1, b1, c1, d1, e1, f1) = left;
    final (a2, b2, c2, d2, e2, f2) = right;
    return (
      a1 * a2 + c1 * b2,
      b1 * a2 + d1 * b2,
      a1 * c2 + c1 * d2,
      b1 * c2 + d1 * d2,
      a1 * e2 + c1 * f2 + e1,
      b1 * e2 + d1 * f2 + f1,
    );
  }

  static SvgMatrix? _invert(SvgMatrix matrix) {
    final (a, b, c, d, e, f) = matrix;
    final det = a * d - b * c;
    if (det.abs() < 1e-12) return null;
    return (
      d / det,
      -b / det,
      -c / det,
      a / det,
      (c * f - d * e) / det,
      (b * e - a * f) / det,
    );
  }

  static (double, double) _apply(SvgMatrix matrix, double x, double y) {
    final (a, b, c, d, e, f) = matrix;
    return (a * x + c * y + e, b * x + d * y + f);
  }
}
