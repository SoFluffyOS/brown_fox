import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';

/// One drawing step, replayed onto a fresh canvas whenever the picture is
/// needed.
typedef CanvasOp = void Function(ui.Canvas canvas);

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

  final List<CanvasOp> _ops = [];
  ui.Image? _flat;
  ui.Picture? _picture;

  /// Number of recorded steps, for tests.
  int get length => _ops.length;

  bool get hasFlattened => _flat != null;

  void add(CanvasOp op) {
    _ops.add(op);
    _picture?.dispose();
    _picture = null;
  }

  /// Drops what is drawn and starts over with [restore] re-establishing the
  /// transform and clips in force.
  void clear(List<CanvasOp> restore) {
    _ops
      ..clear()
      ..addAll(restore);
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
  bool get wantsFlatten => _ops.length > flattenAfter;

  /// Renders the recorded steps into an image and keeps only the image,
  /// followed by [restore] to bring back the state in force.
  void flatten(List<CanvasOp> restore) {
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
      ..addAll(restore);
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
    _ops.clear();
  }
}
