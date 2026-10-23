import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/canvas/canvas_surface.dart';

/// `createLinearGradient`, `createRadialGradient` and `createConicGradient`.
final class _Gradient extends JsObject {
  _Gradient(super.proto, this.kind, this.values);

  final String kind;
  final List<double> values;
  final List<(double, int)> stops = [];

  @override
  String get className => 'CanvasGradient';

  ui.Shader? shader() {
    if (stops.isEmpty) return null;
    final ordered = [...stops]..sort((a, b) => a.$1.compareTo(b.$1));
    final colors = [for (final stop in ordered) ui.Color(stop.$2)];
    final offsets = [for (final stop in ordered) stop.$1];
    switch (kind) {
      case 'linear':
        return ui.Gradient.linear(
          ui.Offset(values[0], values[1]),
          ui.Offset(values[2], values[3]),
          colors,
          offsets,
        );
      case 'radial':
        return ui.Gradient.radial(
          ui.Offset(values[3], values[4]),
          math.max(values[5], 0.0001),
          colors,
          offsets,
          ui.TileMode.clamp,
          null,
          ui.Offset(values[0], values[1]),
          values[2],
        );
      default:
        final start = values[0];
        return ui.Gradient.sweep(
          ui.Offset(values[1], values[2]),
          colors,
          offsets,
          ui.TileMode.clamp,
          start,
          start + 2 * math.pi,
        );
    }
  }
}

/// Something that builds a path: a context's current path or a `Path2D`.
abstract interface class _PathHolder {
  ui.Path get path;
  set path(ui.Path value);

  /// Whether the path has a current point to draw a line from.
  bool get started;
  set started(bool value);
}

/// `new Path2D()` with the same path methods as the context.
final class _Path2D extends JsObject implements _PathHolder {
  _Path2D(super.proto, this.path, {this.started = false});

  @override
  ui.Path path;

  @override
  bool started;

  @override
  String get className => 'Path2D';
}

final class _State {
  Affine matrix = Affine.identity;
  Object fill = 0xFF000000;
  Object stroke = 0xFF000000;
  double lineWidth = 1;
  double miterLimit = 10;
  double alpha = 1;
  double dashOffset = 0;
  double shadowBlur = 0;
  double shadowOffsetX = 0;
  double shadowOffsetY = 0;
  int shadowColor = 0x00000000;
  String lineCap = 'butt';
  String lineJoin = 'miter';
  String composite = 'source-over';
  String font = '10px sans-serif';
  String textAlign = 'start';
  String textBaseline = 'alphabetic';
  List<double> dash = const [];
  bool smoothing = true;
  final List<(ui.Path, Affine)> clips = [];

  _State copy() => _State()
    ..matrix = matrix
    ..fill = fill
    ..stroke = stroke
    ..lineWidth = lineWidth
    ..miterLimit = miterLimit
    ..alpha = alpha
    ..dashOffset = dashOffset
    ..shadowBlur = shadowBlur
    ..shadowOffsetX = shadowOffsetX
    ..shadowOffsetY = shadowOffsetY
    ..shadowColor = shadowColor
    ..lineCap = lineCap
    ..lineJoin = lineJoin
    ..composite = composite
    ..font = font
    ..textAlign = textAlign
    ..textBaseline = textBaseline
    ..dash = dash
    ..smoothing = smoothing
    ..clips.addAll(clips);
}

/// The context of one canvas.
final class _Context extends JsObject implements _PathHolder {
  _Context(super.proto, this.surface, this.canvasObject);

  final CanvasSurface surface;
  final Object? canvasObject;
  final List<_State> stack = [_State()];

  @override
  ui.Path path = ui.Path();

  @override
  bool started = false;

  _State get state => stack.last;

  @override
  String get className => 'CanvasRenderingContext2D';
}

/// Draws `<canvas>` elements for scripts: the 2D context with paths,
/// transforms, gradients, text and images, recorded per canvas and painted
/// with the page.
final class Canvas2dBackend {
  Canvas2dBackend({
    required this.runtime,
    required this.fonts,
    required this.images,
    required this.requestPaint,
  });

  final ScriptRuntime runtime;
  final FontResolver fonts;
  final ReplacedSizes images;
  final void Function() requestPaint;

  final Map<int, CanvasSurface> _surfaces = {};
  final Map<int, _Context> _contexts = {};
  late final JsObject _contextProto;
  late final JsObject _gradientProto;
  late final JsObject _pathProto;

  Interpreter get _vm => runtime.vm;

  /// The surface of [node], if a script asked for its context.
  CanvasSurface? surfaceOf(int node) => _surfaces[node];

  void dispose() {
    for (final surface in _surfaces.values) {
      surface.dispose();
    }
    _surfaces.clear();
    _contexts.clear();
  }

  // ───────────── installing ─────────────

  void install() {
    runtime.onGetContext = _getContext;
    _gradientProto = JsObject(_vm.objectProto)..hidesFromEnumeration = true;
    _vm.method(_gradientProto, 'addColorStop', (thisValue, args) {
      final gradient = thisValue;
      if (gradient is! _Gradient) return undefined;
      final offset = _vm.toNumber(_arg(args, 0)).toDouble().clamp(0.0, 1.0);
      final color = _parseColor(_vm.toStringValue(_arg(args, 1)));
      if (color != null) gradient.stops.add((offset, color));
      return undefined;
    }, arity: 2);

    _pathProto = JsObject(_vm.objectProto)..hidesFromEnumeration = true;
    _installPathMethods(_pathProto, (thisValue) {
      if (thisValue is _Path2D) return thisValue;
      _vm.throwError('TypeError', 'Illegal invocation');
    });
    _vm.method(_pathProto, 'addPath', (thisValue, args) {
      final target = thisValue;
      final other = _arg(args, 0);
      if (target is _Path2D && other is _Path2D) {
        target.path.addPath(other.path, ui.Offset.zero);
      }
      return undefined;
    });
    _vm.defineConstructor(
      'Path2D',
      _pathProto,
      (_, _) => _vm.throwError('TypeError', "Please use the 'new' operator."),
      (args, target) {
        final first = _arg(args, 0);
        final path = switch (first) {
          final _Path2D other => ui.Path.from(other.path),
          final String data => SvgPathParser.parse(data),
          _ => ui.Path(),
        };
        return _Path2D(
          _vm.prototypeFor(target, _pathProto),
          path,
          started: first is String || first is _Path2D,
        );
      },
    );

    _contextProto = JsObject(_vm.objectProto)..hidesFromEnumeration = true;
    _installContext(_contextProto);
    _vm.defineConstructor(
      'CanvasRenderingContext2D',
      _contextProto,
      (_, _) => _vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => _vm.throwError('TypeError', 'Illegal constructor'),
    );
  }

  Object? _arg(List<Object?> args, int index) =>
      index < args.length ? args[index] : undefined;

  double _number(List<Object?> args, int index, [double fallback = 0]) {
    if (index >= args.length) return fallback;
    final value = _vm.toNumber(args[index]).toDouble();
    return switch (value.isNaN) {
      true => fallback,
      false => value,
    };
  }

  Object? _getContext(int node, String type) {
    if (type != '2d') return null;
    final existing = _contexts[node];
    if (existing != null) return existing;
    final surface = _surfaces.putIfAbsent(node, () => CanvasSurface(node));
    _syncSize(node, surface);
    final context = _Context(_contextProto, surface, runtime.ctx.wrap(node));
    _contexts[node] = context;
    return context;
  }

  /// Keeps the buffer as large as the element's `width` and `height`.
  void _syncSize(int node, CanvasSurface surface) {
    final arena = runtime.arena;
    int attribute(int name, int fallback) =>
        int.tryParse(arena.attribute(node, name) ?? '') ?? fallback;
    surface.resize(attribute(Atoms.width, 300), attribute(Atoms.height, 150));
  }

  // ───────────── helpers ─────────────

  int? _parseColor(String text) {
    final lower = text.trim().toLowerCase();
    if (lower == 'transparent') return 0x00000000;
    return CssColor.parse(lower);
  }

  _Context _self(Object? thisValue) {
    if (thisValue is _Context) {
      _syncSize(thisValue.surface.node, thisValue.surface);
      return thisValue;
    }
    _vm.throwError('TypeError', 'Illegal invocation');
  }

  void _record(_Context context, CanvasOp op) {
    context.surface.add(op);
    requestPaint();
    if (context.surface.wantsFlatten) {
      context.surface.flatten(_stateOps(context));
    }
  }

  /// Steps that bring a fresh canvas to the state the context is in: its
  /// saved levels, their clips and their transforms.
  List<CanvasOp> _stateOps(_Context context) {
    final ops = <CanvasOp>[];
    for (var level = 0; level < context.stack.length; level++) {
      final state = context.stack[level];
      if (level > 0) ops.add((canvas) => canvas.save());
      for (final (path, matrix) in state.clips) {
        final forward = matrix.toMatrix4();
        final back = matrix.inverse()?.toMatrix4();
        ops.add((canvas) {
          canvas.transform(forward);
          canvas.clipPath(path);
          if (back != null) canvas.transform(back);
        });
      }
      final matrix = state.matrix.toMatrix4();
      ops.add((canvas) => canvas.transform(matrix));
    }
    return ops;
  }

  ui.BlendMode _blend(String operation) => switch (operation) {
    'source-in' => ui.BlendMode.srcIn,
    'source-out' => ui.BlendMode.srcOut,
    'source-atop' => ui.BlendMode.srcATop,
    'destination-over' => ui.BlendMode.dstOver,
    'destination-in' => ui.BlendMode.dstIn,
    'destination-out' => ui.BlendMode.dstOut,
    'destination-atop' => ui.BlendMode.dstATop,
    'lighter' => ui.BlendMode.plus,
    'copy' => ui.BlendMode.src,
    'xor' => ui.BlendMode.xor,
    'multiply' => ui.BlendMode.multiply,
    'screen' => ui.BlendMode.screen,
    'overlay' => ui.BlendMode.overlay,
    'darken' => ui.BlendMode.darken,
    'lighten' => ui.BlendMode.lighten,
    'color-dodge' => ui.BlendMode.colorDodge,
    'color-burn' => ui.BlendMode.colorBurn,
    'hard-light' => ui.BlendMode.hardLight,
    'soft-light' => ui.BlendMode.softLight,
    'difference' => ui.BlendMode.difference,
    'exclusion' => ui.BlendMode.exclusion,
    'hue' => ui.BlendMode.hue,
    'saturation' => ui.BlendMode.saturation,
    'color' => ui.BlendMode.color,
    'luminosity' => ui.BlendMode.luminosity,
    _ => ui.BlendMode.srcOver,
  };

  ui.Paint _paintFor(Object style, _State state, {required bool stroke}) {
    final paint = ui.Paint()
      ..isAntiAlias = true
      ..blendMode = _blend(state.composite)
      ..filterQuality = switch (state.smoothing) {
        true => ui.FilterQuality.medium,
        false => ui.FilterQuality.none,
      };
    if (style is int) {
      final alpha = (((style >> 24) & 0xFF) * state.alpha).round();
      paint.color = ui.Color((alpha << 24) | (style & 0x00FFFFFF));
    } else if (style is _Gradient) {
      paint.shader = style.shader();
      paint.color = const ui.Color(0xFFFFFFFF);
      if (state.alpha < 1) {
        paint.colorFilter = ui.ColorFilter.mode(
          ui.Color.fromRGBO(255, 255, 255, state.alpha),
          ui.BlendMode.modulate,
        );
      }
    }
    if (stroke) {
      paint
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = state.lineWidth
        ..strokeMiterLimit = state.miterLimit
        ..strokeCap = switch (state.lineCap) {
          'round' => ui.StrokeCap.round,
          'square' => ui.StrokeCap.square,
          _ => ui.StrokeCap.butt,
        }
        ..strokeJoin = switch (state.lineJoin) {
          'round' => ui.StrokeJoin.round,
          'bevel' => ui.StrokeJoin.bevel,
          _ => ui.StrokeJoin.miter,
        };
    }
    return paint;
  }

  bool _hasShadow(_State state) =>
      (state.shadowColor >> 24) != 0 &&
      (state.shadowBlur > 0 ||
          state.shadowOffsetX != 0 ||
          state.shadowOffsetY != 0);

  /// Runs [draw] once for the shadow, offset and blurred, if one is set,
  /// and then once for the shape itself.
  void _drawWithShadow(
    ui.Canvas canvas,
    _State state,
    void Function(ui.Paint? shadow) draw,
  ) {
    if (_hasShadow(state)) {
      final alpha = (((state.shadowColor >> 24) & 0xFF) * state.alpha).round();
      final shadow = ui.Paint()
        ..isAntiAlias = true
        ..color = ui.Color((alpha << 24) | (state.shadowColor & 0x00FFFFFF))
        ..maskFilter = switch (state.shadowBlur > 0) {
          true => ui.MaskFilter.blur(ui.BlurStyle.normal, state.shadowBlur / 2),
          false => null,
        };
      canvas.save();
      canvas.translate(state.shadowOffsetX, state.shadowOffsetY);
      draw(shadow);
      canvas.restore();
    }
    draw(null);
  }

  // ───────────── paths ─────────────

  void _installPathMethods(
    JsObject proto,
    _PathHolder Function(Object? thisValue) target,
  ) {
    double n(List<Object?> args, int index) => _number(args, index);

    void begin(_PathHolder holder, double x, double y) {
      if (holder.started) return;
      holder.path.moveTo(x, y);
      holder.started = true;
    }

    _vm.method(proto, 'moveTo', (thisValue, args) {
      final holder = target(thisValue);
      holder.path.moveTo(n(args, 0), n(args, 1));
      holder.started = true;
      return undefined;
    }, arity: 2);
    _vm.method(proto, 'lineTo', (thisValue, args) {
      final holder = target(thisValue);
      switch (holder.started) {
        case true:
          holder.path.lineTo(n(args, 0), n(args, 1));
        case false:
          begin(holder, n(args, 0), n(args, 1));
      }
      return undefined;
    }, arity: 2);
    _vm.method(proto, 'closePath', (thisValue, _) {
      target(thisValue).path.close();
      return undefined;
    });
    _vm.method(proto, 'bezierCurveTo', (thisValue, args) {
      final holder = target(thisValue);
      begin(holder, n(args, 0), n(args, 1));
      holder.path.cubicTo(
        n(args, 0),
        n(args, 1),
        n(args, 2),
        n(args, 3),
        n(args, 4),
        n(args, 5),
      );
      return undefined;
    }, arity: 6);
    _vm.method(proto, 'quadraticCurveTo', (thisValue, args) {
      final holder = target(thisValue);
      begin(holder, n(args, 0), n(args, 1));
      holder.path.quadraticBezierTo(
        n(args, 0),
        n(args, 1),
        n(args, 2),
        n(args, 3),
      );
      return undefined;
    }, arity: 4);
    _vm.method(proto, 'rect', (thisValue, args) {
      final holder = target(thisValue);
      holder.path.addRect(
        ui.Rect.fromLTWH(n(args, 0), n(args, 1), n(args, 2), n(args, 3)),
      );
      holder.started = true;
      return undefined;
    }, arity: 4);
    _vm.method(proto, 'roundRect', (thisValue, args) {
      final holder = target(thisValue);
      final radius = switch (_arg(args, 4)) {
        final JsArray list when list.list.isNotEmpty =>
          _vm.toNumber(list.list.first).toDouble(),
        final num value => value.toDouble(),
        _ => 0.0,
      };
      holder.path.addRRect(
        ui.RRect.fromRectAndRadius(
          ui.Rect.fromLTWH(n(args, 0), n(args, 1), n(args, 2), n(args, 3)),
          ui.Radius.circular(radius),
        ),
      );
      holder.started = true;
      return undefined;
    }, arity: 4);
    _vm.method(proto, 'arc', (thisValue, args) {
      final holder = target(thisValue);
      _arc(
        holder,
        n(args, 0),
        n(args, 1),
        n(args, 2),
        n(args, 2),
        0,
        n(args, 3),
        n(args, 4),
        _vm.toBoolean(_arg(args, 5)),
      );
      return undefined;
    }, arity: 5);
    _vm.method(proto, 'ellipse', (thisValue, args) {
      final holder = target(thisValue);
      _arc(
        holder,
        n(args, 0),
        n(args, 1),
        n(args, 2),
        n(args, 3),
        n(args, 4),
        n(args, 5),
        n(args, 6),
        _vm.toBoolean(_arg(args, 7)),
      );
      return undefined;
    }, arity: 7);
    _vm.method(proto, 'arcTo', (thisValue, args) {
      final holder = target(thisValue);
      begin(holder, n(args, 0), n(args, 1));
      holder.path.arcToPoint(
        ui.Offset(n(args, 2), n(args, 3)),
        radius: ui.Radius.circular(n(args, 4)),
      );
      return undefined;
    }, arity: 5);
  }

  /// Adds an arc of an ellipse; the angles run clockwise from the +x axis.
  /// An arc that follows other segments is joined to them with a line.
  void _arc(
    _PathHolder holder,
    double cx,
    double cy,
    double rx,
    double ry,
    double rotation,
    double start,
    double end,
    bool counterClockwise,
  ) {
    var sweep = end - start;
    const full = 2 * math.pi;
    if (!counterClockwise && sweep >= full) {
      sweep = full;
    } else if (counterClockwise && sweep <= -full) {
      sweep = -full;
    } else {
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
    switch (holder.started) {
      case true:
        holder.path.extendWithPath(moved, ui.Offset.zero);
      case false:
        holder.path.addPath(moved, ui.Offset.zero);
    }
    holder.started = true;
  }

  // ───────────── the context ─────────────

  void _installContext(JsObject proto) {
    _installPathMethods(proto, _self);
    _vm.method(proto, 'beginPath', (thisValue, _) {
      final context = _self(thisValue);
      context.path = ui.Path();
      context.started = false;
      return undefined;
    });

    void style(
      String name,
      Object? Function(_State state) read,
      void Function(_State state, Object? value) write,
    ) {
      _vm.accessor(
        proto,
        name,
        (thisValue, _) => read(_self(thisValue).state),
        (thisValue, args) {
          write(_self(thisValue).state, _arg(args, 0));
          return undefined;
        },
      );
    }

    String describeColor(int color) {
      final alpha = (color >> 24) & 0xFF;
      if (alpha == 255) {
        return '#${(color & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
      }
      return 'rgba(${(color >> 16) & 0xFF}, ${(color >> 8) & 0xFF}, ${color & 0xFF}, ${(alpha / 255).toStringAsFixed(3)})';
    }

    Object? readPaint(Object paint) => switch (paint) {
      final int color => describeColor(color),
      _ => paint,
    };
    Object? writePaint(Object? value, Object current) {
      if (value is _Gradient) return value;
      if (value is String) return _parseColor(value) ?? current;
      return current;
    }

    style(
      'fillStyle',
      (s) => readPaint(s.fill),
      (s, v) => s.fill = writePaint(v, s.fill) ?? s.fill,
    );
    style(
      'strokeStyle',
      (s) => readPaint(s.stroke),
      (s, v) => s.stroke = writePaint(v, s.stroke) ?? s.stroke,
    );
    double asNumber(Object? value, double fallback) {
      final number = _vm.toNumber(value).toDouble();
      return number.isNaN ? fallback : number;
    }

    style('lineWidth', (s) => s.lineWidth, (s, v) {
      final width = asNumber(v, s.lineWidth);
      if (width > 0) s.lineWidth = width;
    });
    style(
      'miterLimit',
      (s) => s.miterLimit,
      (s, v) => s.miterLimit = asNumber(v, s.miterLimit),
    );
    style(
      'globalAlpha',
      (s) => s.alpha,
      (s, v) => s.alpha = asNumber(v, s.alpha).clamp(0.0, 1.0),
    );
    style(
      'lineDashOffset',
      (s) => s.dashOffset,
      (s, v) => s.dashOffset = asNumber(v, s.dashOffset),
    );
    style(
      'shadowBlur',
      (s) => s.shadowBlur,
      (s, v) => s.shadowBlur = math.max(0, asNumber(v, s.shadowBlur)),
    );
    style(
      'shadowOffsetX',
      (s) => s.shadowOffsetX,
      (s, v) => s.shadowOffsetX = asNumber(v, s.shadowOffsetX),
    );
    style(
      'shadowOffsetY',
      (s) => s.shadowOffsetY,
      (s, v) => s.shadowOffsetY = asNumber(v, s.shadowOffsetY),
    );
    style('shadowColor', (s) => describeColor(s.shadowColor), (s, v) {
      if (v is String) s.shadowColor = _parseColor(v) ?? s.shadowColor;
    });
    style('lineCap', (s) => s.lineCap, (s, v) {
      final value = _vm.toStringValue(v);
      if (value == 'butt' || value == 'round' || value == 'square') {
        s.lineCap = value;
      }
    });
    style('lineJoin', (s) => s.lineJoin, (s, v) {
      final value = _vm.toStringValue(v);
      if (value == 'miter' || value == 'round' || value == 'bevel') {
        s.lineJoin = value;
      }
    });
    style(
      'globalCompositeOperation',
      (s) => s.composite,
      (s, v) => s.composite = _vm.toStringValue(v),
    );
    style('font', (s) => s.font, (s, v) => s.font = _vm.toStringValue(v));
    style(
      'textAlign',
      (s) => s.textAlign,
      (s, v) => s.textAlign = _vm.toStringValue(v),
    );
    style(
      'textBaseline',
      (s) => s.textBaseline,
      (s, v) => s.textBaseline = _vm.toStringValue(v),
    );
    style(
      'imageSmoothingEnabled',
      (s) => s.smoothing,
      (s, v) => s.smoothing = _vm.toBoolean(v),
    );
    style('direction', (_) => 'ltr', (_, _) {});
    style('imageSmoothingQuality', (_) => 'low', (_, _) {});
    _vm.accessor(
      proto,
      'canvas',
      (thisValue, _) => _self(thisValue).canvasObject,
    );

    _vm.method(proto, 'setLineDash', (thisValue, args) {
      final list = _arg(args, 0);
      if (list is JsArray) {
        final values = [
          for (final item in list.list) _vm.toNumber(item).toDouble(),
        ];
        if (values.any((v) => v < 0 || v.isNaN)) return undefined;
        _self(thisValue).state.dash = switch (values.length.isOdd) {
          true => [...values, ...values],
          false => values,
        };
      }
      return undefined;
    }, arity: 1);
    _vm.method(
      proto,
      'getLineDash',
      (thisValue, _) => _vm.newArray([..._self(thisValue).state.dash]),
    );

    _vm.method(
      proto,
      'createLinearGradient',
      (thisValue, args) => _Gradient(
        _gradientProto,
        'linear',
        [for (var i = 0; i < 4; i++) _number(args, i)],
      ),
      arity: 4,
    );
    _vm.method(
      proto,
      'createRadialGradient',
      (thisValue, args) => _Gradient(
        _gradientProto,
        'radial',
        [for (var i = 0; i < 6; i++) _number(args, i)],
      ),
      arity: 6,
    );
    _vm.method(
      proto,
      'createConicGradient',
      (thisValue, args) => _Gradient(
        _gradientProto,
        'conic',
        [for (var i = 0; i < 3; i++) _number(args, i)],
      ),
      arity: 3,
    );
    _vm.method(proto, 'createPattern', (thisValue, _) => null);

    // Transforms: tracked, and applied to the canvas as they happen.
    void transform(_Context context, Affine step) {
      final state = context.state;
      final next = state.matrix.multiply(step);
      state.matrix = next;
      final m = step.toMatrix4();
      _record(context, (canvas) => canvas.transform(m));
    }

    _vm.method(proto, 'save', (thisValue, _) {
      final context = _self(thisValue);
      context.stack.add(context.state.copy());
      _record(context, (canvas) => canvas.save());
      return undefined;
    });
    _vm.method(proto, 'restore', (thisValue, _) {
      final context = _self(thisValue);
      if (context.stack.length <= 1) return undefined;
      context.stack.removeLast();
      _record(context, (canvas) => canvas.restore());
      return undefined;
    });
    _vm.method(proto, 'translate', (thisValue, args) {
      transform(
        _self(thisValue),
        Affine.translate(_number(args, 0), _number(args, 1)),
      );
      return undefined;
    }, arity: 2);
    _vm.method(proto, 'scale', (thisValue, args) {
      transform(
        _self(thisValue),
        Affine.scale(_number(args, 0, 1), _number(args, 1, 1)),
      );
      return undefined;
    }, arity: 2);
    _vm.method(proto, 'rotate', (thisValue, args) {
      transform(
        _self(thisValue),
        Affine.rotate(_number(args, 0) * 180 / math.pi),
      );
      return undefined;
    }, arity: 1);
    _vm.method(proto, 'transform', (thisValue, args) {
      transform(
        _self(thisValue),
        Affine(
          _number(args, 0, 1),
          _number(args, 1),
          _number(args, 2),
          _number(args, 3, 1),
          _number(args, 4),
          _number(args, 5),
        ),
      );
      return undefined;
    }, arity: 6);
    void setTransform(_Context context, Affine target) {
      final current = context.state.matrix;
      final inverse = current.inverse();
      if (inverse == null) return;
      transform(context, inverse.multiply(target));
    }

    _vm.method(proto, 'setTransform', (thisValue, args) {
      setTransform(
        _self(thisValue),
        Affine(
          _number(args, 0, 1),
          _number(args, 1),
          _number(args, 2),
          _number(args, 3, 1),
          _number(args, 4),
          _number(args, 5),
        ),
      );
      return undefined;
    }, arity: 6);
    _vm.method(proto, 'resetTransform', (thisValue, _) {
      setTransform(_self(thisValue), Affine.identity);
      return undefined;
    });

    // Painting.
    _vm.method(proto, 'fillRect', (thisValue, args) {
      final context = _self(thisValue);
      final state = context.state.copy();
      final rect = ui.Rect.fromLTWH(
        _number(args, 0),
        _number(args, 1),
        _number(args, 2),
        _number(args, 3),
      );
      _record(context, (canvas) {
        _drawWithShadow(canvas, state, (shadow) {
          canvas.drawRect(
            rect,
            shadow ?? _paintFor(state.fill, state, stroke: false),
          );
        });
      });
      return undefined;
    }, arity: 4);
    _vm.method(proto, 'strokeRect', (thisValue, args) {
      final context = _self(thisValue);
      final state = context.state.copy();
      final rect = ui.Rect.fromLTWH(
        _number(args, 0),
        _number(args, 1),
        _number(args, 2),
        _number(args, 3),
      );
      _record(context, (canvas) {
        final paint = _paintFor(state.stroke, state, stroke: true);
        canvas.drawPath(_dashed(ui.Path()..addRect(rect), state), paint);
      });
      return undefined;
    }, arity: 4);
    _vm.method(proto, 'clearRect', (thisValue, args) {
      final context = _self(thisValue);
      final rect = ui.Rect.fromLTWH(
        _number(args, 0),
        _number(args, 1),
        _number(args, 2),
        _number(args, 3),
      );
      final covers =
          context.state.matrix.isIdentity &&
          rect.left <= 0 &&
          rect.top <= 0 &&
          rect.right >= context.surface.bufferWidth &&
          rect.bottom >= context.surface.bufferHeight &&
          context.state.clips.isEmpty;
      if (covers) {
        context.surface.clear(_stateOps(context));
        requestPaint();
        return undefined;
      }
      _record(context, (canvas) {
        canvas.drawRect(rect, ui.Paint()..blendMode = ui.BlendMode.clear);
      });
      return undefined;
    }, arity: 4);

    ui.Path pathFor(_Context context, Object? maybe) => switch (maybe) {
      final _Path2D path2d => path2d.path,
      _ => context.path,
    };
    ui.PathFillType fillType(List<Object?> args) {
      final rule = args.isNotEmpty && args.last is String ? args.last : null;
      return switch (rule == 'evenodd') {
        true => ui.PathFillType.evenOdd,
        false => ui.PathFillType.nonZero,
      };
    }

    _vm.method(proto, 'fill', (thisValue, args) {
      final context = _self(thisValue);
      final state = context.state.copy();
      final path = ui.Path.from(pathFor(context, _arg(args, 0)))
        ..fillType = fillType(args);
      _record(context, (canvas) {
        _drawWithShadow(canvas, state, (shadow) {
          canvas.drawPath(
            path,
            shadow ?? _paintFor(state.fill, state, stroke: false),
          );
        });
      });
      return undefined;
    });
    _vm.method(proto, 'stroke', (thisValue, args) {
      final context = _self(thisValue);
      final state = context.state.copy();
      final path = ui.Path.from(pathFor(context, _arg(args, 0)));
      _record(context, (canvas) {
        _drawWithShadow(canvas, state, (shadow) {
          final paint = shadow ?? _paintFor(state.stroke, state, stroke: true);
          if (shadow != null) {
            paint
              ..style = ui.PaintingStyle.stroke
              ..strokeWidth = state.lineWidth;
          }
          canvas.drawPath(_dashed(path, state), paint);
        });
      });
      return undefined;
    });
    _vm.method(proto, 'clip', (thisValue, args) {
      final context = _self(thisValue);
      final path = ui.Path.from(pathFor(context, _arg(args, 0)))
        ..fillType = fillType(args);
      context.state.clips.add((path, context.state.matrix));
      _record(context, (canvas) => canvas.clipPath(path));
      return undefined;
    });
    _vm.method(proto, 'isPointInPath', (thisValue, args) {
      final context = _self(thisValue);
      final first = _arg(args, 0);
      final path = pathFor(context, first);
      final offset = switch (first is _Path2D) {
        true => 1,
        false => 0,
      };
      return path.contains(
        ui.Offset(_number(args, offset), _number(args, offset + 1)),
      );
    }, arity: 2);

    // Text.
    _vm.method(proto, 'fillText', (thisValue, args) {
      _text(_self(thisValue), args, stroke: false);
      return undefined;
    }, arity: 3);
    _vm.method(proto, 'strokeText', (thisValue, args) {
      _text(_self(thisValue), args, stroke: true);
      return undefined;
    }, arity: 3);
    _vm.method(proto, 'measureText', (thisValue, args) {
      final context = _self(thisValue);
      final paragraph = _paragraph(
        _vm.toStringValue(_arg(args, 0)),
        context.state,
        null,
      );
      final result = _vm.newObject();
      final width = paragraph.longestLine;
      final ascent = paragraph.alphabeticBaseline;
      result.put('width', width);
      result.put('actualBoundingBoxLeft', 0.0);
      result.put('actualBoundingBoxRight', width);
      result.put('actualBoundingBoxAscent', ascent);
      result.put('actualBoundingBoxDescent', paragraph.height - ascent);
      result.put('fontBoundingBoxAscent', ascent);
      result.put('fontBoundingBoxDescent', paragraph.height - ascent);
      paragraph.dispose();
      return result;
    }, arity: 1);

    // Images.
    _vm.method(proto, 'drawImage', _drawImage, arity: 3);
    _vm.method(proto, 'getImageData', (thisValue, args) {
      final result = _vm.newObject();
      result.put('width', _number(args, 2));
      result.put('height', _number(args, 3));
      result.put('data', _vm.newArray());
      return result;
    }, arity: 4);
    _vm.method(proto, 'putImageData', (_, _) => undefined);
    _vm.method(proto, 'createImageData', (_, args) {
      final result = _vm.newObject();
      result.put('width', _number(args, 0));
      result.put('height', _number(args, 1));
      result.put('data', _vm.newArray());
      return result;
    });
  }

  ui.Path _dashed(ui.Path source, _State state) {
    final dash = state.dash;
    if (dash.isEmpty || dash.every((v) => v == 0)) return source;
    final total = dash.fold(0.0, (sum, value) => sum + value);
    final result = ui.Path();
    for (final metric in source.computeMetrics()) {
      var distance = -(state.dashOffset % total);
      var index = 0;
      var guard = 0;
      while (distance < metric.length && guard++ < 20000) {
        final length = dash[index % dash.length];
        if (index.isEven) {
          final from = math.max(0.0, distance);
          final to = math.min(metric.length, distance + length);
          if (to > from) {
            result.addPath(metric.extractPath(from, to), ui.Offset.zero);
          }
        }
        distance += length;
        index++;
      }
    }
    return result;
  }

  // ───────────── text ─────────────

  ui.Paragraph _paragraph(String text, _State state, ui.Paint? paint) {
    final font = _parseFont(state.font);
    final resolved = fonts.resolve(font.family);
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(textDirection: ui.TextDirection.ltr),
          )
          ..pushStyle(
            ui.TextStyle(
              fontSize: font.size,
              fontWeight: TextStyleBuilder.weight(font.weight),
              fontStyle: switch (font.italic) {
                true => ui.FontStyle.italic,
                false => ui.FontStyle.normal,
              },
              fontFamily: resolved.family,
              fontFamilyFallback: resolved.fallbacks,
              foreground: paint,
              color: switch (paint) {
                null => const ui.Color(0xFF000000),
                _ => null,
              },
            ),
          )
          ..addText(text);
    return builder.build()
      ..layout(const ui.ParagraphConstraints(width: 100000));
  }

  ({String family, double size, double weight, bool italic}) _parseFont(
    String font,
  ) {
    var size = 10.0;
    var weight = 400.0;
    var italic = false;
    var family = 'sans-serif';
    final match = RegExp(
      r'''^(.*?)(\d+(?:\.\d+)?)(px|pt|em|rem|%)?(?:/[\d.a-z%]+)?\s+(.+)$''',
    ).firstMatch(font.trim());
    if (match != null) {
      final prefix = (match.group(1) ?? '').toLowerCase();
      final number = double.tryParse(match.group(2) ?? '') ?? 10;
      size = switch (match.group(3)) {
        'pt' => number * 4 / 3,
        'em' || 'rem' => number * 16,
        '%' => number * 16 / 100,
        _ => number,
      };
      family = (match.group(4) ?? family).trim();
      italic = prefix.contains('italic') || prefix.contains('oblique');
      if (prefix.contains('bold')) weight = 700;
      final numeric = RegExp(r'\b([1-9]00)\b').firstMatch(prefix);
      if (numeric != null) weight = double.parse(numeric.group(1) ?? '400');
    }
    return (family: family, size: size, weight: weight, italic: italic);
  }

  void _text(_Context context, List<Object?> args, {required bool stroke}) {
    final text = _vm.toStringValue(_arg(args, 0));
    final x = _number(args, 1);
    final y = _number(args, 2);
    final maxWidth = switch (args.length > 3) {
      true => _number(args, 3, double.infinity),
      false => double.infinity,
    };
    final state = context.state.copy();
    _record(context, (canvas) {
      final style = switch (stroke) {
        true => state.stroke,
        false => state.fill,
      };
      final paint = _paintFor(style, state, stroke: stroke);
      final paragraph = _paragraph(text, state, paint);
      final width = paragraph.longestLine;
      final baseline = paragraph.alphabeticBaseline;
      final left = switch (state.textAlign) {
        'center' => -width / 2,
        'right' || 'end' => -width,
        _ => 0.0,
      };
      final top = switch (state.textBaseline) {
        'top' || 'hanging' => 0.0,
        'middle' => -paragraph.height / 2,
        'bottom' => -paragraph.height,
        _ => -baseline,
      };
      canvas.save();
      canvas.translate(x, y);
      if (width > maxWidth && maxWidth > 0) canvas.scale(maxWidth / width, 1);
      canvas.drawParagraph(paragraph, ui.Offset(left, top));
      canvas.restore();
      paragraph.dispose();
    });
  }

  // ───────────── images ─────────────

  Object? _drawImage(Object? thisValue, List<Object?> args) {
    final context = _self(thisValue);
    final source = _arg(args, 0);
    final node = switch (source) {
      final JsDomNode element => element.id,
      _ => DocumentArena.noNode,
    };
    if (node == DocumentArena.noNode) return undefined;
    final state = context.state.copy();
    final numbers = [for (var i = 1; i < args.length; i++) _number(args, i)];
    ui.Rect? sourceRect;
    ui.Rect target;
    switch (numbers.length) {
      case 8:
        sourceRect = ui.Rect.fromLTWH(
          numbers[0],
          numbers[1],
          numbers[2],
          numbers[3],
        );
        target = ui.Rect.fromLTWH(
          numbers[4],
          numbers[5],
          numbers[6],
          numbers[7],
        );
      case 4:
        target = ui.Rect.fromLTWH(
          numbers[0],
          numbers[1],
          numbers[2],
          numbers[3],
        );
      case 2:
        target = ui.Rect.fromLTWH(numbers[0], numbers[1], 0, 0);
      default:
        return undefined;
    }
    final fixedSize = numbers.length != 2;
    final arena = runtime.arena;
    final isCanvas = arena.atoms.resolve(arena.tagAtom[node]) == 'canvas';
    _record(context, (canvas) {
      final paint = _paintFor(0xFFFFFFFF, state, stroke: false);
      if (isCanvas) {
        final other = _surfaces[node];
        final picture = other?.picture();
        if (other == null || picture == null) return;
        final bounds =
            sourceRect ??
            ui.Rect.fromLTWH(
              0,
              0,
              other.bufferWidth.toDouble(),
              other.bufferHeight.toDouble(),
            );
        final box = switch (fixedSize) {
          true => target,
          false => ui.Rect.fromLTWH(
            target.left,
            target.top,
            bounds.width,
            bounds.height,
          ),
        };
        canvas.save();
        canvas.translate(box.left, box.top);
        canvas.scale(box.width / bounds.width, box.height / bounds.height);
        canvas.translate(-bounds.left, -bounds.top);
        canvas.clipRect(bounds);
        canvas.drawPicture(picture);
        canvas.restore();
        return;
      }
      final vector = images.svgImage(node);
      if (vector != null) {
        final box = switch (fixedSize) {
          true => target,
          false => ui.Rect.fromLTWH(
            target.left,
            target.top,
            vector.width,
            vector.height,
          ),
        };
        vector.paint(canvas, box);
        return;
      }
      final image = images.image(node);
      if (image == null) return;
      final bounds =
          sourceRect ??
          ui.Rect.fromLTWH(
            0,
            0,
            image.width.toDouble(),
            image.height.toDouble(),
          );
      final box = switch (fixedSize) {
        true => target,
        false => ui.Rect.fromLTWH(
          target.left,
          target.top,
          bounds.width,
          bounds.height,
        ),
      };
      canvas.drawImageRect(image, bounds, box, paint);
    });
    return undefined;
  }
}
