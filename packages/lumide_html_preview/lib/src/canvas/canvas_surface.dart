import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/canvas/soft_raster.dart';

/// One drawing step, replayed onto a fresh canvas whenever the picture is
/// needed.
typedef CanvasOp = void Function(ui.Canvas canvas);

/// The same step on the CPU copy that answers pixel read-backs.
typedef SoftOp = void Function(SoftRaster raster);

/// A drawing step and, where one exists, its CPU twin.
final class CanvasStep {
  const CanvasStep(this.paint, [this.soft]);

  final CanvasOp paint;
  final SoftOp? soft;
}

/// What a `<canvas>` element holds: the display list its script built,
/// turned into a picture on demand. A full `clearRect` forgets everything
/// before it, and a long list is flattened into an image, so an animation
/// that clears every frame stays cheap.
final class CanvasSurface implements CanvasLayer {
  CanvasSurface(this.node);

  /// The arena node of the `<canvas>`.
  final int node;

  @override
  int bufferWidth = 300;

  @override
  int bufferHeight = 150;

  /// Ops past which the list is flattened into an image.
  static const int flattenAfter = 1500;

  /// Most CPU steps kept for a read-back that may never come. Past it the
  /// canvas stops tracking pixels until the next full clear.
  static const int softLimit = 6000;

  final List<CanvasOp> _ops = [];
  ui.Image? _flat;
  ui.Picture? _picture;
  SoftRaster? _mirror;
  List<SoftOp> _pending = [];
  bool _softLost = false;
  bool _realizing = false;
  int _loadingImages = 0;

  /// Number of recorded steps, for tests.
  int get length => _ops.length;

  bool get hasFlattened => _flat != null;

  /// Whether drawing since the last clear outgrew the CPU copy, so that a
  /// read-back would miss part of it.
  bool get softLost => _softLost;

  void add(CanvasOp op, [SoftOp? soft]) {
    _ops.add(op);
    _picture?.dispose();
    _picture = null;
    if (soft == null || _softLost) return;
    _pending.add(soft);
    if (_pending.length > softLimit) {
      _softLost = true;
      _pending = [];
    }
  }

  /// Drops the cached picture, after something it draws finished loading.
  void invalidate() {
    _picture?.dispose();
    _picture = null;
  }

  /// Counts an image that is still being decoded; the list is not flattened
  /// while one is.
  void imageLoading(bool started) {
    _loadingImages += switch (started) {
      true => 1,
      false => -1,
    };
  }

  /// The CPU copy with every step so far applied.
  SoftRaster pixels() {
    final raster = _mirror ??= SoftRaster(
      math.max(bufferWidth, 1),
      math.max(bufferHeight, 1),
    );
    if (_realizing || _pending.isEmpty) return raster;
    _realizing = true;
    try {
      final steps = _pending;
      _pending = [];
      for (final step in steps) {
        step(raster);
      }
    } finally {
      _realizing = false;
    }
    return raster;
  }

  /// Drops what is drawn and starts over with [restore] re-establishing the
  /// transform and clips in force.
  void clear(List<CanvasStep> restore) {
    _ops
      ..clear()
      ..addAll([for (final step in restore) step.paint]);
    _mirror = null;
    _softLost = false;
    _pending = [for (final step in restore) ?step.soft];
    _flat?.dispose();
    _flat = null;
    _picture?.dispose();
    _picture = null;
  }

  /// Sets the buffer size, which also wipes the drawing, as in browsers.
  void resize(int width, int height) {
    if (width == bufferWidth && height == bufferHeight) return;
    bufferWidth = width;
    bufferHeight = height;
    clear(const []);
  }

  /// Whether the list is long enough that [flatten] should run.
  bool get wantsFlatten => _ops.length > flattenAfter && _loadingImages == 0;

  /// Renders the recorded steps into an image and keeps only the image,
  /// followed by [restore] to bring back the state in force.
  void flatten(List<CanvasStep> restore) {
    final picture = _record();
    final image = picture.toImageSync(
      bufferWidth.clamp(1, 16384),
      bufferHeight.clamp(1, 16384),
    );
    picture.dispose();
    _flat?.dispose();
    _flat = image;
    _ops
      ..clear()
      ..addAll([for (final step in restore) step.paint]);
    _picture?.dispose();
    _picture = null;
  }

  ui.Picture _record() {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(
      recorder,
      ui.Rect.fromLTWH(0, 0, bufferWidth.toDouble(), bufferHeight.toDouble()),
    );
    final flat = _flat;
    if (flat != null) canvas.drawImage(flat, ui.Offset.zero, ui.Paint());
    for (final op in _ops) {
      op(canvas);
    }
    return recorder.endRecording();
  }

  @override
  ui.Picture? snapshot() {
    if (_ops.isEmpty && _flat == null) return null;
    return _picture ??= _record();
  }

  /// The drawing as an image, for `drawImage(canvas)`.
  ui.Picture? picture() => snapshot();

  void dispose() {
    _flat?.dispose();
    _picture?.dispose();
    _flat = null;
    _picture = null;
    _mirror = null;
    _pending = [];
    _ops.clear();
  }
}
