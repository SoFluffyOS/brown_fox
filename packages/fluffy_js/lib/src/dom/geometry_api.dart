import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_js/src/builtins/binary.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/typed_arrays.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A `DOMRect` or `DOMRectReadOnly`.
final class JsDomRect extends JsObject {
  JsDomRect(super.proto, this.x, this.y, this.width, this.height);

  double x;
  double y;
  double width;
  double height;

  @override
  String get className => 'DOMRect';

  double get left => math.min(x, x + width);
  double get right => math.max(x, x + width);
  double get top => math.min(y, y + height);
  double get bottom => math.max(y, y + height);
}

/// A `DOMPoint` or `DOMPointReadOnly`.
final class JsDomPoint extends JsObject {
  JsDomPoint(super.proto, this.x, this.y, this.z, this.w);

  double x;
  double y;
  double z;
  double w;

  @override
  String get className => 'DOMPoint';
}

/// A `DOMMatrix` or `DOMMatrixReadOnly`: sixteen numbers in column order,
/// `m[column * 4 + row]`, so `a` is `m[0]` and `e` is `m[12]`.
final class JsDomMatrix extends JsObject {
  JsDomMatrix(super.proto, this.m, {this.is2D = true});

  List<double> m;
  bool is2D;

  @override
  String get className => 'DOMMatrix';
}

/// Geometry classes: rectangles, points and matrices.
final class GeometryApi {
  GeometryApi(this.ctx);

  final DomContext ctx;

  late final JsObject rectReadOnlyProto;
  late final JsObject rectProto;
  late final JsObject pointReadOnlyProto;
  late final JsObject pointProto;
  late final JsObject matrixReadOnlyProto;
  late final JsObject matrixProto;

  Interpreter get vm => ctx.vm;

  JsDomRect makeRect(double x, double y, double width, double height) =>
      JsDomRect(rectProto, x, y, width, height);

  static List<double> identity() => [
    1, 0, 0, 0, //
    0, 1, 0, 0,
    0, 0, 1, 0,
    0, 0, 0, 1,
  ];

  double _number(Object? value, [double fallback = 0]) {
    if (identical(value, undefined)) return fallback;
    return vm.toNumber(value).toDouble();
  }

  // ───────────── matrix math ─────────────

  static List<double> multiply(List<double> a, List<double> b) {
    final out = List<double>.filled(16, 0);
    for (var column = 0; column < 4; column++) {
      for (var row = 0; row < 4; row++) {
        var sum = 0.0;
        for (var k = 0; k < 4; k++) {
          sum += a[k * 4 + row] * b[column * 4 + k];
        }
        out[column * 4 + row] = sum;
      }
    }
    return out;
  }

  static List<double> translation(double x, double y, double z) => identity()
    ..[12] = x
    ..[13] = y
    ..[14] = z;

  static List<double> scaling(double x, double y, double z) => identity()
    ..[0] = x
    ..[5] = y
    ..[10] = z;

  static List<double> rotationAxis(
    double x,
    double y,
    double z,
    double degrees,
  ) {
    final length = math.sqrt(x * x + y * y + z * z);
    if (length == 0) return identity();
    final ux = x / length;
    final uy = y / length;
    final uz = z / length;
    final angle = degrees * math.pi / 180;
    final c = math.cos(angle);
    final s = math.sin(angle);
    final t = 1 - c;
    return [
      c + ux * ux * t, uy * ux * t + uz * s, uz * ux * t - uy * s, 0, //
      ux * uy * t - uz * s, c + uy * uy * t, uz * uy * t + ux * s, 0,
      ux * uz * t + uy * s, uy * uz * t - ux * s, c + uz * uz * t, 0,
      0, 0, 0, 1,
    ];
  }

  /// The inverse of [m], or `null` when it has none.
  static List<double>? invert(List<double> m) {
    final inv = List<double>.filled(16, 0);
    inv[0] =
        m[5] * m[10] * m[15] -
        m[5] * m[11] * m[14] -
        m[9] * m[6] * m[15] +
        m[9] * m[7] * m[14] +
        m[13] * m[6] * m[11] -
        m[13] * m[7] * m[10];
    inv[4] =
        -m[4] * m[10] * m[15] +
        m[4] * m[11] * m[14] +
        m[8] * m[6] * m[15] -
        m[8] * m[7] * m[14] -
        m[12] * m[6] * m[11] +
        m[12] * m[7] * m[10];
    inv[8] =
        m[4] * m[9] * m[15] -
        m[4] * m[11] * m[13] -
        m[8] * m[5] * m[15] +
        m[8] * m[7] * m[13] +
        m[12] * m[5] * m[11] -
        m[12] * m[7] * m[9];
    inv[12] =
        -m[4] * m[9] * m[14] +
        m[4] * m[10] * m[13] +
        m[8] * m[5] * m[14] -
        m[8] * m[6] * m[13] -
        m[12] * m[5] * m[10] +
        m[12] * m[6] * m[9];
    inv[1] =
        -m[1] * m[10] * m[15] +
        m[1] * m[11] * m[14] +
        m[9] * m[2] * m[15] -
        m[9] * m[3] * m[14] -
        m[13] * m[2] * m[11] +
        m[13] * m[3] * m[10];
    inv[5] =
        m[0] * m[10] * m[15] -
        m[0] * m[11] * m[14] -
        m[8] * m[2] * m[15] +
        m[8] * m[3] * m[14] +
        m[12] * m[2] * m[11] -
        m[12] * m[3] * m[10];
    inv[9] =
        -m[0] * m[9] * m[15] +
        m[0] * m[11] * m[13] +
        m[8] * m[1] * m[15] -
        m[8] * m[3] * m[13] -
        m[12] * m[1] * m[11] +
        m[12] * m[3] * m[9];
    inv[13] =
        m[0] * m[9] * m[14] -
        m[0] * m[10] * m[13] -
        m[8] * m[1] * m[14] +
        m[8] * m[2] * m[13] +
        m[12] * m[1] * m[10] -
        m[12] * m[2] * m[9];
    inv[2] =
        m[1] * m[6] * m[15] -
        m[1] * m[7] * m[14] -
        m[5] * m[2] * m[15] +
        m[5] * m[3] * m[14] +
        m[13] * m[2] * m[7] -
        m[13] * m[3] * m[6];
    inv[6] =
        -m[0] * m[6] * m[15] +
        m[0] * m[7] * m[14] +
        m[4] * m[2] * m[15] -
        m[4] * m[3] * m[14] -
        m[12] * m[2] * m[7] +
        m[12] * m[3] * m[6];
    inv[10] =
        m[0] * m[5] * m[15] -
        m[0] * m[7] * m[13] -
        m[4] * m[1] * m[15] +
        m[4] * m[3] * m[13] +
        m[12] * m[1] * m[7] -
        m[12] * m[3] * m[5];
    inv[14] =
        -m[0] * m[5] * m[14] +
        m[0] * m[6] * m[13] +
        m[4] * m[1] * m[14] -
        m[4] * m[2] * m[13] -
        m[12] * m[1] * m[6] +
        m[12] * m[2] * m[5];
    inv[3] =
        -m[1] * m[6] * m[11] +
        m[1] * m[7] * m[10] +
        m[5] * m[2] * m[11] -
        m[5] * m[3] * m[10] -
        m[9] * m[2] * m[7] +
        m[9] * m[3] * m[6];
    inv[7] =
        m[0] * m[6] * m[11] -
        m[0] * m[7] * m[10] -
        m[4] * m[2] * m[11] +
        m[4] * m[3] * m[10] +
        m[8] * m[2] * m[7] -
        m[8] * m[3] * m[6];
    inv[11] =
        -m[0] * m[5] * m[11] +
        m[0] * m[7] * m[9] +
        m[4] * m[1] * m[11] -
        m[4] * m[3] * m[9] -
        m[8] * m[1] * m[7] +
        m[8] * m[3] * m[5];
    inv[15] =
        m[0] * m[5] * m[10] -
        m[0] * m[6] * m[9] -
        m[4] * m[1] * m[10] +
        m[4] * m[2] * m[9] +
        m[8] * m[1] * m[6] -
        m[8] * m[2] * m[5];
    final determinant =
        m[0] * inv[0] + m[1] * inv[4] + m[2] * inv[8] + m[3] * inv[12];
    if (determinant == 0 || determinant.isNaN) return null;
    for (var index = 0; index < 16; index++) {
      inv[index] = inv[index] / determinant;
    }
    return inv;
  }

  /// Reads a CSS transform list such as `translate(10px) rotate(45deg)`.
  List<double>? parseTransform(String text) {
    final source = text.trim();
    if (source.isEmpty || source == 'none') return identity();
    var result = identity();
    final pattern = RegExp(r'([a-zA-Z0-9]+)\(([^)]*)\)');
    var consumed = 0;
    for (final match in pattern.allMatches(source)) {
      if (source.substring(consumed, match.start).trim().isNotEmpty) {
        return null;
      }
      consumed = match.end;
      final name = (match.group(1) ?? '').toLowerCase();
      final args = (match.group(2) ?? '')
          .split(',')
          .map((part) => part.trim())
          .where((part) => part.isNotEmpty)
          .toList();
      double length(int index, [double fallback = 0]) {
        if (index >= args.length) return fallback;
        return double.tryParse(
              args[index].replaceAll(RegExp(r'[a-z%]+$'), ''),
            ) ??
            fallback;
      }

      double angle(int index) {
        if (index >= args.length) return 0;
        final raw = args[index];
        final value =
            double.tryParse(raw.replaceAll(RegExp(r'[a-z]+$'), '')) ?? 0;
        if (raw.endsWith('rad')) return value * 180 / math.pi;
        if (raw.endsWith('grad')) return value * 0.9;
        if (raw.endsWith('turn')) return value * 360;
        return value;
      }

      final List<double> next;
      switch (name) {
        case 'matrix':
          if (args.length != 6) return null;
          next = identity()
            ..[0] = length(0)
            ..[1] = length(1)
            ..[4] = length(2)
            ..[5] = length(3)
            ..[12] = length(4)
            ..[13] = length(5);
        case 'matrix3d':
          if (args.length != 16) return null;
          next = [for (var index = 0; index < 16; index++) length(index)];
        case 'translate':
          next = translation(length(0), length(1), 0);
        case 'translatex':
          next = translation(length(0), 0, 0);
        case 'translatey':
          next = translation(0, length(0), 0);
        case 'translatez':
          next = translation(0, 0, length(0));
        case 'translate3d':
          next = translation(length(0), length(1), length(2));
        case 'scale':
          next = scaling(length(0, 1), length(1, length(0, 1)), 1);
        case 'scalex':
          next = scaling(length(0, 1), 1, 1);
        case 'scaley':
          next = scaling(1, length(0, 1), 1);
        case 'scalez':
          next = scaling(1, 1, length(0, 1));
        case 'scale3d':
          next = scaling(length(0, 1), length(1, 1), length(2, 1));
        case 'rotate' || 'rotatez':
          next = rotationAxis(0, 0, 1, angle(0));
        case 'rotatex':
          next = rotationAxis(1, 0, 0, angle(0));
        case 'rotatey':
          next = rotationAxis(0, 1, 0, angle(0));
        case 'rotate3d':
          next = rotationAxis(length(0), length(1), length(2), angle(3));
        case 'skewx':
          next = identity()..[4] = math.tan(angle(0) * math.pi / 180);
        case 'skewy':
          next = identity()..[1] = math.tan(angle(0) * math.pi / 180);
        case 'skew':
          next = identity()
            ..[4] = math.tan(angle(0) * math.pi / 180)
            ..[1] = math.tan(angle(1) * math.pi / 180);
        case 'perspective':
          final distance = length(0);
          next = identity();
          if (distance != 0) next[11] = -1 / distance;
        default:
          return null;
      }
      result = multiply(result, next);
    }
    if (source.substring(consumed).trim().isNotEmpty) return null;
    return result;
  }

  JsDomMatrix newMatrix(List<double> values, {bool? is2D, JsObject? proto}) {
    final flat =
        is2D ??
        (values[2] == 0 &&
            values[3] == 0 &&
            values[6] == 0 &&
            values[7] == 0 &&
            values[8] == 0 &&
            values[9] == 0 &&
            values[10] == 1 &&
            values[11] == 0 &&
            values[14] == 0 &&
            values[15] == 1);
    return JsDomMatrix(proto ?? matrixProto, values, is2D: flat);
  }

  // ───────────── installation ─────────────

  void install() {
    ctx.makeRect = (x, y, width, height) => makeRect(x, y, width, height);
    _installRect();
    _installPoint();
    _installMatrix();
  }

  void _installRect() {
    rectReadOnlyProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    rectProto = JsObject(rectReadOnlyProto)..hidesFromEnumeration = true;
    JsDomRect build(List<Object?> args, JsObject proto) => JsDomRect(
      proto,
      _number(argAt(args, 0)),
      _number(argAt(args, 1)),
      _number(argAt(args, 2)),
      _number(argAt(args, 3)),
    );
    final readOnly = vm.defineConstructor(
      'DOMRectReadOnly',
      rectReadOnlyProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'DOMRectReadOnly': Please use the 'new' operator.",
      ),
      (args, target) => build(args, vm.prototypeFor(target, rectReadOnlyProto)),
      arity: 0,
    );
    final writable = vm.defineConstructor(
      'DOMRect',
      rectProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'DOMRect': Please use the 'new' operator.",
      ),
      (args, target) => build(args, vm.prototypeFor(target, rectProto)),
      arity: 0,
    );
    vm.fillOnFirstUse([readOnly, writable, rectReadOnlyProto, rectProto], () {
      JsDomRect self(Object? value) {
        if (value is JsDomRect) return value;
        vm.throwError('TypeError', 'Illegal invocation');
      }

      for (final constructor in [readOnly, writable]) {
        final isWritable = constructor == writable;
        vm.method1(constructor, 'fromRect', (_, first) {
          final init = first;
          double read(String name) => switch (init) {
            final JsObject object => _number(vm.getProp(object, name)),
            _ => 0,
          };
          return JsDomRect(
            switch (isWritable) {
              true => rectProto,
              false => rectReadOnlyProto,
            },
            read('x'),
            read('y'),
            read('width'),
            read('height'),
          );
        });
      }
      for (final name in const ['x', 'y', 'width', 'height']) {
        vm.accessor(
          rectReadOnlyProto,
          name,
          (thisValue, _) => switch (name) {
            'x' => self(thisValue).x,
            'y' => self(thisValue).y,
            'width' => self(thisValue).width,
            _ => self(thisValue).height,
          },
        );
        vm.accessor(
          rectProto,
          name,
          (thisValue, _) => switch (name) {
            'x' => self(thisValue).x,
            'y' => self(thisValue).y,
            'width' => self(thisValue).width,
            _ => self(thisValue).height,
          },
          (thisValue, args) {
            final rect = self(thisValue);
            final value = _number(argAt(args, 0));
            switch (name) {
              case 'x':
                rect.x = value;
              case 'y':
                rect.y = value;
              case 'width':
                rect.width = value;
              default:
                rect.height = value;
            }
            return undefined;
          },
        );
      }
      vm.accessor(
        rectReadOnlyProto,
        'left',
        (thisValue, _) => self(thisValue).left,
      );
      vm.accessor(
        rectReadOnlyProto,
        'right',
        (thisValue, _) => self(thisValue).right,
      );
      vm.accessor(
        rectReadOnlyProto,
        'top',
        (thisValue, _) => self(thisValue).top,
      );
      vm.accessor(
        rectReadOnlyProto,
        'bottom',
        (thisValue, _) => self(thisValue).bottom,
      );
      vm.method(rectReadOnlyProto, 'toJSON', (thisValue, _) {
        final rect = self(thisValue);
        return vm.newObject()
          ..put('x', rect.x)
          ..put('y', rect.y)
          ..put('width', rect.width)
          ..put('height', rect.height)
          ..put('top', rect.top)
          ..put('right', rect.right)
          ..put('bottom', rect.bottom)
          ..put('left', rect.left);
      });
    });
  }

  void _installPoint() {
    pointReadOnlyProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    pointProto = JsObject(pointReadOnlyProto)..hidesFromEnumeration = true;
    JsDomPoint build(List<Object?> args, JsObject proto) => JsDomPoint(
      proto,
      _number(argAt(args, 0)),
      _number(argAt(args, 1)),
      _number(argAt(args, 2)),
      _number(argAt(args, 3), 1),
    );
    final readOnly = vm.defineConstructor(
      'DOMPointReadOnly',
      pointReadOnlyProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'DOMPointReadOnly': Please use the 'new' operator.",
      ),
      (args, target) =>
          build(args, vm.prototypeFor(target, pointReadOnlyProto)),
    );
    final writable = vm.defineConstructor(
      'DOMPoint',
      pointProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'DOMPoint': Please use the 'new' operator.",
      ),
      (args, target) => build(args, vm.prototypeFor(target, pointProto)),
    );
    vm.fillOnFirstUse([readOnly, writable, pointReadOnlyProto, pointProto], () {
      JsDomPoint self(Object? value) {
        if (value is JsDomPoint) return value;
        vm.throwError('TypeError', 'Illegal invocation');
      }

      for (final constructor in [readOnly, writable]) {
        final isWritable = constructor == writable;
        vm.method1(constructor, 'fromPoint', (_, first) {
          final init = first;
          double read(String name, [double fallback = 0]) => switch (init) {
            final JsObject object => _number(
              vm.getProp(object, name),
              fallback,
            ),
            _ => fallback,
          };
          return JsDomPoint(
            switch (isWritable) {
              true => pointProto,
              false => pointReadOnlyProto,
            },
            read('x'),
            read('y'),
            read('z'),
            read('w', 1),
          );
        });
      }
      for (final name in const ['x', 'y', 'z', 'w']) {
        double get(JsDomPoint point) => switch (name) {
          'x' => point.x,
          'y' => point.y,
          'z' => point.z,
          _ => point.w,
        };
        vm.accessor(
          pointReadOnlyProto,
          name,
          (thisValue, _) => get(self(thisValue)),
        );
        vm.accessor(pointProto, name, (thisValue, _) => get(self(thisValue)), (
          thisValue,
          args,
        ) {
          final point = self(thisValue);
          final value = _number(argAt(args, 0));
          switch (name) {
            case 'x':
              point.x = value;
            case 'y':
              point.y = value;
            case 'z':
              point.z = value;
            default:
              point.w = value;
          }
          return undefined;
        });
      }
      vm.method1(pointReadOnlyProto, 'matrixTransform', (thisValue, first) {
        final point = self(thisValue);
        final matrix = first;
        final m = switch (matrix) {
          final JsDomMatrix value => value.m,
          _ => identity(),
        };
        return JsDomPoint(
          pointProto,
          m[0] * point.x + m[4] * point.y + m[8] * point.z + m[12] * point.w,
          m[1] * point.x + m[5] * point.y + m[9] * point.z + m[13] * point.w,
          m[2] * point.x + m[6] * point.y + m[10] * point.z + m[14] * point.w,
          m[3] * point.x + m[7] * point.y + m[11] * point.z + m[15] * point.w,
        );
      });
      vm.method(pointReadOnlyProto, 'toJSON', (thisValue, _) {
        final point = self(thisValue);
        return vm.newObject()
          ..put('x', point.x)
          ..put('y', point.y)
          ..put('z', point.z)
          ..put('w', point.w);
      });
    });
  }

  JsDomMatrix _matrix(Object? value) {
    if (value is JsDomMatrix) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  List<double>? _fromInit(Object? init) {
    if (identical(init, undefined) || init == null) return identity();
    if (init is String) return parseTransform(init);
    final values = <double>[];
    final binary = vm.bytesOfBinary(init);
    final items = switch (init) {
      final JsTypedArray array => [for (final value in array.view) value],
      final JsObject object when binary == null => vm.listFrom(object),
      _ => const <Object?>[],
    };
    for (final item in items) {
      values.add(_number(item));
    }
    if (values.length == 6) {
      return identity()
        ..[0] = values[0]
        ..[1] = values[1]
        ..[4] = values[2]
        ..[5] = values[3]
        ..[12] = values[4]
        ..[13] = values[5];
    }
    if (values.length == 16) return values;
    return null;
  }

  void _installMatrix() {
    matrixReadOnlyProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    matrixProto = JsObject(matrixReadOnlyProto)..hidesFromEnumeration = true;
    JsDomMatrix build(List<Object?> args, JsObject proto) {
      final values = _fromInit(argAt(args, 0));
      if (values == null) {
        vm.throwError(
          'SyntaxError',
          "Failed to construct 'DOMMatrix': The string provided is invalid.",
        );
      }
      return newMatrix(List.of(values), proto: proto);
    }

    final readOnly = vm.defineConstructor(
      'DOMMatrixReadOnly',
      matrixReadOnlyProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'DOMMatrixReadOnly': Please use the 'new' operator.",
      ),
      (args, target) =>
          build(args, vm.prototypeFor(target, matrixReadOnlyProto)),
    );
    final writable = vm.defineConstructor(
      'DOMMatrix',
      matrixProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'DOMMatrix': Please use the 'new' operator.",
      ),
      (args, target) => build(args, vm.prototypeFor(target, matrixProto)),
    );
    vm.fillOnFirstUse([readOnly, writable, matrixReadOnlyProto, matrixProto], () {
      for (final constructor in [readOnly, writable]) {
        final proto = switch (constructor == writable) {
          true => matrixProto,
          false => matrixReadOnlyProto,
        };
        vm.method1(constructor, 'fromMatrix', (_, first) {
          final init = first;
          if (init is JsDomMatrix) {
            return newMatrix(List.of(init.m), is2D: init.is2D, proto: proto);
          }
          final values = identity();
          if (init is JsObject) {
            const names = ['a', 'b', 'c', 'd', 'e', 'f'];
            const slots = [0, 1, 4, 5, 12, 13];
            for (var index = 0; index < names.length; index++) {
              final value = vm.getProp(init, names[index]);
              if (!identical(value, undefined)) {
                values[slots[index]] = _number(value);
              }
            }
          }
          return newMatrix(values, proto: proto);
        });
        vm.method1(
          constructor,
          'fromFloat32Array',
          (_, first) => newMatrix(_fromInit(first) ?? identity(), proto: proto),
        );
        vm.method1(
          constructor,
          'fromFloat64Array',
          (_, first) => newMatrix(_fromInit(first) ?? identity(), proto: proto),
        );
      }
      const names2D = {'a': 0, 'b': 1, 'c': 4, 'd': 5, 'e': 12, 'f': 13};
      names2D.forEach((name, slot) {
        vm.accessor(
          matrixReadOnlyProto,
          name,
          (thisValue, _) => _matrix(thisValue).m[slot],
        );
        vm.accessor(
          matrixProto,
          name,
          (thisValue, _) => _matrix(thisValue).m[slot],
          (thisValue, args) {
            _matrix(thisValue).m[slot] = _number(argAt(args, 0));
            return undefined;
          },
        );
      });
      for (var column = 1; column <= 4; column++) {
        for (var row = 1; row <= 4; row++) {
          final slot = (column - 1) * 4 + (row - 1);
          final name = 'm$column$row';
          vm.accessor(
            matrixReadOnlyProto,
            name,
            (thisValue, _) => _matrix(thisValue).m[slot],
          );
          vm.accessor(
            matrixProto,
            name,
            (thisValue, _) => _matrix(thisValue).m[slot],
            (thisValue, args) {
              final matrix = _matrix(thisValue);
              matrix.m[slot] = _number(argAt(args, 0));
              if (slot != 0 &&
                  slot != 1 &&
                  slot != 4 &&
                  slot != 5 &&
                  slot != 12 &&
                  slot != 13) {
                matrix.is2D = false;
              }
              return undefined;
            },
          );
        }
      }
      vm.accessor(
        matrixReadOnlyProto,
        'is2D',
        (thisValue, _) => _matrix(thisValue).is2D,
      );
      vm.accessor(matrixReadOnlyProto, 'isIdentity', (thisValue, _) {
        final m = _matrix(thisValue).m;
        final id = identity();
        for (var index = 0; index < 16; index++) {
          if (m[index] != id[index]) return false;
        }
        return true;
      });

      JsDomMatrix derive(
        JsDomMatrix source,
        List<double> values, {
        bool? is2D,
      }) => newMatrix(values, is2D: is2D);
      void both(
        String name,
        List<double> Function(JsDomMatrix matrix, List<Object?> args) apply, {
        bool? flat,
        int arity = 0,
      }) {
        vm.method(matrixReadOnlyProto, name, (thisValue, args) {
          final matrix = _matrix(thisValue);
          return derive(matrix, apply(matrix, args), is2D: flat);
        }, arity: arity);
        vm.method(matrixProto, '${name}Self', (thisValue, args) {
          final matrix = _matrix(thisValue);
          matrix.m = apply(matrix, args);
          if (flat == false) matrix.is2D = false;
          return matrix;
        }, arity: arity);
      }

      both('multiply', (matrix, args) {
        final other = argAt(args, 0);
        final values = switch (other) {
          final JsDomMatrix value => value.m,
          _ => _fromInit(other) ?? identity(),
        };
        return multiply(matrix.m, values);
      }, arity: 1);
      both(
        'translate',
        (matrix, args) => multiply(
          matrix.m,
          translation(
            _number(argAt(args, 0)),
            _number(argAt(args, 1)),
            _number(argAt(args, 2)),
          ),
        ),
        arity: 2,
      );
      both('scale', (matrix, args) {
        final x = _number(argAt(args, 0), 1);
        final y = _number(argAt(args, 1), x);
        final z = _number(argAt(args, 2), 1);
        final ox = _number(argAt(args, 3));
        final oy = _number(argAt(args, 4));
        final oz = _number(argAt(args, 5));
        var out = multiply(matrix.m, translation(ox, oy, oz));
        out = multiply(out, scaling(x, y, z));
        return multiply(out, translation(-ox, -oy, -oz));
      }, arity: 1);
      both(
        'scale3d',
        (matrix, args) {
          final factor = _number(argAt(args, 0), 1);
          final ox = _number(argAt(args, 1));
          final oy = _number(argAt(args, 2));
          final oz = _number(argAt(args, 3));
          var out = multiply(matrix.m, translation(ox, oy, oz));
          out = multiply(out, scaling(factor, factor, factor));
          return multiply(out, translation(-ox, -oy, -oz));
        },
        flat: false,
        arity: 1,
      );
      both(
        'scaleNonUniform',
        (matrix, args) => multiply(
          matrix.m,
          scaling(_number(argAt(args, 0), 1), _number(argAt(args, 1), 1), 1),
        ),
        arity: 2,
      );
      both('rotate', (matrix, args) {
        var rotX = _number(argAt(args, 0));
        var rotY = _number(argAt(args, 1));
        var rotZ = _number(argAt(args, 2));
        if (identical(argAt(args, 1), undefined) &&
            identical(argAt(args, 2), undefined)) {
          rotZ = rotX;
          rotX = 0;
          rotY = 0;
        }
        var out = matrix.m;
        if (rotZ != 0) out = multiply(out, rotationAxis(0, 0, 1, rotZ));
        if (rotY != 0) out = multiply(out, rotationAxis(0, 1, 0, rotY));
        if (rotX != 0) out = multiply(out, rotationAxis(1, 0, 0, rotX));
        return out;
      }, arity: 1);
      both(
        'rotateAxisAngle',
        (matrix, args) => multiply(
          matrix.m,
          rotationAxis(
            _number(argAt(args, 0)),
            _number(argAt(args, 1)),
            _number(argAt(args, 2)),
            _number(argAt(args, 3)),
          ),
        ),
        arity: 4,
      );
      both('rotateFromVector', (matrix, args) {
        final x = _number(argAt(args, 0));
        final y = _number(argAt(args, 1));
        if (x == 0 && y == 0) return matrix.m;
        return multiply(
          matrix.m,
          rotationAxis(0, 0, 1, math.atan2(y, x) * 180 / math.pi),
        );
      }, arity: 2);
      both(
        'skewX',
        (matrix, args) => multiply(
          matrix.m,
          identity()..[4] = math.tan(_number(argAt(args, 0)) * math.pi / 180),
        ),
        arity: 1,
      );
      both(
        'skewY',
        (matrix, args) => multiply(
          matrix.m,
          identity()..[1] = math.tan(_number(argAt(args, 0)) * math.pi / 180),
        ),
        arity: 1,
      );
      both('flipX', (matrix, args) => multiply(matrix.m, scaling(-1, 1, 1)));
      both('flipY', (matrix, args) => multiply(matrix.m, scaling(1, -1, 1)));
      vm.method(matrixReadOnlyProto, 'inverse', (thisValue, _) {
        final matrix = _matrix(thisValue);
        final inverse = invert(matrix.m);
        if (inverse == null) {
          return newMatrix(List.filled(16, double.nan), is2D: matrix.is2D);
        }
        return newMatrix(inverse, is2D: matrix.is2D);
      });
      vm.method(matrixProto, 'invertSelf', (thisValue, _) {
        final matrix = _matrix(thisValue);
        final inverse = invert(matrix.m);
        matrix.m = inverse ?? List.filled(16, double.nan);
        if (inverse == null) matrix.is2D = false;
        return matrix;
      });
      vm.method1(matrixProto, 'preMultiplySelf', (thisValue, first) {
        final matrix = _matrix(thisValue);
        final other = first;
        final values = switch (other) {
          final JsDomMatrix value => value.m,
          _ => _fromInit(other) ?? identity(),
        };
        matrix.m = multiply(values, matrix.m);
        return matrix;
      }, arity: 1);
      vm.method1(matrixProto, 'setMatrixValue', (thisValue, first) {
        final matrix = _matrix(thisValue);
        final values = _fromInit(first);
        if (values == null) {
          vm.throwError(
            'SyntaxError',
            "Failed to execute 'setMatrixValue' on 'DOMMatrix': Failed to parse '${vm.toStringValue(first)}'.",
          );
        }
        matrix.m = List.of(values);
        return matrix;
      }, arity: 1);
      vm.method1(matrixReadOnlyProto, 'transformPoint', (thisValue, first) {
        final matrix = _matrix(thisValue);
        final init = first;
        double read(String name, [double fallback = 0]) => switch (init) {
          final JsObject object => _number(vm.getProp(object, name), fallback),
          _ => fallback,
        };
        final x = read('x');
        final y = read('y');
        final z = read('z');
        final w = read('w', 1);
        final m = matrix.m;
        return JsDomPoint(
          pointProto,
          m[0] * x + m[4] * y + m[8] * z + m[12] * w,
          m[1] * x + m[5] * y + m[9] * z + m[13] * w,
          m[2] * x + m[6] * y + m[10] * z + m[14] * w,
          m[3] * x + m[7] * y + m[11] * z + m[15] * w,
        );
      });
      vm.method(
        matrixReadOnlyProto,
        'toFloat64Array',
        (thisValue, _) =>
            _typed('Float64Array', Float64List.fromList(_matrix(thisValue).m)),
      );
      vm.method(
        matrixReadOnlyProto,
        'toFloat32Array',
        (thisValue, _) =>
            _typed('Float32Array', Float32List.fromList(_matrix(thisValue).m)),
      );
      String format(double value) => vm.toStringValue(value);
      vm.method(matrixReadOnlyProto, 'toString', (thisValue, _) {
        final matrix = _matrix(thisValue);
        final m = matrix.m;
        if (m.any((value) => value.isNaN || value.isInfinite)) {
          vm.throwError(
            'InvalidStateError',
            'Failed to execute \'toString\' on \'DOMMatrixReadOnly\': Cannot be serialized with NaN or Infinity values.',
          );
        }
        if (matrix.is2D) {
          return 'matrix(${[m[0], m[1], m[4], m[5], m[12], m[13]].map(format).join(', ')})';
        }
        return 'matrix3d(${m.map(format).join(', ')})';
      });
      vm.method(matrixReadOnlyProto, 'toJSON', (thisValue, _) {
        final matrix = _matrix(thisValue);
        final out = vm.newObject();
        names2D.forEach((name, slot) => out.put(name, matrix.m[slot]));
        for (var column = 1; column <= 4; column++) {
          for (var row = 1; row <= 4; row++) {
            out.put('m$column$row', matrix.m[(column - 1) * 4 + row - 1]);
          }
        }
        out
          ..put('is2D', matrix.is2D)
          ..put('isIdentity', false);
        return out;
      });
    });
  }

  Object? _typed(String constructor, List<num> values) {
    final function = vm.globalObject.lookup(constructor);
    if (function is! JsObject) return undefined;
    final array = vm.construct(function, [values.length]);
    if (array is JsTypedArray) {
      for (var index = 0; index < values.length; index++) {
        array.store(index, values[index]);
      }
    }
    return array;
  }
}
