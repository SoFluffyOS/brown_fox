import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/canvas/canvas_surface.dart';
import 'package:lumide_html_preview/src/canvas/soft_paint.dart';

/// `createLinearGradient`, `createRadialGradient` and `createConicGradient`.
final class CanvasGradient extends JsObject {
  CanvasGradient(super.proto, this.kind, this.values);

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

  SoftPaint? soft() => switch (kind) {
    'linear' => softLinearGradient(values, stops),
    'radial' => softRadialGradient(values, stops),
    _ => softConicGradient(values, stops),
  };
}

/// `createPattern`: an image repeated over the plane. The GPU image serves
/// painting and the byte copy serves pixel read-back, when there is one.
final class CanvasPattern extends JsObject {
  CanvasPattern(
    super.proto, {
    required this.image,
    required this.pixels,
    required this.pixelWidth,
    required this.pixelHeight,
    required this.repeatX,
    required this.repeatY,
  });

  final ui.Image image;

  /// Premultiplied RGBA of [image], when its source kept a CPU copy.
  final Uint8List? pixels;
  final int pixelWidth;
  final int pixelHeight;
  final bool repeatX;
  final bool repeatY;
  Affine transform = Affine.identity;

  @override
  String get className => 'CanvasPattern';

  ui.Shader shader(ui.FilterQuality quality) => ui.ImageShader(
    image,
    switch (repeatX) {
      true => ui.TileMode.repeated,
      false => ui.TileMode.decal,
    },
    switch (repeatY) {
      true => ui.TileMode.repeated,
      false => ui.TileMode.decal,
    },
    transform.toMatrix4(),
    filterQuality: quality,
  );

  SoftPaint? soft() {
    final bytes = pixels;
    if (bytes == null) return null;
    return softPattern(
      bytes,
      pixelWidth,
      pixelHeight,
      repeatX: repeatX,
      repeatY: repeatY,
      transform: transform,
    );
  }
}

/// The path being built, with the points `closePath` and `arcTo` need.
final class PathState {
  ui.Path path = ui.Path();

  /// Whether the path has a current point to draw a line from.
  bool started = false;
  double x = 0;
  double y = 0;
  double startX = 0;
  double startY = 0;

  void reset() {
    path = ui.Path();
    started = false;
  }
}

/// Something that owns a path: a context or a `Path2D`.
abstract interface class PathOwner {
  PathState get shape;
}

/// `new Path2D()` with the same path methods as the context.
final class Path2dObject extends JsObject implements PathOwner {
  Path2dObject(super.proto, ui.Path path, {bool started = false}) {
    shape
      ..path = path
      ..started = started;
  }

  @override
  final PathState shape = PathState();

  @override
  String get className => 'Path2D';
}

/// `ImageData`: a width, a height and RGBA bytes.
final class ImageDataObject extends JsObject {
  ImageDataObject(super.proto, this.width, this.height, this.data);

  final int width;
  final int height;
  final JsTypedArray data;

  @override
  String get className => 'ImageData';

  /// The bytes of [data], in place.
  Uint8List get bytes => data.buffer.data.buffer.asUint8List(
    data.buffer.data.offsetInBytes + data.byteOffset,
    data.byteLength,
  );
}

/// The drawing state `save` and `restore` keep.
final class CanvasState {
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
  String smoothingQuality = 'low';
  List<double> dash = const [];
  bool smoothing = true;
  final List<(ui.Path, Affine)> clips = [];

  CanvasState copy() => CanvasState()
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
    ..smoothingQuality = smoothingQuality
    ..dash = dash
    ..smoothing = smoothing
    ..clips.addAll(clips);
}

/// The context of one canvas.
final class CanvasContext extends JsObject implements PathOwner {
  CanvasContext(super.proto, this.surface, this.canvasObject);

  final CanvasSurface surface;
  final Object? canvasObject;
  final List<CanvasState> stack = [CanvasState()];

  @override
  final PathState shape = PathState();

  CanvasState get state => stack.last;

  @override
  String get className => 'CanvasRenderingContext2D';
}
