import 'package:fluffy_pdf/src/view/viewport.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Paints a viewport and tells it how large it is.
final class PdfSurface extends LeafRenderObjectWidget {
  const PdfSurface({
    required this.viewport,
    required this.pixelRatio,
    required this.onLayout,
    super.key,
  });

  /// Null while the document is being opened.
  final PdfViewport? viewport;
  final double pixelRatio;
  final void Function(Size size) onLayout;

  @override
  RenderPdfSurface createRenderObject(BuildContext context) =>
      RenderPdfSurface(viewport, pixelRatio, onLayout);

  @override
  void updateRenderObject(BuildContext context, RenderPdfSurface renderObject) {
    renderObject
      ..onLayout = onLayout
      ..pixelRatio = pixelRatio
      ..viewport = viewport;
  }
}

/// Paints the pages of a viewport.
final class RenderPdfSurface extends RenderBox {
  RenderPdfSurface(
    this._viewport,
    this._pixelRatio,
    this.onLayout,
  );

  void Function(Size size) onLayout;

  PdfViewport? _viewport;

  PdfViewport? get viewport => _viewport;

  set viewport(PdfViewport? value) {
    if (identical(value, _viewport)) return;
    if (attached) {
      _viewport?.removeListener(markNeedsPaint);
      value?.addListener(markNeedsPaint);
    }
    _viewport = value;
    markNeedsLayout();
    markNeedsPaint();
  }

  double _pixelRatio;

  double get pixelRatio => _pixelRatio;

  set pixelRatio(double value) {
    if (value == _pixelRatio) return;
    _pixelRatio = value;
    markNeedsLayout();
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _viewport?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _viewport?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    size = constraints.biggest;
    onLayout(size);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas
      ..save()
      ..clipRect(offset & size)
      ..scale(1 / _pixelRatio);
    _viewport?.paint(canvas, offset * _pixelRatio);
    canvas.restore();
  }
}
