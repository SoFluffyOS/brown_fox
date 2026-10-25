import 'dart:typed_data';
import 'dart:ui' as ui;

/// A canvas that records a page in segments: [endSegment] closes the
/// recording so far and the next one starts in the same clip and transform,
/// so an animated box can be recorded on its own between two segments and
/// drawn with a new transform or opacity on every frame while the segments
/// are replayed as they are.
///
/// It keeps the clips and transforms of every open `save`, to start the
/// next segment in them and to place a box recorded on its own.
final class SegmentCanvas implements ui.Canvas {
  SegmentCanvas() {
    _begin();
  }

  late ui.PictureRecorder _recorder;
  late ui.Canvas _target;
  var _drew = false;

  /// The state operations of each open save, the first being the base.
  final List<List<void Function(ui.Canvas canvas)>> _frames = [[]];

  /// Which frames were opened by `saveLayer`.
  final List<bool> _layerFrames = [false];
  var _openLayers = 0;

  /// Whether a layer is open, inside which nothing can be split off.
  bool get insideLayer => _openLayers > 0;

  void _begin() {
    _recorder = ui.PictureRecorder();
    _target = ui.Canvas(_recorder);
    _drew = false;
    for (var index = 0; index < _frames.length; index++) {
      if (index > 0) _target.save();
      for (final op in _frames[index]) {
        op(_target);
      }
    }
  }

  /// Ends the segment recorded so far and starts the next one in the same
  /// state. Returns the segment, or `null` when nothing was drawn in it.
  ui.Picture? endSegment() {
    final picture = _recorder.endRecording();
    final drew = _drew;
    _begin();
    if (drew) return picture;
    picture.dispose();
    return null;
  }

  /// The clips and transforms in force now, to apply before drawing a box
  /// recorded on its own.
  List<void Function(ui.Canvas canvas)> state() => [
    for (final frame in _frames) ...frame,
  ];

  /// Ends the last segment.
  ui.Picture? finish() {
    final picture = _recorder.endRecording();
    if (_drew) return picture;
    picture.dispose();
    return null;
  }

  void _op(void Function(ui.Canvas canvas) op) {
    op(_target);
    _frames.last.add(op);
  }

  @override
  void save() {
    _target.save();
    _frames.add([]);
    _layerFrames.add(false);
  }

  @override
  void saveLayer(ui.Rect? bounds, ui.Paint paint) {
    _target.saveLayer(bounds, paint);
    _frames.add([]);
    _layerFrames.add(true);
    _openLayers++;
    _drew = true;
  }

  @override
  void restore() {
    _target.restore();
    if (_frames.length <= 1) return;
    _frames.removeLast();
    if (_layerFrames.removeLast()) _openLayers--;
  }

  @override
  void restoreToCount(int count) {
    while (_frames.length > count && _frames.length > 1) {
      restore();
    }
  }

  @override
  int getSaveCount() => _frames.length;

  @override
  void translate(double dx, double dy) =>
      _op((canvas) => canvas.translate(dx, dy));

  @override
  void scale(double sx, [double? sy]) => _op((canvas) => canvas.scale(sx, sy));

  @override
  void rotate(double radians) => _op((canvas) => canvas.rotate(radians));

  @override
  void skew(double sx, double sy) => _op((canvas) => canvas.skew(sx, sy));

  @override
  void transform(Float64List matrix4) {
    final copy = Float64List.fromList(matrix4);
    _op((canvas) => canvas.transform(copy));
  }

  @override
  Float64List getTransform() => _target.getTransform();

  @override
  void clipRect(
    ui.Rect rect, {
    ui.ClipOp clipOp = ui.ClipOp.intersect,
    bool doAntiAlias = true,
  }) => _op(
    (canvas) => canvas.clipRect(rect, clipOp: clipOp, doAntiAlias: doAntiAlias),
  );

  @override
  void clipRRect(ui.RRect rrect, {bool doAntiAlias = true}) =>
      _op((canvas) => canvas.clipRRect(rrect, doAntiAlias: doAntiAlias));

  @override
  void clipRSuperellipse(
    ui.RSuperellipse rsuperellipse, {
    bool doAntiAlias = true,
  }) => _op(
    (canvas) =>
        canvas.clipRSuperellipse(rsuperellipse, doAntiAlias: doAntiAlias),
  );

  @override
  void clipPath(ui.Path path, {bool doAntiAlias = true}) =>
      _op((canvas) => canvas.clipPath(path, doAntiAlias: doAntiAlias));

  @override
  ui.Rect getLocalClipBounds() => _target.getLocalClipBounds();

  @override
  ui.Rect getDestinationClipBounds() => _target.getDestinationClipBounds();

  ui.Canvas get _draw {
    _drew = true;
    return _target;
  }

  @override
  void drawColor(ui.Color color, ui.BlendMode blendMode) =>
      _draw.drawColor(color, blendMode);

  @override
  void drawLine(ui.Offset p1, ui.Offset p2, ui.Paint paint) =>
      _draw.drawLine(p1, p2, paint);

  @override
  void drawPaint(ui.Paint paint) => _draw.drawPaint(paint);

  @override
  void drawRect(ui.Rect rect, ui.Paint paint) => _draw.drawRect(rect, paint);

  @override
  void drawRRect(ui.RRect rrect, ui.Paint paint) =>
      _draw.drawRRect(rrect, paint);

  @override
  void drawDRRect(ui.RRect outer, ui.RRect inner, ui.Paint paint) =>
      _draw.drawDRRect(outer, inner, paint);

  @override
  void drawRSuperellipse(ui.RSuperellipse rsuperellipse, ui.Paint paint) =>
      _draw.drawRSuperellipse(rsuperellipse, paint);

  @override
  void drawOval(ui.Rect rect, ui.Paint paint) => _draw.drawOval(rect, paint);

  @override
  void drawCircle(ui.Offset c, double radius, ui.Paint paint) =>
      _draw.drawCircle(c, radius, paint);

  @override
  void drawArc(
    ui.Rect rect,
    double startAngle,
    double sweepAngle,
    bool useCenter,
    ui.Paint paint,
  ) => _draw.drawArc(rect, startAngle, sweepAngle, useCenter, paint);

  @override
  void drawPath(ui.Path path, ui.Paint paint) => _draw.drawPath(path, paint);

  @override
  void drawImage(ui.Image image, ui.Offset offset, ui.Paint paint) =>
      _draw.drawImage(image, offset, paint);

  @override
  void drawImageRect(
    ui.Image image,
    ui.Rect src,
    ui.Rect dst,
    ui.Paint paint,
  ) => _draw.drawImageRect(image, src, dst, paint);

  @override
  void drawImageNine(
    ui.Image image,
    ui.Rect center,
    ui.Rect dst,
    ui.Paint paint,
  ) => _draw.drawImageNine(image, center, dst, paint);

  @override
  void drawPicture(ui.Picture picture) => _draw.drawPicture(picture);

  @override
  void drawParagraph(ui.Paragraph paragraph, ui.Offset offset) =>
      _draw.drawParagraph(paragraph, offset);

  @override
  void drawPoints(
    ui.PointMode pointMode,
    List<ui.Offset> points,
    ui.Paint paint,
  ) => _draw.drawPoints(pointMode, points, paint);

  @override
  void drawRawPoints(
    ui.PointMode pointMode,
    Float32List points,
    ui.Paint paint,
  ) => _draw.drawRawPoints(pointMode, points, paint);

  @override
  void drawVertices(
    ui.Vertices vertices,
    ui.BlendMode blendMode,
    ui.Paint paint,
  ) => _draw.drawVertices(vertices, blendMode, paint);

  @override
  void drawAtlas(
    ui.Image atlas,
    List<ui.RSTransform> transforms,
    List<ui.Rect> rects,
    List<ui.Color>? colors,
    ui.BlendMode? blendMode,
    ui.Rect? cullRect,
    ui.Paint paint,
  ) => _draw.drawAtlas(
    atlas,
    transforms,
    rects,
    colors,
    blendMode,
    cullRect,
    paint,
  );

  @override
  void drawRawAtlas(
    ui.Image atlas,
    Float32List rstTransforms,
    Float32List rects,
    Int32List? colors,
    ui.BlendMode? blendMode,
    ui.Rect? cullRect,
    ui.Paint paint,
  ) => _draw.drawRawAtlas(
    atlas,
    rstTransforms,
    rects,
    colors,
    blendMode,
    cullRect,
    paint,
  );

  @override
  void drawShadow(
    ui.Path path,
    ui.Color color,
    double elevation,
    bool transparentOccluder,
  ) => _draw.drawShadow(path, color, elevation, transparentOccluder);
}
