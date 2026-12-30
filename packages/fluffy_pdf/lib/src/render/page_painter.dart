import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_pdf/src/content/display_list.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/graphics/path_buffer.dart';
import 'package:fluffy_pdf/src/raster/glyph_atlas.dart';

const List<ui.BlendMode> _blendModes = [
  ui.BlendMode.srcOver,
  ui.BlendMode.multiply,
  ui.BlendMode.screen,
  ui.BlendMode.overlay,
  ui.BlendMode.darken,
  ui.BlendMode.lighten,
  ui.BlendMode.colorDodge,
  ui.BlendMode.colorBurn,
  ui.BlendMode.hardLight,
  ui.BlendMode.softLight,
  ui.BlendMode.difference,
  ui.BlendMode.exclusion,
  ui.BlendMode.hue,
  ui.BlendMode.saturation,
  ui.BlendMode.color,
  ui.BlendMode.luminosity,
];

/// An image that is ready to draw.
final class DrawableImage {
  const DrawableImage(
    this.image, {
    this.isStencil = false,
    this.mask,
    this.detail,
  });

  final ui.Image image;
  final bool isStencil;
  final ui.Image? mask;

  /// A sharper image of a part.
  final ImageDetail? detail;

  void dispose() {
    image.dispose();
    mask?.dispose();
    detail?.image.dispose();
  }
}

/// A part of an image: [place] is where in its unit square.
typedef ImageDetail = ({ui.Image image, ui.Rect place});

/// Finds an image that a page draws. [pattern] is -1 for the page itself.
typedef ImageLookup = DrawableImage? Function(int pattern, int image);

/// Replays the operations of a page on a canvas whose unit is a point.
final class PagePainter {
  PagePainter(
    this.canvas,
    this.page,
    this.sprites,
    this.atlas,
    this.images, {
    required this.thinnest,
    this.pattern = -1,
    this.patternAtlases = const [],
  });

  final ui.Canvas canvas;
  final PageOps page;
  final GlyphSprites sprites;
  final ui.Image? atlas;
  final ImageLookup images;
  final int pattern;

  /// The width of a pixel in points. Lines are at least that wide, as in most
  /// viewers: thinner ones would be too light to see.
  final double thinnest;

  /// The glyphs of each pattern of the page.
  final List<ui.Image?> patternAtlases;

  int _number = 0;
  int _verb = 0;
  int _point = 0;
  int _outline = 0;
  int _outlineVerb = 0;
  int _outlinePoint = 0;
  final Float64List _matrix = Float64List(16)
    ..[10] = 1
    ..[15] = 1;

  double _next() => page.numbers[_number++];

  void _readMatrix() {
    _matrix[0] = _next();
    _matrix[1] = _next();
    _matrix[4] = _next();
    _matrix[5] = _next();
    _matrix[12] = _next();
    _matrix[13] = _next();
  }

  static (int, int) _trace(
    ui.Path path,
    Uint8List verbs,
    Float32List points,
    int verb,
    int point,
    int count,
  ) {
    var at = point;
    final end = verb + count;
    for (var i = verb; i < end; i++) {
      switch (verbs[i]) {
        case PathVerb.move:
          path.moveTo(points[at], points[at + 1]);
          at += 2;
        case PathVerb.line:
          path.lineTo(points[at], points[at + 1]);
          at += 2;
        case PathVerb.cubic:
          path.cubicTo(
            points[at],
            points[at + 1],
            points[at + 2],
            points[at + 3],
            points[at + 4],
            points[at + 5],
          );
          at += 6;
        default:
          path.close();
      }
    }
    return (end, at);
  }

  ui.Path _path(int count) {
    final path = ui.Path();
    final (verb, point) = _trace(
      path,
      page.verbs,
      page.points,
      _verb,
      _point,
      count,
    );
    _verb = verb;
    _point = point;
    return path;
  }

  void paint() {
    final ops = page.ops;
    var at = 0;
    final fill = ui.Paint();
    final stroke = ui.Paint()..style = ui.PaintingStyle.stroke;
    final base = canvas.getSaveCount();
    // A transformation only lasts for the line that comes next.
    var isTransformed = false;
    while (at < ops.length) {
      switch (ops[at]) {
        case DrawOp.fill:
          final flags = ops[at + 2];
          final path = _path(ops[at + 3]);
          if (flags & DrawFlags.evenOdd != 0) {
            path.fillType = ui.PathFillType.evenOdd;
          }
          fill
            ..color = ui.Color(ops[at + 1])
            ..blendMode = _blendModes[flags >> DrawFlags.blendShift];
          canvas.drawPath(path, fill);
          at += 4;
        case DrawOp.stroke:
          final flags = ops[at + 2];
          var width = _next();
          var isThin = width < thinnest;
          if (isTransformed) isThin = width * _largestScale() < thinnest;
          if (isThin) width = thinnest;
          stroke
            ..strokeWidth = width
            ..strokeMiterLimit = _next()
            ..strokeCap = ui.StrokeCap.values[(flags >> DrawFlags.capShift) & 3]
            ..strokeJoin =
                ui.StrokeJoin.values[(flags >> DrawFlags.joinShift) & 3]
            ..color = ui.Color(ops[at + 1])
            ..blendMode = _blendModes[flags >> DrawFlags.blendShift];
          var path = _path(ops[at + 3]);
          if (isTransformed) {
            // A thin line is as wide in every direction.
            if (isThin) {
              path = path.transform(_matrix);
            } else {
              canvas.transform(_matrix);
            }
            isTransformed = false;
          }
          canvas.drawPath(path, stroke);
          at += 4;
        case DrawOp.glyphs:
          _glyphs(ops[at + 1], ops[at + 2], _blendModes[ops[at + 3]]);
          at += 4;
        case DrawOp.save:
          canvas.save();
          at++;
        case DrawOp.restore:
          if (canvas.getSaveCount() > base) canvas.restore();
          at++;
        case DrawOp.clip:
          final path = _path(ops[at + 2]);
          if (ops[at + 1] == 1) path.fillType = ui.PathFillType.evenOdd;
          canvas.clipPath(path);
          at += 3;
        case DrawOp.layer:
          canvas.saveLayer(
            null,
            ui.Paint()
              ..blendMode = _blendModes[ops[at + 1]]
              ..color = ui.Color.fromARGB(ops[at + 2], 0, 0, 0),
          );
          at += 3;
        case DrawOp.maskLayer:
          _maskLayer(ops[at + 1] == 1, ops[at + 2], _next(), _next());
          at += 3;
        case DrawOp.transform:
          _readMatrix();
          isTransformed = true;
          at++;
        case DrawOp.image:
          _readMatrix();
          final flags = ops[at + 3];
          _image(
            ops[at + 1],
            ops[at + 2],
            _blendModes[flags & (DrawFlags.coarse - 1)],
            isCoarse: flags & DrawFlags.coarse != 0,
          );
          at += 4;
        case DrawOp.shading:
          _readMatrix();
          _shading(
            page.shadings[ops[at + 1]],
            ops[at + 2],
            _blendModes[ops[at + 3]],
          );
          at += 4;
        case DrawOp.text:
          _readMatrix();
          final style = ops[at + 3];
          final width = _next();
          _text(
            page.texts[ops[at + 1]],
            width,
            ops[at + 2],
            style,
            line: switch (style & TextStyles.stroked) {
              0 => null,
              _ => _next(),
            },
          );
          at += 4;
        case DrawOp.pattern:
          _readMatrix();
          _pattern(ops[at + 1], ops[at + 2], _blendModes[ops[at + 3]]);
          at += 4;
        default:
          canvas.restoreToCount(base);
          return;
      }
    }
    canvas.restoreToCount(base);
  }

  /// How much the matrix enlarges in the direction where it does most.
  double _largestScale() {
    final a = _matrix[0];
    final b = _matrix[1];
    final c = _matrix[4];
    final d = _matrix[5];
    final sum = (a * a + b * b + c * c + d * d) / 2;
    final area = a * d - b * c;
    return math.sqrt(sum + math.sqrt(math.max(0, sum * sum - area * area)));
  }

  void _glyphs(int start, int count, ui.BlendMode blend) {
    final atlas = this.atlas;
    if (atlas != null) {
      canvas.drawRawAtlas(
        atlas,
        Float32List.sublistView(
          sprites.transforms,
          start * 4,
          (start + count) * 4,
        ),
        Float32List.sublistView(sprites.rects, start * 4, (start + count) * 4),
        Int32List.sublistView(page.glyphColors, start, start + count),
        ui.BlendMode.modulate,
        null,
        ui.Paint()
          ..filterQuality = ui.FilterQuality.low
          ..blendMode = blend,
      );
    }
    final outlines = sprites.outlines;
    while (_outline < outlines.length && outlines[_outline] < start + count) {
      final path = ui.Path();
      final (verb, point) = _trace(
        path,
        sprites.verbs,
        sprites.points,
        _outlineVerb,
        _outlinePoint,
        outlines[_outline + 1],
      );
      _outlineVerb = verb;
      _outlinePoint = point;
      canvas.drawPath(
        path,
        ui.Paint()
          ..color = ui.Color(page.glyphColors[outlines[_outline]])
          ..blendMode = blend,
      );
      _outline += 2;
    }
  }

  void _maskLayer(
    bool isLuminosity,
    int backdrop,
    double slope,
    double start,
  ) {
    final paint = ui.Paint()..blendMode = ui.BlendMode.dstIn;
    if (isLuminosity) {
      paint.colorFilter = ui.ColorFilter.matrix([
        0, 0, 0, 0, 0, //
        0, 0, 0, 0, 0,
        0, 0, 0, 0, 0,
        0.3 * slope, 0.59 * slope, 0.11 * slope, 0, start * 255,
      ]);
    } else if (slope != 1 || start != 0) {
      paint.colorFilter = ui.ColorFilter.matrix([
        0, 0, 0, 0, 0, //
        0, 0, 0, 0, 0,
        0, 0, 0, 0, 0,
        0, 0, 0, slope, start * 255,
      ]);
    }
    canvas.saveLayer(null, paint);
    if (isLuminosity) canvas.drawColor(ui.Color(backdrop), ui.BlendMode.src);
  }

  void _image(
    int index,
    int color,
    ui.BlendMode blend, {
    required bool isCoarse,
  }) {
    final drawable = images(pattern, index);
    if (drawable == null) return;
    final image = drawable.image;
    final from = ui.Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    const to = ui.Rect.fromLTWH(0, 0, 1, 1);
    final quality = switch (isCoarse) {
      true => ui.FilterQuality.none,
      false => ui.FilterQuality.medium,
    };
    final paint = ui.Paint()
      ..filterQuality = quality
      ..blendMode = blend;
    if (drawable.isStencil) {
      paint.colorFilter = ui.ColorFilter.mode(
        ui.Color(color),
        ui.BlendMode.srcIn,
      );
    } else {
      paint.color = ui.Color(color);
    }
    canvas
      ..save()
      ..transform(_matrix);
    final mask = drawable.mask;
    if (mask == null) {
      canvas.drawImageRect(image, from, to, paint);
      final detail = drawable.detail;
      // Two layers of a translucent image would be too strong.
      final covers = color >>> 24 & 255 == 255 && blend == ui.BlendMode.srcOver;
      if (detail != null && covers) {
        final ui.Image(:width, :height) = detail.image;
        canvas.drawImageRect(
          detail.image,
          ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
          detail.place,
          paint,
        );
      }
    } else {
      canvas
        ..saveLayer(to, paint)
        ..drawImageRect(
          image,
          from,
          to,
          ui.Paint()..filterQuality = quality,
        )
        ..drawImageRect(
          mask,
          ui.Rect.fromLTWH(0, 0, mask.width.toDouble(), mask.height.toDouble()),
          to,
          ui.Paint()
            ..filterQuality = ui.FilterQuality.medium
            ..blendMode = ui.BlendMode.dstIn,
        )
        ..restore();
    }
    canvas.restore();
  }

  /// Clips to the side of a linear gradient where it goes on: away from its
  /// start or its end. Returns whether it could.
  bool _clipToSide(Float32List p, {required bool isStart}) {
    final along = ui.Offset(p[2] - p[0], p[3] - p[1]);
    final length = along.distance;
    if (length == 0) return false;
    // Far enough for any page.
    final reach = along * (1e5 / length);
    final across = ui.Offset(-reach.dy, reach.dx);
    final (edge, away) = switch (isStart) {
      true => (ui.Offset(p[0], p[1]), reach),
      false => (ui.Offset(p[2], p[3]), -reach),
    };
    canvas.clipPath(
      ui.Path()..addPolygon([
        edge + across,
        edge - across,
        edge - across + away,
        edge + across + away,
      ], true),
    );
    return true;
  }

  /// Clips a gradient between two circles, one inside the other, at the one
  /// where it ends. Returns whether they are like that.
  bool _clipToCircle(Float32List p, {required bool isStart}) {
    final start = ui.Rect.fromCircle(
      center: ui.Offset(p[0], p[1]),
      radius: p[2],
    );
    final end = ui.Rect.fromCircle(center: ui.Offset(p[3], p[4]), radius: p[5]);
    final isInside =
        (end.center - start.center).distance <= (p[5] - p[2]).abs();
    if (!isInside) return false;
    final isOuter = isStart == p[2] > p[5];
    final circle = switch (isStart) {
      true => start,
      false => end,
    };
    final path = ui.Path()..addOval(circle);
    if (!isOuter) {
      path
        ..fillType = ui.PathFillType.evenOdd
        ..addRect(circle.inflate(1e5));
    }
    canvas.clipPath(path);
    return true;
  }

  void _shading(ShadingData shading, int alpha, ui.BlendMode blend) {
    canvas
      ..save()
      ..transform(_matrix);
    final bounds = shading.bounds;
    if (bounds != null) {
      canvas.clipRect(
        ui.Rect.fromLTRB(bounds[0], bounds[1], bounds[2], bounds[3]),
      );
    }
    final paint = ui.Paint()
      ..blendMode = blend
      ..color = ui.Color.fromARGB(alpha, 0, 0, 0);
    final background = shading.background;
    if (background != null) {
      canvas.drawPaint(
        ui.Paint()..color = ui.Color(background).withAlpha(alpha),
      );
    }
    if (shading.kind == 0) {
      canvas
        ..drawVertices(
          ui.Vertices.raw(
            ui.VertexMode.triangles,
            shading.points,
            colors: shading.colors,
          ),
          ui.BlendMode.dst,
          paint,
        )
        ..restore();
      return;
    }
    final p = shading.points;
    final isLinear = shading.kind == 2;
    // A side that ends is cut off here if it can be. Steps to transparent at
    // the ends are less exact: a GPU may not see the last one.
    var fadesStart = !shading.extendStart;
    var fadesEnd = !shading.extendEnd;
    var mode = ui.TileMode.clamp;
    if (fadesStart && fadesEnd) {
      mode = ui.TileMode.decal;
      fadesStart = fadesEnd = false;
    } else if (fadesStart || fadesEnd) {
      final isCut = switch (isLinear) {
        true => _clipToSide(p, isStart: fadesStart),
        false => _clipToCircle(p, isStart: fadesStart),
      };
      if (isCut) fadesStart = fadesEnd = false;
    }
    final colors = [
      if (fadesStart) const ui.Color(0x00000000),
      for (final color in shading.colors) ui.Color(color),
      if (fadesEnd) const ui.Color(0x00000000),
    ];
    final given = shading.stops ?? Float32List(0);
    // Of two colors at one end the outer one is ignored, so that nothing would
    // stop there: the ends have to be a little apart.
    const inset = 1e-3;
    final first = switch (fadesStart) {
      true => inset,
      false => 0.0,
    };
    final last = switch (fadesEnd) {
      true => 1 - inset,
      false => 1.0,
    };
    final stops = [
      if (fadesStart) 0.0,
      for (final stop in given) stop.clamp(first, last),
      if (fadesEnd) 1.0,
    ];
    if (isLinear) {
      paint.shader = ui.Gradient.linear(
        ui.Offset(p[0], p[1]),
        ui.Offset(p[2], p[3]),
        colors,
        stops,
        mode,
      );
    } else {
      final isGrowing = p[5] >= p[2];
      paint.shader = switch (isGrowing) {
        true => ui.Gradient.radial(
          ui.Offset(p[3], p[4]),
          p[5],
          colors,
          stops,
          mode,
          null,
          ui.Offset(p[0], p[1]),
          p[2],
        ),
        false => ui.Gradient.radial(
          ui.Offset(p[0], p[1]),
          p[2],
          colors.reversed.toList(),
          [for (final stop in stops.reversed) 1 - stop],
          mode,
          null,
          ui.Offset(p[3], p[4]),
          p[5],
        ),
      };
    }
    canvas
      ..drawPaint(paint)
      ..restore();
  }

  // Apple's systems and Windows only know the first ones, Android the last.
  static const List<String> _sans = ['Arial', 'sans-serif'];
  static const List<String> _serif = ['Times New Roman', 'serif'];
  static const List<String> _mono = ['Courier New', 'monospace'];

  static const List<ui.Locale?> _languages = [
    null,
    ui.Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    ui.Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    ui.Locale('ja'),
    ui.Locale('ko'),
  ];

  void _text(String text, double width, int color, int style, {double? line}) {
    // Laid out large and scaled down, so one layout serves every zoom.
    const size = 64.0;
    final isVertical = style & TextStyles.vertical != 0;
    final families = switch (style & (TextStyles.serif | TextStyles.mono)) {
      TextStyles.serif => _serif,
      TextStyles.mono => _mono,
      _ => _sans,
    };
    final builder = ui.ParagraphBuilder(ui.ParagraphStyle(maxLines: 1))
      ..pushStyle(
        ui.TextStyle(
          foreground: switch (line) {
            null => ui.Paint(),
            final width =>
              ui.Paint()
                ..style = ui.PaintingStyle.stroke
                ..strokeWidth = width * size,
          }..color = ui.Color(color),
          fontSize: size,
          fontWeight: switch (style & TextStyles.bold) {
            0 => ui.FontWeight.w400,
            _ => ui.FontWeight.w700,
          },
          fontStyle: switch (style & TextStyles.italic) {
            0 => ui.FontStyle.normal,
            _ => ui.FontStyle.italic,
          },
          fontFamily: families.first,
          fontFamilyFallback: families.sublist(1),
          fontFeatures: [
            if (isVertical) const ui.FontFeature.enable('vert'),
          ],
          locale: _languages[style >> TextStyles.languageShift],
        ),
      )
      ..addText(text);
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
    final natural = paragraph.maxIntrinsicWidth / size;
    var squeeze = 1.0;
    if (!isVertical && width > 0 && natural > width) squeeze = width / natural;
    canvas
      ..save()
      ..transform(_matrix)
      ..scale(squeeze / size, -1 / size)
      ..drawParagraph(
        paragraph,
        ui.Offset(0, -paragraph.alphabeticBaseline),
      )
      ..restore();
    paragraph.dispose();
  }

  void _pattern(int index, int alpha, ui.BlendMode blend) {
    final data = page.patterns[index];
    if (data.stepX <= 0 || data.stepY <= 0) return;
    if (data.right <= data.left || data.bottom <= data.top) return;
    final recorder = ui.PictureRecorder();
    final cell = ui.Canvas(
      recorder,
    )..clipRect(ui.Rect.fromLTRB(data.left, data.top, data.right, data.bottom));
    PagePainter(
      cell,
      data.cell,
      data.sprites,
      patternAtlases.elementAtOrNull(index),
      images,
      thinnest: thinnest,
      pattern: index,
    ).paint();
    final picture = recorder.endRecording();
    final needsLayer = alpha != 255 || blend != ui.BlendMode.srcOver;
    if (needsLayer) {
      canvas.saveLayer(
        null,
        ui.Paint()
          ..blendMode = blend
          ..color = ui.Color.fromARGB(alpha, 0, 0, 0),
      );
    }
    canvas
      ..save()
      ..transform(_matrix);
    final view = canvas.getLocalClipBounds();
    if (view.isFinite && !view.isEmpty) {
      final firstX = ((view.left - data.right) / data.stepX).floor();
      final lastX = ((view.right - data.left) / data.stepX).ceil();
      final firstY = ((view.top - data.bottom) / data.stepY).floor();
      final lastY = ((view.bottom - data.top) / data.stepY).ceil();
      final count = (lastX - firstX + 1) * (lastY - firstY + 1);
      if (count <= _maxTiles) {
        for (var y = firstY; y <= lastY; y++) {
          for (var x = firstX; x <= lastX; x++) {
            canvas
              ..save()
              ..translate(x * data.stepX, y * data.stepY)
              ..drawPicture(picture)
              ..restore();
          }
        }
      } else {
        _tiled(picture, data, view);
      }
    }
    canvas.restore();
    if (needsLayer) canvas.restore();
    picture.dispose();
  }

  static const int _maxTiles = 2000;

  /// Fills [view] with an image of the cell, when there are too many to draw.
  void _tiled(ui.Picture picture, PatternOps data, ui.Rect view) {
    const detail = 4.0;
    final width = (data.stepX * detail).ceil().clamp(1, 1024);
    final height = (data.stepY * detail).ceil().clamp(1, 1024);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..scale(width / data.stepX, height / data.stepY)
      ..translate(-data.left, -data.top)
      ..drawPicture(picture);
    final tile = recorder.endRecording();
    final image = tile.toImageSync(width, height);
    tile.dispose();
    final matrix = Float64List(16)
      ..[0] = data.stepX / width
      ..[5] = data.stepY / height
      ..[10] = 1
      ..[12] = data.left
      ..[13] = data.top
      ..[15] = 1;
    canvas.drawRect(
      view,
      ui.Paint()
        ..shader = ui.ImageShader(
          image,
          ui.TileMode.repeated,
          ui.TileMode.repeated,
          matrix,
          filterQuality: ui.FilterQuality.low,
        ),
    );
    image.dispose();
  }
}
