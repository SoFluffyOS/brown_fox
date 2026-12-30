import 'dart:typed_data';

import 'package:fluffy_pdf/src/graphics/path_buffer.dart';
import 'package:fluffy_pdf/src/graphics/transfer.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

/// The operations of a [DisplayList]. Each is followed by its integers in
/// [DisplayList.ops]; its numbers and path segments follow in their own
/// arrays, so all of them are read once from front to back.
abstract final class DrawOp {
  /// color, flags, verb count
  static const int fill = 1;

  /// color, flags, verb count; numbers: width, miter limit
  static const int stroke = 2;

  /// glyph start, glyph count, blend mode
  static const int glyphs = 3;
  static const int save = 4;
  static const int restore = 5;

  /// 1 for even-odd, verb count
  static const int clip = 6;

  /// blend mode, alpha
  static const int layer = 7;

  /// numbers: a matrix
  static const int transform = 8;

  /// image, color, blend mode; numbers: a matrix
  static const int image = 9;

  /// 1 for luminosity, backdrop color; numbers: the slope and the start of
  /// the line that turns the mask into an alpha
  static const int maskLayer = 10;

  /// shading, alpha, blend mode; numbers: a matrix
  static const int shading = 11;

  /// text, color, style; numbers: a matrix, a width, and for stroked text the
  /// width of the line in ems
  static const int text = 12;

  /// pattern, alpha, blend mode; numbers: a matrix
  static const int pattern = 13;
}

/// The bits of the style of a text that is left to the fonts of the system.
abstract final class TextStyles {
  static const int bold = 1;
  static const int italic = 2;
  static const int serif = 4;
  static const int mono = 8;
  static const int stroked = 16;

  /// For upright letters below one another.
  static const int vertical = 32;

  /// Above this is the number of the character collection, from 1.
  static const int languageShift = 6;
}

/// The bits of the flags of fills and strokes.
abstract final class DrawFlags {
  static const int evenOdd = 1;
  static const int capShift = 1;
  static const int joinShift = 3;
  static const int blendShift = 8;

  /// Added to the blend mode of an image whose pixels are to be seen.
  static const int coarse = 16;
}

/// An image that a page draws.
final class ImageUse {
  ImageUse(
    this.stream,
    this.resources,
    this.width,
    this.height,
    this.extent, {
    this.transfer,
  });

  final PdfStream stream;
  final PdfDict resources;
  final int width;
  final int height;

  /// Changes its colors.
  final Transfer? transfer;

  /// The longer side of the largest place it is drawn at, in points per pixel
  /// of the image: how much detail is needed.
  double extent;

  /// What turns the unit square into the place it is drawn at, if there is
  /// only one.
  List<double>? place;
}

/// A gradient or a mesh of colored triangles.
typedef ShadingData = ({
  /// 0 for a mesh, 2 for axial and 3 for radial.
  int kind,

  /// The axis or circles of a gradient, or the corners of a mesh.
  Float32List points,
  Int32List colors,
  Float32List? stops,
  bool extendStart,
  bool extendEnd,

  /// Left, top, right and bottom of what the shading may cover.
  Float32List? bounds,
  int? background,
});

/// A cell that repeats.
typedef PatternData = ({
  DisplayList cell,
  double left,
  double top,
  double right,
  double bottom,
  double stepX,
  double stepY,
});

/// What a page draws, in points from its top left corner, y down.
///
/// It is made of flat arrays so that a page of thousands of shapes crosses to
/// another isolate as a few blocks of memory.
final class DisplayList {
  DisplayList({
    required this.ops,
    required this.numbers,
    required this.verbs,
    required this.points,
    required this.glyphs,
    required this.glyphMatrices,
    required this.glyphPlaces,
    required this.glyphColors,
    required this.matrices,
    required this.images,
    required this.shadings,
    required this.patterns,
    required this.texts,
  });

  final Int32List ops;
  final Float32List numbers;
  final Uint8List verbs;
  final Float32List points;

  /// Each glyph as `font << 16 | glyph`.
  final Int32List glyphs;

  /// The index of each glyph's matrix in [matrices].
  final Int32List glyphMatrices;
  final Float32List glyphPlaces;
  final Int32List glyphColors;

  /// Four numbers each: from the em square, y up, to points, y down.
  final Float64List matrices;
  final List<ImageUse> images;
  final List<ShadingData> shadings;
  final List<PatternData> patterns;
  final List<String> texts;

  /// About how much memory it takes.
  int get size =>
      ops.lengthInBytes +
      numbers.lengthInBytes +
      verbs.lengthInBytes +
      points.lengthInBytes +
      glyphs.lengthInBytes * 5 +
      matrices.lengthInBytes;
}

/// Records a [DisplayList].
final class DisplayListBuilder {
  Int32List _ops = Int32List(1024);
  int _opCount = 0;
  Float32List _numbers = Float32List(256);
  int _numberCount = 0;
  final PathBuffer _path = PathBuffer();
  Int32List _glyphs = Int32List(1024);
  Int32List _glyphMatrices = Int32List(1024);
  Int32List _glyphColors = Int32List(1024);
  Float32List _glyphPlaces = Float32List(2048);
  int _glyphCount = 0;
  Float64List _matrices = Float64List(256);
  int _matrixCount = 0;
  final Map<(double, double, double, double), int> _matrixIds = {};
  List<ImageUse> images = [];
  List<ShadingData> shadings = [];
  List<PatternData> patterns = [];
  List<String> texts = [];

  /// Forgets what was recorded but keeps the memory, so that the next page
  /// does not have to grow its arrays again.
  void clear() {
    _opCount = 0;
    _numberCount = 0;
    _path.clear();
    _glyphCount = 0;
    _matrixCount = 0;
    _matrixIds.clear();
    images = [];
    shadings = [];
    patterns = [];
    texts = [];
    _open = -1;
    _needsGroup = false;
  }

  /// Whether something is blended in a way that white paper would change. A
  /// page is a group of its own, which goes on the paper when it is done.
  bool _needsGroup = false;

  void _blend(int mode) {
    // Multiply and darken look the same on white as on nothing.
    if (mode != 0 && mode != 1 && mode != 4) _needsGroup = true;
  }

  /// Where the last operation starts, while more can be added to it.
  int _open = -1;
  double _left = 0;
  double _top = 0;
  double _right = 0;
  double _bottom = 0;
  double _strokeWidth = 0;
  double _strokeMiter = 0;

  void _reserve(int count) {
    if (_opCount + count <= _ops.length) return;
    _ops = Int32List(_ops.length * 2)..setRange(0, _opCount, _ops);
  }

  void _number(double value) {
    if (_numberCount == _numbers.length) {
      _numbers = Float32List(_numberCount * 2)
        ..setRange(0, _numberCount, _numbers);
    }
    _numbers[_numberCount++] = value;
  }

  void _add(int op, [int? a, int? b, int? c]) {
    _reserve(4);
    _open = -1;
    _ops[_opCount++] = op;
    if (a != null) _ops[_opCount++] = a;
    if (b != null) _ops[_opCount++] = b;
    if (c != null) _ops[_opCount++] = c;
  }

  static int _signed(int color) => color.toSigned(32);

  /// Fills [path] with [color], which has its alpha in the top byte.
  void fill(
    PathBuffer path,
    int color, {
    bool isEvenOdd = false,
    int blend = 0,
  }) {
    if (path.isEmpty) return;
    _blend(blend);
    var flags = blend << DrawFlags.blendShift;
    if (isEvenOdd) flags |= DrawFlags.evenOdd;
    var left = double.infinity;
    var top = double.infinity;
    var right = double.negativeInfinity;
    var bottom = double.negativeInfinity;
    final points = path.points;
    for (var i = 0; i < path.pointCount; i += 2) {
      final x = points[i];
      final y = points[i + 1];
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
    if (left == right || top == bottom) {
      // Shapes without an area still mark the pixels they touch: some files
      // draw their lines this way.
      return stroke(path, color, width: 0, miter: 10, cap: 0, join: 0);
    }
    // Shapes of one color that do not touch are one path: fewer draws.
    final canJoin =
        _open >= 0 &&
        _ops[_open] == DrawOp.fill &&
        _ops[_open + 1] == _signed(color) &&
        _ops[_open + 2] == flags &&
        (left > _right + 0.5 ||
            right < _left - 0.5 ||
            top > _bottom + 0.5 ||
            bottom < _top - 0.5);
    if (canJoin) {
      _ops[_open + 3] += path.verbCount;
      if (left < _left) _left = left;
      if (top < _top) _top = top;
      if (right > _right) _right = right;
      if (bottom > _bottom) _bottom = bottom;
    } else {
      final start = _opCount;
      _add(DrawOp.fill, _signed(color), flags, path.verbCount);
      _open = start;
      _left = left;
      _top = top;
      _right = right;
      _bottom = bottom;
    }
    _append(path);
  }

  /// Strokes [path]. Lines that share an opaque color and a pen become one
  /// path: where they cross, the union looks the same.
  void stroke(
    PathBuffer path,
    int color, {
    required double width,
    required double miter,
    required int cap,
    required int join,
    int blend = 0,
  }) {
    if (path.isEmpty) return;
    _blend(blend);
    final flags =
        (cap << DrawFlags.capShift) |
        (join << DrawFlags.joinShift) |
        (blend << DrawFlags.blendShift);
    final canJoin =
        _open >= 0 &&
        blend == 0 &&
        color >>> 24 == 255 &&
        _ops[_open] == DrawOp.stroke &&
        _ops[_open + 1] == _signed(color) &&
        _ops[_open + 2] == flags &&
        _strokeWidth == width &&
        _strokeMiter == miter &&
        _ops[_open + 3] < _maxJoined;
    if (canJoin) {
      _ops[_open + 3] += path.verbCount;
    } else {
      final start = _opCount;
      _add(DrawOp.stroke, _signed(color), flags, path.verbCount);
      _open = start;
      _strokeWidth = width;
      _strokeMiter = miter;
      _number(width);
      _number(miter);
    }
    _append(path);
  }

  static const int _maxJoined = 20000;

  void _append(PathBuffer path) {
    final verbEnd = _path.verbCount + path.verbCount;
    if (verbEnd > _path.verbs.length) {
      _path.verbs = Uint8List(verbEnd * 2)
        ..setRange(0, _path.verbCount, _path.verbs);
    }
    // Most paths are so short that a call to copy them takes longer.
    final verbs = _path.verbs;
    for (var i = 0, to = _path.verbCount; to < verbEnd; i++, to++) {
      verbs[to] = path.verbs[i];
    }
    _path.verbCount = verbEnd;
    final pointEnd = _path.pointCount + path.pointCount;
    if (pointEnd > _path.points.length) {
      _path.points = Float32List(pointEnd * 2)
        ..setRange(0, _path.pointCount, _path.points);
    }
    final points = _path.points;
    for (var i = 0, to = _path.pointCount; to < pointEnd; i++, to++) {
      points[to] = path.points[i];
    }
    _path.pointCount = pointEnd;
  }

  void clip(PathBuffer path, {bool isEvenOdd = false}) {
    _add(DrawOp.clip, switch (isEvenOdd) {
      true => 1,
      false => 0,
    }, path.verbCount);
    _append(path);
  }

  void save() => _add(DrawOp.save);

  void restore() => _add(DrawOp.restore);

  void layer({int blend = 0, int alpha = 255}) {
    _blend(blend);
    _add(DrawOp.layer, blend, alpha);
  }

  void maskLayer({
    required bool isLuminosity,
    int backdrop = 0xFF000000,
    (double, double) transfer = const (1, 0),
  }) {
    _add(DrawOp.maskLayer, switch (isLuminosity) {
      true => 1,
      false => 0,
    }, _signed(backdrop));
    final (slope, start) = transfer;
    _number(slope);
    _number(start);
  }

  void transform(List<double> matrix) {
    _add(DrawOp.transform);
    matrix.forEach(_number);
  }

  /// With [isCoarse], the pixels keep their edges when they are enlarged.
  void image(
    ImageUse image,
    List<double> matrix,
    int color, {
    int blend = 0,
    bool isCoarse = false,
  }) {
    var index = images.indexWhere(
      (use) =>
          identical(use.stream, image.stream) &&
          identical(use.transfer, image.transfer),
    );
    if (index < 0) {
      index = images.length;
      images.add(image..place = matrix);
    } else {
      final known = images[index]..place = null;
      if (known.extent < image.extent) known.extent = image.extent;
    }
    _blend(blend);
    final flags = switch (isCoarse) {
      true => blend | DrawFlags.coarse,
      false => blend,
    };
    _add(DrawOp.image, index, _signed(color), flags);
    matrix.forEach(_number);
  }

  void shading(
    ShadingData data,
    List<double> matrix, {
    int alpha = 255,
    int blend = 0,
  }) {
    shadings.add(data);
    _blend(blend);
    _add(DrawOp.shading, shadings.length - 1, alpha, blend);
    matrix.forEach(_number);
  }

  void pattern(
    PatternData data,
    List<double> matrix, {
    int alpha = 255,
    int blend = 0,
  }) {
    patterns.add(data);
    _blend(blend);
    _add(DrawOp.pattern, patterns.length - 1, alpha, blend);
    matrix.forEach(_number);
  }

  /// Text that is left to the fonts of the system. [style] is made of
  /// [TextStyles], and [line] is how wide the lines of stroked text are.
  void text(
    String text,
    List<double> matrix,
    double width,
    int color,
    int style, {
    double line = 0,
  }) {
    texts.add(text);
    _add(DrawOp.text, texts.length - 1, _signed(color), style);
    matrix.forEach(_number);
    _number(width);
    if (style & TextStyles.stroked != 0) _number(line);
  }

  /// The number of a glyph matrix, the same for equal ones.
  int glyphMatrix(double a, double b, double c, double d) {
    final key = (a, b, c, d);
    final known = _matrixIds[key];
    if (known != null) return known;
    if (_matrixCount * 4 == _matrices.length) {
      _matrices = Float64List(_matrices.length * 2)
        ..setRange(0, _matrices.length, _matrices);
    }
    final at = _matrixCount * 4;
    _matrices[at] = a;
    _matrices[at + 1] = b;
    _matrices[at + 2] = c;
    _matrices[at + 3] = d;
    return _matrixIds[key] = _matrixCount++;
  }

  void glyph(int glyph, int matrix, double x, double y, int color, int blend) {
    if (_glyphCount == _glyphs.length) {
      final size = _glyphCount * 2;
      _glyphs = Int32List(size)..setRange(0, _glyphCount, _glyphs);
      _glyphMatrices = Int32List(size)
        ..setRange(0, _glyphCount, _glyphMatrices);
      _glyphColors = Int32List(size)..setRange(0, _glyphCount, _glyphColors);
      _glyphPlaces = Float32List(size * 2)
        ..setRange(0, _glyphCount * 2, _glyphPlaces);
    }
    final index = _glyphCount++;
    _glyphs[index] = glyph;
    _glyphMatrices[index] = matrix;
    _glyphColors[index] = _signed(color);
    _glyphPlaces[index * 2] = x;
    _glyphPlaces[index * 2 + 1] = y;
    final canJoin =
        _open >= 0 && _ops[_open] == DrawOp.glyphs && _ops[_open + 3] == blend;
    if (canJoin) {
      _ops[_open + 2]++;
      return;
    }
    _blend(blend);
    final start = _opCount;
    _add(DrawOp.glyphs, index, 1, blend);
    _open = start;
  }

  // Copies: sending a part of a list to another isolate would send all of it.
  DisplayList build() => DisplayList(
    ops: switch (_needsGroup) {
      false => _ops.sublist(0, _opCount),
      true =>
        Int32List(_opCount + 3)
          ..[0] = DrawOp.layer
          ..[2] = 255
          ..setRange(3, _opCount + 3, _ops),
    },
    numbers: _numbers.sublist(0, _numberCount),
    verbs: _path.verbs.sublist(0, _path.verbCount),
    points: _path.points.sublist(0, _path.pointCount),
    glyphs: _glyphs.sublist(0, _glyphCount),
    glyphMatrices: _glyphMatrices.sublist(0, _glyphCount),
    glyphPlaces: _glyphPlaces.sublist(0, _glyphCount * 2),
    glyphColors: _glyphColors.sublist(0, _glyphCount),
    matrices: _matrices.sublist(0, _matrixCount * 4),
    images: images,
    shadings: shadings,
    patterns: patterns,
    texts: texts,
  );
}
