import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/canvas/canvas_objects.dart';

/// The `i`th argument, `undefined` when missing.
Object? argOf(List<Object?> args, int index) => switch (index < args.length) {
  true => args[index],
  false => undefined,
};

/// The `i`th argument as a number, [fallback] when missing or NaN.
double numberOf(
  Interpreter vm,
  List<Object?> args,
  int index, [
  double fallback = 0,
]) {
  if (index >= args.length) return fallback;
  final value = vm.toNumber(args[index]).toDouble();
  return switch (value.isNaN) {
    true => fallback,
    false => value,
  };
}

/// The six numbers of a `DOMMatrix`, or `null` when [value] is not one.
Affine? affineOf(Interpreter vm, Object? value) {
  if (value is! JsDomMatrix) return null;
  final m = value.m;
  return Affine(m[0], m[1], m[4], m[5], m[12], m[13]);
}

/// `new DOMMatrix([a, b, c, d, e, f])`.
Object? domMatrixOf(Interpreter vm, Affine matrix) =>
    vm.construct(vm.globalObject.lookup('DOMMatrix'), [
      vm.newArray([matrix.a, matrix.b, matrix.c, matrix.d, matrix.e, matrix.f]),
    ]);

/// The radii `roundRect` takes: a number, a `{x, y}` point, or a list of up
/// to four of them. Returns top-left, top-right, bottom-right, bottom-left.
List<ui.Radius> cornerRadii(Interpreter vm, Object? spec) {
  double length(Object? value) {
    final number = vm.toNumber(value).toDouble();
    return switch (number.isNaN) {
      true => 0,
      false => math.max(0, number),
    };
  }

  ui.Radius one(Object? item) {
    if (item is JsObject && item is! JsArray) {
      return ui.Radius.elliptical(
        length(vm.getProp(item, 'x')),
        length(vm.getProp(item, 'y')),
      );
    }
    return ui.Radius.circular(length(item));
  }

  final items = switch (spec) {
    final JsArray list when list.list.isNotEmpty => [
      for (final item in list.list.take(4)) one(item),
    ],
    JsArray() => [ui.Radius.zero],
    _ when identical(spec, undefined) => [ui.Radius.zero],
    _ => [one(spec)],
  };
  return switch (items.length) {
    1 => [items[0], items[0], items[0], items[0]],
    2 => [items[0], items[1], items[0], items[1]],
    3 => [items[0], items[1], items[2], items[1]],
    _ => items,
  };
}

/// Installs `moveTo`, `lineTo`, `arc` and the rest on [proto], for objects
/// that [target] resolves to a path owner.
void installPathMethods(
  Interpreter vm,
  JsObject proto,
  PathOwner Function(Object? thisValue) target,
) {
  double n(List<Object?> args, int index) => numberOf(vm, args, index);

  bool finite(List<Object?> args, int count) {
    for (var i = 0; i < count; i++) {
      if (!vm.toNumber(argOf(args, i)).toDouble().isFinite) return false;
    }
    return true;
  }

  void begin(PathState shape, double x, double y) {
    if (shape.started) return;
    shape.path.moveTo(x, y);
    shape
      ..started = true
      ..x = x
      ..y = y
      ..startX = x
      ..startY = y;
  }

  void moveCurrent(PathState shape, double x, double y) {
    shape
      ..x = x
      ..y = y;
  }

  vm.method(proto, 'moveTo', (thisValue, args) {
    if (!finite(args, 2)) return undefined;
    final shape = target(thisValue).shape;
    shape.path.moveTo(n(args, 0), n(args, 1));
    shape
      ..started = true
      ..x = n(args, 0)
      ..y = n(args, 1)
      ..startX = n(args, 0)
      ..startY = n(args, 1);
    return undefined;
  }, arity: 2);
  vm.method(proto, 'lineTo', (thisValue, args) {
    if (!finite(args, 2)) return undefined;
    final shape = target(thisValue).shape;
    if (!shape.started) {
      begin(shape, n(args, 0), n(args, 1));
      return undefined;
    }
    shape.path.lineTo(n(args, 0), n(args, 1));
    moveCurrent(shape, n(args, 0), n(args, 1));
    return undefined;
  }, arity: 2);
  vm.method(proto, 'closePath', (thisValue, _) {
    final shape = target(thisValue).shape;
    if (!shape.started) return undefined;
    shape.path.close();
    moveCurrent(shape, shape.startX, shape.startY);
    return undefined;
  });
  vm.method(proto, 'bezierCurveTo', (thisValue, args) {
    if (!finite(args, 6)) return undefined;
    final shape = target(thisValue).shape;
    begin(shape, n(args, 0), n(args, 1));
    shape.path.cubicTo(
      n(args, 0),
      n(args, 1),
      n(args, 2),
      n(args, 3),
      n(args, 4),
      n(args, 5),
    );
    moveCurrent(shape, n(args, 4), n(args, 5));
    return undefined;
  }, arity: 6);
  vm.method(proto, 'quadraticCurveTo', (thisValue, args) {
    if (!finite(args, 4)) return undefined;
    final shape = target(thisValue).shape;
    begin(shape, n(args, 0), n(args, 1));
    shape.path.quadraticBezierTo(
      n(args, 0),
      n(args, 1),
      n(args, 2),
      n(args, 3),
    );
    moveCurrent(shape, n(args, 2), n(args, 3));
    return undefined;
  }, arity: 4);
  vm.method(proto, 'rect', (thisValue, args) {
    if (!finite(args, 4)) return undefined;
    final shape = target(thisValue).shape;
    shape.path.addRect(
      ui.Rect.fromLTWH(n(args, 0), n(args, 1), n(args, 2), n(args, 3)),
    );
    shape
      ..started = true
      ..x = n(args, 0)
      ..y = n(args, 1)
      ..startX = n(args, 0)
      ..startY = n(args, 1);
    return undefined;
  }, arity: 4);
  vm.method(proto, 'roundRect', (thisValue, args) {
    if (!finite(args, 4)) return undefined;
    final shape = target(thisValue).shape;
    final x = n(args, 0);
    final y = n(args, 1);
    final w = n(args, 2);
    final h = n(args, 3);
    final radii = cornerRadii(vm, argOf(args, 4));
    final left = math.min(x, x + w);
    final top = math.min(y, y + h);
    shape.path.addRRect(
      ui.RRect.fromLTRBAndCorners(
        left,
        top,
        left + w.abs(),
        top + h.abs(),
        topLeft: radii[0],
        topRight: radii[1],
        bottomRight: radii[2],
        bottomLeft: radii[3],
      ),
    );
    shape
      ..started = true
      ..x = x
      ..y = y
      ..startX = x
      ..startY = y;
    return undefined;
  }, arity: 4);
  vm.method(proto, 'arc', (thisValue, args) {
    if (!finite(args, 5)) return undefined;
    final radius = n(args, 2);
    if (radius < 0) {
      vm.throwError(
        'IndexSizeError',
        "Failed to execute 'arc': The radius provided ($radius) is negative.",
      );
    }
    arcOnPath(
      target(thisValue).shape,
      n(args, 0),
      n(args, 1),
      radius,
      radius,
      0,
      n(args, 3),
      n(args, 4),
      vm.toBoolean(argOf(args, 5)),
    );
    return undefined;
  }, arity: 5);
  vm.method(proto, 'ellipse', (thisValue, args) {
    if (!finite(args, 7)) return undefined;
    if (n(args, 2) < 0 || n(args, 3) < 0) {
      vm.throwError(
        'IndexSizeError',
        "Failed to execute 'ellipse': The major or minor radius is negative.",
      );
    }
    arcOnPath(
      target(thisValue).shape,
      n(args, 0),
      n(args, 1),
      n(args, 2),
      n(args, 3),
      n(args, 4),
      n(args, 5),
      n(args, 6),
      vm.toBoolean(argOf(args, 7)),
    );
    return undefined;
  }, arity: 7);
  vm.method(proto, 'arcTo', (thisValue, args) {
    if (!finite(args, 5)) return undefined;
    final radius = n(args, 4);
    if (radius < 0) {
      vm.throwError(
        'IndexSizeError',
        "Failed to execute 'arcTo': The radius provided ($radius) is negative.",
      );
    }
    arcToPoint(
      target(thisValue).shape,
      n(args, 0),
      n(args, 1),
      n(args, 2),
      n(args, 3),
      radius,
    );
    return undefined;
  }, arity: 5);
}

/// `Path2D.prototype.addPath(path, matrix)`.
void addPathTo(PathState shape, ui.Path other, Affine? matrix) {
  switch (matrix) {
    case final Affine affine:
      shape.path.addPath(other, ui.Offset.zero, matrix4: affine.toMatrix4());
    case null:
      shape.path.addPath(other, ui.Offset.zero);
  }
  shape.started = true;
}

/// Adds an arc of an ellipse; the angles run clockwise from the +x axis.
/// An arc that follows other segments is joined to them with a line.
void arcOnPath(
  PathState shape,
  double cx,
  double cy,
  double rx,
  double ry,
  double rotation,
  double start,
  double end,
  bool counterClockwise,
) {
  const full = 2 * math.pi;
  var sweep = end - start;
  final wholeTurn = switch (counterClockwise) {
    true => sweep <= -full,
    false => sweep >= full,
  };
  if (wholeTurn) {
    sweep = switch (counterClockwise) {
      true => -full,
      false => full,
    };
  }
  if (!wholeTurn) {
    sweep %= full;
    if (counterClockwise && sweep > 0) sweep -= full;
    if (!counterClockwise && sweep < 0) sweep += full;
  }
  final piece = ui.Path()
    ..addArc(
      ui.Rect.fromCenter(
        center: ui.Offset.zero,
        width: 2 * rx.abs(),
        height: 2 * ry.abs(),
      ),
      start,
      sweep,
    );
  final matrix = Affine.translate(
    cx,
    cy,
  ).multiply(Affine.rotate(rotation * 180 / math.pi));
  final moved = piece.transform(matrix.toMatrix4());
  final first = matrix.apply(rx * math.cos(start), ry * math.sin(start));
  final last = matrix.apply(
    rx * math.cos(start + sweep),
    ry * math.sin(start + sweep),
  );
  switch (shape.started) {
    case true:
      shape.path.extendWithPath(moved, ui.Offset.zero);
    case false:
      shape.path.addPath(moved, ui.Offset.zero);
      shape
        ..startX = first.$1
        ..startY = first.$2;
  }
  shape
    ..started = true
    ..x = last.$1
    ..y = last.$2;
}

/// The tangent arc of `arcTo`: a line to where a circle of [radius] touches
/// the lines through the current point, `(x1, y1)` and `(x2, y2)`, then the
/// arc to the second touching point.
void arcToPoint(
  PathState shape,
  double x1,
  double y1,
  double x2,
  double y2,
  double radius,
) {
  if (!shape.started) {
    shape.path.moveTo(x1, y1);
    shape
      ..started = true
      ..x = x1
      ..y = y1
      ..startX = x1
      ..startY = y1;
  }
  final x0 = shape.x;
  final y0 = shape.y;
  void lineToFirst() {
    shape.path.lineTo(x1, y1);
    shape
      ..x = x1
      ..y = y1;
  }

  final degenerate =
      (x0 == x1 && y0 == y1) || (x1 == x2 && y1 == y2) || radius == 0;
  if (degenerate) {
    lineToFirst();
    return;
  }
  final ax = x0 - x1;
  final ay = y0 - y1;
  final bx = x2 - x1;
  final by = y2 - y1;
  final lengthA = math.sqrt(ax * ax + ay * ay);
  final lengthB = math.sqrt(bx * bx + by * by);
  final cross = ax * by - ay * bx;
  if (cross.abs() < 1e-12 * lengthA * lengthB) {
    lineToFirst();
    return;
  }
  final ux = ax / lengthA;
  final uy = ay / lengthA;
  final vx = bx / lengthB;
  final vy = by / lengthB;
  final cosine = (ux * vx + uy * vy).clamp(-1.0, 1.0);
  final angle = math.acos(cosine);
  final reach = radius / math.tan(angle / 2);
  final t1x = x1 + ux * reach;
  final t1y = y1 + uy * reach;
  final t2x = x1 + vx * reach;
  final t2y = y1 + vy * reach;
  var bisectX = ux + vx;
  var bisectY = uy + vy;
  final bisect = math.sqrt(bisectX * bisectX + bisectY * bisectY);
  bisectX /= bisect;
  bisectY /= bisect;
  final distance = radius / math.sin(angle / 2);
  final cx = x1 + bisectX * distance;
  final cy = y1 + bisectY * distance;
  final startAngle = math.atan2(t1y - cy, t1x - cx);
  final endAngle = math.atan2(t2y - cy, t2x - cx);
  final turnsClockwise = (x1 - x0) * (y2 - y1) - (y1 - y0) * (x2 - x1) > 0;
  shape.path.lineTo(t1x, t1y);
  arcOnPath(
    shape,
    cx,
    cy,
    radius,
    radius,
    0,
    startAngle,
    endAngle,
    !turnsClockwise,
  );
}
