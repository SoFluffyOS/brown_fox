import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/canvas/canvas_objects.dart';
import 'package:lumide_html_preview/src/canvas/canvas_offscreen.dart';
import 'package:lumide_html_preview/src/canvas/canvas_path_api.dart';
import 'package:lumide_html_preview/src/canvas/canvas_surface.dart';
import 'package:lumide_html_preview/src/canvas/png_encoder.dart';
import 'package:lumide_html_preview/src/canvas/soft_paint.dart';
import 'package:lumide_html_preview/src/canvas/soft_path.dart';
import 'package:lumide_html_preview/src/canvas/soft_raster.dart';

const Set<String> _compositeOperations = {
  'source-over',
  'source-in',
  'source-out',
  'source-atop',
  'destination-over',
  'destination-in',
  'destination-out',
  'destination-atop',
  'lighter',
  'copy',
  'xor',
  'multiply',
  'screen',
  'overlay',
  'darken',
  'lighten',
  'color-dodge',
  'color-burn',
  'hard-light',
  'soft-light',
  'difference',
  'exclusion',
  'hue',
  'saturation',
  'color',
  'luminosity',
};

/// Draws `<canvas>` elements for scripts: the 2D context with paths,
/// transforms, gradients, patterns, text, images and pixel access, recorded
/// per canvas and painted with the page.
///
/// Painting replays recorded steps on the GPU. Pixel read-back
/// (`getImageData`, `toDataURL`) cannot wait for the GPU, so each step that
/// has one also runs on a CPU copy that is built only when a script reads
/// pixels. That copy covers fills, strokes, clips, gradients, patterns,
/// canvas-to-canvas `drawImage`, `putImageData`, `clearRect` and the
/// Porter-Duff composite operations. Text, shadows, decoded `<img>` sources
/// and the blend-mode composites are painted but not read back.
final class Canvas2dBackend implements OffscreenHost {
  Canvas2dBackend({
    required this.runtime,
    required this.fonts,
    required this.images,
    required this.requestPaint,
  });

  @override
  final ScriptRuntime runtime;
  final FontResolver fonts;
  final ReplacedSizes images;
  final void Function() requestPaint;

  final Map<int, CanvasSurface> _surfaces = {};
  final Map<int, CanvasContext> _contexts = {};
  late final JsObject _contextProto;
  late final JsObject _gradientProto;
  late final JsObject _patternProto;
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
    for (final reference in _offscreen) {
      reference.target?.dispose();
    }
    _offscreen.clear();
  }

  final List<WeakReference<CanvasSurface>> _offscreen = [];

  @override
  void adopt(CanvasSurface surface) {
    _offscreen.removeWhere((reference) => reference.target == null);
    _offscreen.add(WeakReference(surface));
  }

  @override
  CanvasContext newContext(CanvasSurface surface, Object canvasObject) =>
      CanvasContext(_contextProto, surface, canvasObject);

  @override
  Uint8List pixelsOf(CanvasSurface surface) {
    final raster = surface.pixels();
    return raster.read(0, 0, raster.width, raster.height);
  }

  // ───────────── installing ─────────────

  void install() {
    runtime.onGetContext = _getContext;
    runtime.onCanvasDataUrl = _dataUrl;
    runtime.imageBitmaps.reader = _readBitmapSource;
    _gradientProto = JsObject(_vm.objectProto)..hidesFromEnumeration = true;
    _vm.method(_gradientProto, 'addColorStop', (thisValue, args) {
      final gradient = thisValue;
      if (gradient is! CanvasGradient) return undefined;
      final offset = numberOf(_vm, args, 0);
      if (offset < 0 || offset > 1) {
        _vm.throwError(
          'IndexSizeError',
          "Failed to execute 'addColorStop' on 'CanvasGradient': The provided value ($offset) is outside the range (0.0, 1.0).",
        );
      }
      final text = _vm.toStringValue(argOf(args, 1));
      final color = _parseColor(text);
      if (color == null) {
        _vm.throwError(
          'SyntaxError',
          "Failed to execute 'addColorStop' on 'CanvasGradient': The value provided ('$text') could not be parsed as a color.",
        );
      }
      gradient.stops.add((offset, color));
      return undefined;
    }, arity: 2);

    _patternProto = JsObject(_vm.objectProto)..hidesFromEnumeration = true;
    _vm.method(_patternProto, 'setTransform', (thisValue, args) {
      final pattern = thisValue;
      if (pattern is! CanvasPattern) return undefined;
      pattern.transform = _affineFrom(args, 0) ?? Affine.identity;
      return undefined;
    });
    _vm.defineConstructor(
      'CanvasPattern',
      _patternProto,
      (_, _) => _vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => _vm.throwError('TypeError', 'Illegal constructor'),
    );
    _vm.defineConstructor(
      'CanvasGradient',
      _gradientProto,
      (_, _) => _vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => _vm.throwError('TypeError', 'Illegal constructor'),
    );

    _pathProto = JsObject(_vm.objectProto)..hidesFromEnumeration = true;
    installPathMethods(_vm, _pathProto, (thisValue) {
      if (thisValue is Path2dObject) return thisValue;
      _vm.throwError('TypeError', 'Illegal invocation');
    });
    _vm.method(_pathProto, 'addPath', (thisValue, args) {
      final target = thisValue;
      final other = argOf(args, 0);
      if (target is! Path2dObject) return undefined;
      if (other is! Path2dObject) {
        _vm.throwError(
          'TypeError',
          "Failed to execute 'addPath' on 'Path2D': parameter 1 is not of type 'Path2D'.",
        );
      }
      final matrix = affineOf(_vm, argOf(args, 1));
      addPathTo(target.shape, other.shape.path, matrix);
      return undefined;
    }, arity: 1);
    _vm.defineConstructor(
      'Path2D',
      _pathProto,
      (_, _) => _vm.throwError('TypeError', "Please use the 'new' operator."),
      (args, target) {
        final first = argOf(args, 0);
        final path = switch (first) {
          final Path2dObject other => ui.Path.from(other.shape.path),
          final String data => SvgPathParser.parse(data),
          _ => ui.Path(),
        };
        return Path2dObject(
          _vm.prototypeFor(target, _pathProto),
          path,
          started: first is String || first is Path2dObject,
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
    OffscreenCanvasApi(this).install();
  }

  /// The pixels behind a `createImageBitmap` source this backend knows: a
  /// canvas, an offscreen canvas, an `<img>` or a Blob of encoded image
  /// bytes. `null` for anything else.
  Future<ImageBitmapPixels?>? _readBitmapSource(Object? source) {
    switch (source) {
      case final OffscreenCanvasObject offscreen:
        final surface = offscreen.surface;
        return Future.value(
          ImageBitmapPixels(
            surface.bufferWidth,
            surface.bufferHeight,
            pixelsOf(surface),
          ),
        );
      case final JsBlob blob:
        return _decode(blob.bytes);
      case final JsDomNode element:
        final node = element.id;
        final arena = runtime.arena;
        final tag = arena.atoms.resolve(arena.tagAtom[node]);
        if (tag == 'canvas') {
          final surface = _surfaces.putIfAbsent(
            node,
            () => CanvasSurface(node),
          );
          _syncSize(node, surface);
          return Future.value(
            ImageBitmapPixels(
              surface.bufferWidth,
              surface.bufferHeight,
              pixelsOf(surface),
            ),
          );
        }
        final image = _elementImage(node);
        if (image == null) return null;
        return _pixelsOfImage(image);
    }
    return null;
  }

  Future<ImageBitmapPixels?> _pixelsOfImage(ui.Image image) async {
    final data = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (data == null) return null;
    return ImageBitmapPixels(
      image.width,
      image.height,
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  }

  Future<ImageBitmapPixels?> _decode(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final pixels = await _pixelsOfImage(frame.image);
      frame.image.dispose();
      codec.dispose();
      return pixels;
    } on Exception {
      return null;
    }
  }

  Object? _getContext(int node, String type) {
    if (type != '2d') return null;
    final existing = _contexts[node];
    if (existing != null) return existing;
    final surface = _surfaces.putIfAbsent(node, () => CanvasSurface(node));
    _syncSize(node, surface);
    final context = CanvasContext(
      _contextProto,
      surface,
      runtime.ctx.wrap(node),
    );
    _contexts[node] = context;
    return context;
  }

  /// The PNG behind `canvas.toDataURL()`, read from the CPU copy.
  String? _dataUrl(int node, String type) {
    final surface = _surfaces[node];
    final arena = runtime.arena;
    int attribute(int name, int fallback) =>
        int.tryParse(arena.attribute(node, name) ?? '') ?? fallback;
    final width = attribute(Atoms.width, 300);
    final height = attribute(Atoms.height, 150);
    if (width <= 0 || height <= 0) return 'data:,';
    if (surface == null) {
      return pngDataUrl(Uint8List(width * height * 4), width, height);
    }
    _syncSize(node, surface);
    final raster = surface.pixels();
    return pngDataUrl(
      raster.read(0, 0, raster.width, raster.height),
      raster.width,
      raster.height,
    );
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

  double _number(List<Object?> args, int index, [double fallback = 0]) =>
      numberOf(_vm, args, index, fallback);

  /// A `DOMMatrix`, a matrix dictionary or six numbers starting at [from].
  Affine? _affineFrom(List<Object?> args, int from) {
    final first = argOf(args, from);
    final matrix = affineOf(_vm, first);
    if (matrix != null) return matrix;
    if (first is JsObject) {
      double read(String key, double fallback) {
        final value = _vm.getProp(first, key);
        if (identical(value, undefined)) return fallback;
        final number = _vm.toNumber(value).toDouble();
        return switch (number.isNaN) {
          true => fallback,
          false => number,
        };
      }

      return Affine(
        read('a', read('m11', 1)),
        read('b', read('m12', 0)),
        read('c', read('m21', 0)),
        read('d', read('m22', 1)),
        read('e', read('m41', 0)),
        read('f', read('m42', 0)),
      );
    }
    if (args.length - from < 6) return null;
    final values = [for (var i = 0; i < 6; i++) _number(args, from + i)];
    if (values.any((v) => !v.isFinite)) return null;
    return Affine(
      values[0],
      values[1],
      values[2],
      values[3],
      values[4],
      values[5],
    );
  }

  CanvasContext _self(Object? thisValue) {
    if (thisValue is CanvasContext) {
      // An offscreen canvas sizes its own surface; only elements follow
      // their attributes.
      final surface = thisValue.surface;
      if (surface.node != DocumentArena.noNode) {
        _syncSize(surface.node, surface);
      }
      return thisValue;
    }
    _vm.throwError('TypeError', 'Illegal invocation');
  }

  void _record(CanvasContext context, CanvasOp op, [SoftOp? soft]) {
    context.surface.add(op, soft);
    requestPaint();
    if (context.surface.wantsFlatten) {
      context.surface.flatten(_stateOps(context));
    }
  }

  /// Steps that bring a fresh canvas to the state the context is in: its
  /// saved levels, their clips and their transforms.
  List<CanvasStep> _stateOps(CanvasContext context) {
    final steps = <CanvasStep>[];
    for (var level = 0; level < context.stack.length; level++) {
      final state = context.stack[level];
      if (level > 0) {
        steps.add(
          CanvasStep((canvas) => canvas.save(), (raster) => raster.save()),
        );
      }
      for (final (path, matrix) in state.clips) {
        final forward = matrix.toMatrix4();
        final back = matrix.inverse();
        final backList = back?.toMatrix4();
        steps.add(
          CanvasStep(
            (canvas) {
              canvas.transform(forward);
              canvas.clipPath(path);
              if (backList != null) canvas.transform(backList);
            },
            (raster) {
              raster.transform(matrix);
              _softClip(raster, path);
              if (back != null) raster.transform(back);
            },
          ),
        );
      }
      final matrix = state.matrix;
      final list = matrix.toMatrix4();
      steps.add(
        CanvasStep(
          (canvas) => canvas.transform(list),
          (raster) => raster.transform(matrix),
        ),
      );
    }
    return steps;
  }

  void _softClip(SoftRaster raster, ui.Path path) {
    final flat = flattenPath(path, scale: raster.scale);
    raster.clipTo(
      flat.contours,
      evenOdd: path.fillType == ui.PathFillType.evenOdd,
    );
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

  ui.Paint _paintFor(Object style, CanvasState state, {required bool stroke}) {
    final quality = switch (state.smoothing) {
      true => ui.FilterQuality.medium,
      false => ui.FilterQuality.none,
    };
    final paint = ui.Paint()
      ..isAntiAlias = true
      ..blendMode = _blend(state.composite)
      ..filterQuality = quality;
    switch (style) {
      case final int color:
        final alpha = (((color >> 24) & 0xFF) * state.alpha).round();
        paint.color = ui.Color((alpha << 24) | (color & 0x00FFFFFF));
      case final CanvasGradient gradient:
        paint.shader = gradient.shader();
        paint.color = const ui.Color(0xFFFFFFFF);
        _fade(paint, state);
      case final CanvasPattern pattern:
        paint.shader = pattern.shader(quality);
        paint.color = const ui.Color(0xFFFFFFFF);
        _fade(paint, state);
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

  void _fade(ui.Paint paint, CanvasState state) {
    if (state.alpha >= 1) return;
    paint.colorFilter = ui.ColorFilter.mode(
      ui.Color.fromRGBO(255, 255, 255, state.alpha),
      ui.BlendMode.modulate,
    );
  }

  SoftPaint? _softPaint(Object style) => switch (style) {
    final int color => SoftSolid(color),
    final CanvasGradient gradient => gradient.soft(),
    final CanvasPattern pattern => pattern.soft(),
    _ => null,
  };

  /// The CPU twin of filling [path] with the fill style of [state].
  SoftOp _softFill(ui.Path path, CanvasState state) => (raster) {
    final paint = _softPaint(state.fill);
    if (paint == null) return;
    raster.fill(
      flattenPath(path, scale: raster.scale).contours,
      paint: paint,
      evenOdd: path.fillType == ui.PathFillType.evenOdd,
      alpha: state.alpha,
      composite: state.composite,
    );
  };

  /// The CPU twin of stroking [path] with the stroke style of [state].
  SoftOp _softStroke(ui.Path path, CanvasState state) => (raster) {
    final paint = _softPaint(state.stroke);
    if (paint == null) return;
    raster.fill(
      _outline(path, state, raster.scale),
      paint: paint,
      evenOdd: false,
      alpha: state.alpha,
      composite: state.composite,
    );
  };

  List<Float64List> _outline(ui.Path path, CanvasState state, double scale) =>
      strokeOutline(
        flattenPath(_dashed(path, state), scale: scale),
        width: state.lineWidth,
        cap: state.lineCap,
        join: state.lineJoin,
        miterLimit: state.miterLimit,
        scale: scale,
      );

  Float64List _rectPolygon(ui.Rect rect) => Float64List.fromList([
    rect.left,
    rect.top,
    rect.right,
    rect.top,
    rect.right,
    rect.bottom,
    rect.left,
    rect.bottom,
  ]);

  bool _hasShadow(CanvasState state) =>
      (state.shadowColor >> 24) != 0 &&
      (state.shadowBlur > 0 ||
          state.shadowOffsetX != 0 ||
          state.shadowOffsetY != 0);

  /// Runs [draw] once for the shadow, offset and blurred, if one is set,
  /// and then once for the shape itself.
  void _drawWithShadow(
    ui.Canvas canvas,
    CanvasState state,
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

  // ───────────── the context ─────────────

  void _installContext(JsObject proto) {
    installPathMethods(_vm, proto, _self);
    _vm.method(proto, 'beginPath', (thisValue, _) {
      _self(thisValue).shape.reset();
      return undefined;
    });

    void style(
      String name,
      Object? Function(CanvasState state) read,
      void Function(CanvasState state, Object? value) write,
    ) {
      _vm.accessor(
        proto,
        name,
        (thisValue, _) => read(_self(thisValue).state),
        (thisValue, args) {
          write(_self(thisValue).state, argOf(args, 0));
          return undefined;
        },
      );
    }

    String describeColor(int color) {
      final alpha = (color >> 24) & 0xFF;
      if (alpha == 255) {
        return '#${(color & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
      }
      final short = (alpha / 255 * 100).round() / 100;
      final exact = (short * 255).round() == alpha;
      final text = switch (exact) {
        true => '$short',
        false => (alpha / 255).toStringAsFixed(3),
      };
      return 'rgba(${(color >> 16) & 0xFF}, ${(color >> 8) & 0xFF}, ${color & 0xFF}, $text)';
    }

    Object? readPaint(Object paint) => switch (paint) {
      final int color => describeColor(color),
      _ => paint,
    };
    Object writePaint(Object? value, Object current) {
      if (value is CanvasGradient) return value;
      if (value is CanvasPattern) return value;
      if (value is String) return _parseColor(value) ?? current;
      return current;
    }

    style(
      'fillStyle',
      (s) => readPaint(s.fill),
      (s, v) => s.fill = writePaint(v, s.fill),
    );
    style(
      'strokeStyle',
      (s) => readPaint(s.stroke),
      (s, v) => s.stroke = writePaint(v, s.stroke),
    );
    double asNumber(Object? value, double fallback) {
      final number = _vm.toNumber(value).toDouble();
      return switch (number.isFinite) {
        true => number,
        false => fallback,
      };
    }

    style('lineWidth', (s) => s.lineWidth, (s, v) {
      final width = asNumber(v, s.lineWidth);
      if (width > 0) s.lineWidth = width;
    });
    style('miterLimit', (s) => s.miterLimit, (s, v) {
      final limit = asNumber(v, s.miterLimit);
      if (limit > 0) s.miterLimit = limit;
    });
    style('globalAlpha', (s) => s.alpha, (s, v) {
      final alpha = _vm.toNumber(v).toDouble();
      if (alpha.isNaN || alpha < 0 || alpha > 1) return;
      s.alpha = alpha;
    });
    style(
      'lineDashOffset',
      (s) => s.dashOffset,
      (s, v) => s.dashOffset = asNumber(v, s.dashOffset),
    );
    style(
      'shadowBlur',
      (s) => s.shadowBlur,
      (s, v) {
        final blur = asNumber(v, s.shadowBlur);
        if (blur >= 0) s.shadowBlur = blur;
      },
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
    style('globalCompositeOperation', (s) => s.composite, (s, v) {
      final value = _vm.toStringValue(v);
      if (_compositeOperations.contains(value)) s.composite = value;
    });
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
    style('imageSmoothingQuality', (s) => s.smoothingQuality, (s, v) {
      final value = _vm.toStringValue(v);
      if (value == 'low' || value == 'medium' || value == 'high') {
        s.smoothingQuality = value;
      }
    });
    style('direction', (_) => 'ltr', (_, _) {});
    _vm.accessor(
      proto,
      'canvas',
      (thisValue, _) => _self(thisValue).canvasObject,
    );

    _vm.method(proto, 'setLineDash', (thisValue, args) {
      final list = argOf(args, 0);
      if (list is JsArray) {
        final values = [
          for (final item in list.list) _vm.toNumber(item).toDouble(),
        ];
        if (values.any((v) => v < 0 || !v.isFinite)) return undefined;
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

    _installPaints(proto);
    _installTransforms(proto);
    _installPainting(proto);
    _installText(proto);
    _installPixels(proto);
  }

  void _installPaints(JsObject proto) {
    _vm.method(
      proto,
      'createLinearGradient',
      (thisValue, args) => CanvasGradient(_gradientProto, 'linear', [
        for (var i = 0; i < 4; i++) _number(args, i),
      ]),
      arity: 4,
    );
    _vm.method(
      proto,
      'createRadialGradient',
      (thisValue, args) => CanvasGradient(_gradientProto, 'radial', [
        for (var i = 0; i < 6; i++) _number(args, i),
      ]),
      arity: 6,
    );
    _vm.method(
      proto,
      'createConicGradient',
      (thisValue, args) => CanvasGradient(_gradientProto, 'conic', [
        for (var i = 0; i < 3; i++) _number(args, i),
      ]),
      arity: 3,
    );
    _vm.method(proto, 'createPattern', (thisValue, args) {
      _self(thisValue);
      final source = argOf(args, 0);
      final repetition = switch (argOf(args, 1)) {
        final String value => value,
        _ => 'repeat',
      };
      const modes = {'repeat', 'repeat-x', 'repeat-y', 'no-repeat'};
      if (!modes.contains(repetition)) {
        _vm.throwError(
          'SyntaxError',
          "Failed to execute 'createPattern' on 'CanvasRenderingContext2D': The provided type ('$repetition') is not recognized.",
        );
      }
      final node = switch (source) {
        final JsDomNode element => element.id,
        _ => DocumentArena.noNode,
      };
      if (node == DocumentArena.noNode) {
        _vm.throwError(
          'TypeError',
          "Failed to execute 'createPattern' on 'CanvasRenderingContext2D': The provided value is not of type 'CanvasImageSource'.",
        );
      }
      return _pattern(node, repetition);
    }, arity: 2);
  }

  CanvasPattern? _pattern(int node, String repetition) {
    final repeatX = repetition == 'repeat' || repetition == 'repeat-x';
    final repeatY = repetition == 'repeat' || repetition == 'repeat-y';
    final arena = runtime.arena;
    final isCanvas = arena.atoms.resolve(arena.tagAtom[node]) == 'canvas';
    if (isCanvas) {
      final other = _surfaces[node];
      final picture = other?.picture();
      if (other == null || picture == null) return null;
      final width = math.max(other.bufferWidth, 1);
      final height = math.max(other.bufferHeight, 1);
      final raster = other.pixels();
      return CanvasPattern(
        _patternProto,
        image: picture.toImageSync(width, height),
        pixels: Uint8List.fromList(raster.pixels),
        pixelWidth: raster.width,
        pixelHeight: raster.height,
        repeatX: repeatX,
        repeatY: repeatY,
      );
    }
    final image = _elementImage(node);
    if (image == null) return null;
    return CanvasPattern(
      _patternProto,
      image: image,
      pixels: null,
      pixelWidth: image.width,
      pixelHeight: image.height,
      repeatX: repeatX,
      repeatY: repeatY,
    );
  }

  /// A GPU image of an `<img>`: its bitmap, or its vector drawing rendered
  /// once.
  ui.Image? _elementImage(int node) {
    final vector = images.svgImage(node);
    if (vector == null) return images.image(node);
    final width = math.max(vector.width.ceil(), 1);
    final height = math.max(vector.height.ceil(), 1);
    final recorder = ui.PictureRecorder();
    vector.paint(
      ui.Canvas(recorder),
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(width, height);
    picture.dispose();
    return image;
  }

  void _installTransforms(JsObject proto) {
    // Tracked, and applied to the canvas as they happen.
    void transform(CanvasContext context, Affine step) {
      final state = context.state;
      state.matrix = state.matrix.multiply(step);
      final m = step.toMatrix4();
      _record(
        context,
        (canvas) => canvas.transform(m),
        (raster) => raster.transform(step),
      );
    }

    void setTransform(CanvasContext context, Affine target) {
      final inverse = context.state.matrix.inverse();
      if (inverse == null) return;
      transform(context, inverse.multiply(target));
    }

    _vm.method(proto, 'save', (thisValue, _) {
      final context = _self(thisValue);
      context.stack.add(context.state.copy());
      _record(context, (canvas) => canvas.save(), (raster) => raster.save());
      return undefined;
    });
    _vm.method(proto, 'restore', (thisValue, _) {
      final context = _self(thisValue);
      if (context.stack.length <= 1) return undefined;
      context.stack.removeLast();
      _record(
        context,
        (canvas) => canvas.restore(),
        (raster) => raster.restore(),
      );
      return undefined;
    });
    _vm.method(proto, 'reset', (thisValue, _) {
      final context = _self(thisValue);
      context.stack
        ..clear()
        ..add(CanvasState());
      context.shape.reset();
      context.surface.clear(const []);
      requestPaint();
      return undefined;
    });
    _vm.method(proto, 'translate', (thisValue, args) {
      if (!_finite(args, 2)) return undefined;
      transform(
        _self(thisValue),
        Affine.translate(_number(args, 0), _number(args, 1)),
      );
      return undefined;
    }, arity: 2);
    _vm.method(proto, 'scale', (thisValue, args) {
      if (!_finite(args, 2)) return undefined;
      transform(
        _self(thisValue),
        Affine.scale(_number(args, 0, 1), _number(args, 1, 1)),
      );
      return undefined;
    }, arity: 2);
    _vm.method(proto, 'rotate', (thisValue, args) {
      if (!_finite(args, 1)) return undefined;
      transform(
        _self(thisValue),
        Affine.rotate(_number(args, 0) * 180 / math.pi),
      );
      return undefined;
    }, arity: 1);
    _vm.method(proto, 'transform', (thisValue, args) {
      final step = _affineFrom(args, 0);
      if (step == null) return undefined;
      transform(_self(thisValue), step);
      return undefined;
    }, arity: 6);
    _vm.method(proto, 'setTransform', (thisValue, args) {
      final target = _affineFrom(args, 0);
      if (target == null) return undefined;
      setTransform(_self(thisValue), target);
      return undefined;
    }, arity: 6);
    _vm.method(proto, 'resetTransform', (thisValue, _) {
      setTransform(_self(thisValue), Affine.identity);
      return undefined;
    });
    _vm.method(
      proto,
      'getTransform',
      (thisValue, _) => domMatrixOf(_vm, _self(thisValue).state.matrix),
    );
  }

  /// Whether arguments [start] up to [end] are finite numbers.
  bool _finite(List<Object?> args, int end, {int start = 0}) {
    for (var i = start; i < end; i++) {
      if (!_vm.toNumber(argOf(args, i)).toDouble().isFinite) return false;
    }
    return true;
  }

  ui.Path _pathFor(CanvasContext context, Object? maybe) => switch (maybe) {
    final Path2dObject path2d => path2d.shape.path,
    _ => context.shape.path,
  };

  ui.PathFillType _fillType(List<Object?> args) {
    final rule = switch (args.lastOrNull) {
      final String name => name,
      _ => null,
    };
    return switch (rule == 'evenodd') {
      true => ui.PathFillType.evenOdd,
      false => ui.PathFillType.nonZero,
    };
  }

  void _installPainting(JsObject proto) {
    _vm.method(proto, 'drawImage', _drawImage, arity: 3);
    _vm.method(proto, 'fillRect', (thisValue, args) {
      if (!_finite(args, 4)) return undefined;
      final context = _self(thisValue);
      final state = context.state.copy();
      final rect = ui.Rect.fromLTWH(
        _number(args, 0),
        _number(args, 1),
        _number(args, 2),
        _number(args, 3),
      );
      _record(
        context,
        (canvas) {
          _drawWithShadow(canvas, state, (shadow) {
            canvas.drawRect(
              rect,
              shadow ?? _paintFor(state.fill, state, stroke: false),
            );
          });
        },
        (raster) {
          final paint = _softPaint(state.fill);
          if (paint == null) return;
          raster.fill(
            [_rectPolygon(rect)],
            paint: paint,
            evenOdd: false,
            alpha: state.alpha,
            composite: state.composite,
          );
        },
      );
      return undefined;
    }, arity: 4);
    _vm.method(proto, 'strokeRect', (thisValue, args) {
      if (!_finite(args, 4)) return undefined;
      final context = _self(thisValue);
      final state = context.state.copy();
      final path = ui.Path()
        ..addRect(
          ui.Rect.fromLTWH(
            _number(args, 0),
            _number(args, 1),
            _number(args, 2),
            _number(args, 3),
          ),
        );
      _record(context, (canvas) {
        final paint = _paintFor(state.stroke, state, stroke: true);
        canvas.drawPath(_dashed(path, state), paint);
      }, _softStroke(path, state));
      return undefined;
    }, arity: 4);
    _vm.method(proto, 'clearRect', (thisValue, args) {
      if (!_finite(args, 4)) return undefined;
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
      _record(
        context,
        (canvas) {
          canvas.drawRect(rect, ui.Paint()..blendMode = ui.BlendMode.clear);
        },
        (raster) => raster.erase([_rectPolygon(rect)]),
      );
      return undefined;
    }, arity: 4);

    _vm.method(proto, 'fill', (thisValue, args) {
      final context = _self(thisValue);
      final state = context.state.copy();
      final path = ui.Path.from(_pathFor(context, argOf(args, 0)))
        ..fillType = _fillType(args);
      _record(context, (canvas) {
        _drawWithShadow(canvas, state, (shadow) {
          canvas.drawPath(
            path,
            shadow ?? _paintFor(state.fill, state, stroke: false),
          );
        });
      }, _softFill(path, state));
      return undefined;
    });
    _vm.method(proto, 'stroke', (thisValue, args) {
      final context = _self(thisValue);
      final state = context.state.copy();
      final path = ui.Path.from(_pathFor(context, argOf(args, 0)));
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
      }, _softStroke(path, state));
      return undefined;
    });
    _vm.method(proto, 'clip', (thisValue, args) {
      final context = _self(thisValue);
      final path = ui.Path.from(_pathFor(context, argOf(args, 0)))
        ..fillType = _fillType(args);
      context.state.clips.add((path, context.state.matrix));
      _record(
        context,
        (canvas) => canvas.clipPath(path),
        (raster) => _softClip(raster, path),
      );
      return undefined;
    });
    _vm.method(proto, 'isPointInPath', (thisValue, args) {
      final context = _self(thisValue);
      final first = argOf(args, 0);
      final offset = switch (first is Path2dObject) {
        true => 1,
        false => 0,
      };
      final point = _userPoint(context, args, offset);
      if (point == null) return false;
      final path = ui.Path.from(_pathFor(context, first))
        ..fillType = _fillType(args);
      return path.contains(point);
    }, arity: 2);
    _vm.method(proto, 'isPointInStroke', (thisValue, args) {
      final context = _self(thisValue);
      final first = argOf(args, 0);
      final offset = switch (first is Path2dObject) {
        true => 1,
        false => 0,
      };
      final point = _userPoint(context, args, offset);
      if (point == null) return false;
      final state = context.state;
      final matrix = state.matrix;
      final scale = math.sqrt(
        (matrix.a * matrix.d - matrix.b * matrix.c).abs(),
      );
      final outline = _outline(_pathFor(context, first), state, scale);
      return polygonsContain(outline, point.dx, point.dy, evenOdd: false);
    }, arity: 2);
  }

  /// The point at [offset] in [args] in user space: points are given in
  /// canvas pixels, the path in the space it was built in.
  ui.Offset? _userPoint(CanvasContext context, List<Object?> args, int offset) {
    final x = _number(args, offset);
    final y = _number(args, offset + 1);
    if (!x.isFinite || !y.isFinite) return null;
    final inverse = context.state.matrix.inverse();
    if (inverse == null) return null;
    final (ux, uy) = inverse.apply(x, y);
    return ui.Offset(ux, uy);
  }

  // ───────────── pixels ─────────────

  void _installPixels(JsObject proto) {
    _vm.method(proto, 'createImageData', (thisValue, args) {
      _self(thisValue);
      final first = argOf(args, 0);
      if (first is ImageDataObject) {
        return runtime.imageData.blank(first.width, first.height);
      }
      final width = _number(args, 0).abs().truncate();
      final height = _number(args, 1).abs().truncate();
      if (width == 0 || height == 0) {
        _vm.throwError(
          'IndexSizeError',
          "Failed to execute 'createImageData' on 'CanvasRenderingContext2D': The source width or height is zero.",
        );
      }
      return runtime.imageData.blank(width, height);
    }, arity: 2);
    _vm.method(proto, 'getImageData', (thisValue, args) {
      final context = _self(thisValue);
      var x = _number(args, 0);
      var y = _number(args, 1);
      var w = _number(args, 2);
      var h = _number(args, 3);
      if (![x, y, w, h].every((v) => v.isFinite)) {
        _vm.throwError(
          'TypeError',
          "Failed to execute 'getImageData' on 'CanvasRenderingContext2D': The provided double value is non-finite.",
        );
      }
      if (w == 0 || h == 0) {
        _vm.throwError(
          'IndexSizeError',
          "Failed to execute 'getImageData' on 'CanvasRenderingContext2D': The source width or height is 0.",
        );
      }
      if (w < 0) {
        x += w;
        w = -w;
      }
      if (h < 0) {
        y += h;
        h = -h;
      }
      final raster = context.surface.pixels();
      final width = w.truncate();
      final height = h.truncate();
      return runtime.imageData.fromBytes(
        raster.read(x.floor(), y.floor(), width, height),
        width,
        height,
      );
    }, arity: 4);
    _vm.method(proto, 'putImageData', (thisValue, args) {
      final context = _self(thisValue);
      final image = argOf(args, 0);
      if (image is! ImageDataObject) {
        _vm.throwError(
          'TypeError',
          "Failed to execute 'putImageData' on 'CanvasRenderingContext2D': parameter 1 is not of type 'ImageData'.",
        );
      }
      if (!_finite(args, 3, start: 1)) return undefined;
      _putImageData(context, image, args);
      return undefined;
    }, arity: 3);
  }

  void _putImageData(
    CanvasContext context,
    ImageDataObject image,
    List<Object?> args,
  ) {
    final dx = _number(args, 1).truncate();
    final dy = _number(args, 2).truncate();
    var sx = 0;
    var sy = 0;
    var sw = image.width;
    var sh = image.height;
    if (args.length >= 7) {
      sx = _number(args, 3).truncate();
      sy = _number(args, 4).truncate();
      sw = _number(args, 5).truncate();
      sh = _number(args, 6).truncate();
      if (sw < 0) {
        sx += sw;
        sw = -sw;
      }
      if (sh < 0) {
        sy += sh;
        sh = -sh;
      }
    }
    final left = math.max(sx, 0);
    final top = math.max(sy, 0);
    final right = math.min(sx + sw, image.width);
    final bottom = math.min(sy + sh, image.height);
    if (right <= left || bottom <= top) return;
    final width = right - left;
    final height = bottom - top;
    final straight = Uint8List.fromList(image.bytes);
    final sourceWidth = image.width;
    final sourceHeight = image.height;
    final premultiplied = Uint8List(width * height * 4);
    for (var row = 0; row < height; row++) {
      for (var column = 0; column < width; column++) {
        final from = ((top + row) * sourceWidth + left + column) * 4;
        final to = (row * width + column) * 4;
        final alpha = straight[from + 3];
        premultiplied[to] = (straight[from] * alpha + 127) ~/ 255;
        premultiplied[to + 1] = (straight[from + 1] * alpha + 127) ~/ 255;
        premultiplied[to + 2] = (straight[from + 2] * alpha + 127) ~/ 255;
        premultiplied[to + 3] = alpha;
      }
    }
    final surface = context.surface;
    final inverse = context.state.matrix.inverse();
    final target = ui.Rect.fromLTWH(
      (dx + left).toDouble(),
      (dy + top).toDouble(),
      width.toDouble(),
      height.toDouble(),
    );
    final source = ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
    ui.Image? decoded;
    surface.imageLoading(true);
    ui.decodeImageFromPixels(
      premultiplied,
      width,
      height,
      ui.PixelFormat.rgba8888,
      (result) {
        surface.imageLoading(false);
        decoded = result;
        surface.invalidate();
        requestPaint();
      },
    );
    _record(
      context,
      (canvas) {
        final ready = decoded;
        if (ready == null || inverse == null) return;
        canvas.save();
        canvas.transform(inverse.toMatrix4());
        canvas.drawImageRect(
          ready,
          source,
          target,
          ui.Paint()
            ..blendMode = ui.BlendMode.src
            ..filterQuality = ui.FilterQuality.none,
        );
        canvas.restore();
      },
      (raster) {
        raster.put(
          straight,
          sourceWidth,
          sourceHeight,
          dx,
          dy,
          dirtyX: left,
          dirtyY: top,
          dirtyWidth: width,
          dirtyHeight: height,
        );
      },
    );
  }

  ui.Path _dashed(ui.Path source, CanvasState state) {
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

  void _installText(JsObject proto) {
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
      final state = context.state;
      final paragraph = _paragraph(
        _vm.toStringValue(argOf(args, 0)),
        state,
        null,
      );
      final width = paragraph.longestLine;
      final ascent = paragraph.alphabeticBaseline;
      final height = paragraph.height;
      final descent = height - ascent;
      final left = _alignOffset(state.textAlign, width);
      final top = _baselineTop(state.textBaseline, ascent, height);
      final shift = top + ascent;
      final result = _vm.newObject();
      result.put('width', width);
      result.put('actualBoundingBoxLeft', -left);
      result.put('actualBoundingBoxRight', width + left);
      result.put('actualBoundingBoxAscent', ascent - shift);
      result.put('actualBoundingBoxDescent', descent + shift);
      result.put('fontBoundingBoxAscent', ascent - shift);
      result.put('fontBoundingBoxDescent', descent + shift);
      result.put('emHeightAscent', ascent - shift);
      result.put('emHeightDescent', descent + shift);
      result.put('hangingBaseline', ascent * 0.8 - shift);
      result.put('alphabeticBaseline', -shift);
      result.put('ideographicBaseline', -descent - shift);
      paragraph.dispose();
      return result;
    }, arity: 1);
  }

  /// Where the text starts, left of the anchor, for [align].
  double _alignOffset(String align, double width) => switch (align) {
    'center' => -width / 2,
    'right' || 'end' => -width,
    _ => 0.0,
  };

  /// Where the top of the text box sits, below the anchor, for [baseline].
  double _baselineTop(String baseline, double ascent, double height) =>
      switch (baseline) {
        'top' || 'hanging' => 0.0,
        'middle' => -height / 2,
        'bottom' => -height,
        _ => -ascent,
      };

  ui.Paragraph _paragraph(String text, CanvasState state, ui.Paint? paint) {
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

  void _text(
    CanvasContext context,
    List<Object?> args, {
    required bool stroke,
  }) {
    final text = _vm.toStringValue(argOf(args, 0));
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
      final left = _alignOffset(state.textAlign, width);
      final top = _baselineTop(
        state.textBaseline,
        paragraph.alphabeticBaseline,
        paragraph.height,
      );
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
    final source = argOf(args, 0);
    var node = DocumentArena.noNode;
    CanvasSurface? offscreenSurface;
    ImageBitmapObject? bitmap;
    switch (source) {
      case final JsDomNode element:
        node = element.id;
      case final OffscreenCanvasObject offscreen:
        offscreenSurface = offscreen.surface;
      case final ImageBitmapObject found:
        bitmap = found;
        if (found.closed) {
          _vm.throwDomError(
            'InvalidStateError',
            "Failed to execute 'drawImage' on 'CanvasRenderingContext2D': The image source is detached.",
          );
        }
      default:
        return undefined;
    }
    if (node == DocumentArena.noNode &&
        offscreenSurface == null &&
        bitmap == null) {
      return undefined;
    }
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
    final isCanvas =
        offscreenSurface != null ||
        (node != DocumentArena.noNode &&
            arena.atoms.resolve(arena.tagAtom[node]) == 'canvas');
    CanvasSurface? canvasSource() => offscreenSurface ?? _surfaces[node];

    ui.Rect boxFor(ui.Rect bounds) => switch (fixedSize) {
      true => target,
      false => ui.Rect.fromLTWH(
        target.left,
        target.top,
        bounds.width,
        bounds.height,
      ),
    };

    SoftOp softFromPixels(
      Uint8List Function() premultiplied,
      int pixelWidth,
      int pixelHeight,
    ) => (raster) {
      final bounds =
          sourceRect ??
          ui.Rect.fromLTWH(0, 0, pixelWidth.toDouble(), pixelHeight.toDouble());
      final box = boxFor(bounds);
      if (bounds.width <= 0 || bounds.height <= 0) return;
      final shader = softPattern(
        premultiplied(),
        pixelWidth,
        pixelHeight,
        repeatX: false,
        repeatY: false,
        transform: Affine.translate(box.left, box.top)
            .multiply(
              Affine.scale(
                box.width / bounds.width,
                box.height / bounds.height,
              ),
            )
            .multiply(Affine.translate(-bounds.left, -bounds.top)),
      );
      raster.fill(
        [
          _rectPolygon(
            ui.Rect.fromLTWH(box.left, box.top, box.width, box.height),
          ),
        ],
        paint: shader,
        evenOdd: false,
        alpha: state.alpha,
        composite: state.composite,
      );
    };

    SoftOp? soft;
    if (bitmap != null) {
      final straight = bitmap.rgba;
      if (straight != null) {
        final premultiplied = _premultiply(straight);
        soft = softFromPixels(
          () => premultiplied,
          bitmap.width,
          bitmap.height,
        );
      }
    } else if (isCanvas) {
      soft = (raster) {
        final other = canvasSource();
        if (other == null) return;
        final copy = switch (identical(other, context.surface)) {
          true => Uint8List.fromList(other.pixels().pixels),
          false => other.pixels().pixels,
        };
        softFromPixels(() => copy, other.bufferWidth, other.bufferHeight)(
          raster,
        );
      };
    }
    ui.Image? decodedBitmap;
    if (bitmap != null) {
      final straight = bitmap.rgba;
      final surface = context.surface;
      if (straight != null) {
        surface.imageLoading(true);
        ui.decodeImageFromPixels(
          _premultiply(straight),
          bitmap.width,
          bitmap.height,
          ui.PixelFormat.rgba8888,
          (result) {
            surface.imageLoading(false);
            decodedBitmap = result;
            surface.invalidate();
            requestPaint();
          },
        );
      }
    }
    final bitmapWidth = bitmap?.width ?? 0;
    final bitmapHeight = bitmap?.height ?? 0;
    _record(context, (canvas) {
      final paint = _paintFor(0xFFFFFFFF, state, stroke: false);
      if (bitmap != null) {
        final ready = decodedBitmap;
        if (ready == null) return;
        final bounds =
            sourceRect ??
            ui.Rect.fromLTWH(
              0,
              0,
              bitmapWidth.toDouble(),
              bitmapHeight.toDouble(),
            );
        canvas.drawImageRect(ready, bounds, boxFor(bounds), paint);
        return;
      }
      if (isCanvas) {
        final other = canvasSource();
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
        final box = boxFor(bounds);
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
        vector.paint(
          canvas,
          switch (fixedSize) {
            true => target,
            false => ui.Rect.fromLTWH(
              target.left,
              target.top,
              vector.width,
              vector.height,
            ),
          },
        );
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
      canvas.drawImageRect(image, bounds, boxFor(bounds), paint);
    }, soft);
    return undefined;
  }

  /// Premultiplies straight RGBA bytes.
  Uint8List _premultiply(Uint8List straight) {
    final out = Uint8List(straight.length);
    for (var at = 0; at + 3 < straight.length; at += 4) {
      final alpha = straight[at + 3];
      out[at] = (straight[at] * alpha + 127) ~/ 255;
      out[at + 1] = (straight[at + 1] * alpha + 127) ~/ 255;
      out[at + 2] = (straight[at + 2] * alpha + 127) ~/ 255;
      out[at + 3] = alpha;
    }
    return out;
  }
}
