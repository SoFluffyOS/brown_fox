import 'dart:async';
import 'dart:ui' as ui;

import 'package:fluffy_pdf/src/api/pdf_annotation.dart';
import 'package:fluffy_pdf/src/api/pdf_document.dart';
import 'package:fluffy_pdf/src/engine/drawing_path.dart';
import 'package:fluffy_pdf/src/render/photo_path.dart';
import 'package:fluffy_pdf/src/view/viewport.dart';
import 'package:flutter/gestures.dart';

/// A drawing that the page doesn't have yet.
final class _Sketch {
  _Sketch(this.page, this.kind, this.color, this.width, this.begin);

  final int page;
  final PdfAnnotationKind kind;
  final ui.Color color;
  final double width;

  /// The time it was begun at.
  final Duration begin;

  /// The points of ink as x and y in turn, or both ends of the others.
  final List<double> points = [];

  /// Whether the document has it, so that it only waits for the page.
  bool isSaved = false;
  ui.Path? _path;

  void changed() => _path = null;

  /// The box of a shape, whichever corner it was begun at.
  List<double> get box => boundsOf([points]);

  ui.Path get path => _path ??= outlinePath(
    drawingPath(kind, [points], box, width),
  );
}

/// Ink that more strokes can be added to, as the letters of a word.
final class _Ink {
  _Ink(this.sketch);

  /// The last of its strokes.
  _Sketch sketch;
  final List<List<double>> strokes = [];
  PdfAnnotation? saved;
  Duration end = Duration.zero;
}

/// Turns the way of a finger, a pen or the mouse over a page into a drawing,
/// and shows it until the page does.
final class Sketchpad {
  Sketchpad(this.document, this.viewport, this.onChange);

  final PdfDocument document;
  final PdfViewport viewport;

  /// Called when there is something else to show.
  final void Function() onChange;

  final List<_Sketch> _sketches = [];
  _Sketch? _current;
  int _pointer = -1;
  _Ink? _ink;

  /// Drawings go into the document one after the other.
  Future<void> _saving = Future.value();

  /// Whether a pen was used. From then on fingers only move the page, so that
  /// a hand can rest on it.
  bool _hasPen = false;

  /// The time between strokes that belong together.
  static const Duration _pause = Duration(seconds: 1);

  /// How far apart the points of ink are at least, in logical pixels.
  static const double _step = 1.5;

  bool get isActive => _current != null;

  /// Begins a drawing if [event] is on a page and by something that draws.
  /// Returns whether it did.
  bool begin(
    PointerDownEvent event,
    PdfAnnotationKind kind,
    ui.Color color,
    double width,
  ) {
    if (_current != null) {
      // Two fingers zoom.
      cancel();
      return false;
    }
    switch (event.kind) {
      case PointerDeviceKind.stylus || PointerDeviceKind.invertedStylus:
        _hasPen = true;
      case PointerDeviceKind.touch when _hasPen:
        return false;
      case PointerDeviceKind.mouse when event.buttons != kPrimaryButton:
        return false;
      case _:
        break;
    }
    final hit = viewport.hit(event.localPosition);
    if (hit == null) return false;
    final (page, at) = hit;
    _pointer = event.pointer;
    final sketch = _current = _Sketch(
      page,
      kind,
      color,
      width,
      event.timeStamp,
    );
    sketch.points.addAll([at.dx, at.dy]);
    _sketches.add(sketch);
    onChange();
    return true;
  }

  void move(PointerMoveEvent event) {
    final sketch = _current;
    if (sketch == null || event.pointer != _pointer) return;
    final at = viewport.pointOn(sketch.page, event.localPosition);
    final points = sketch.points;
    if (sketch.kind == PdfAnnotationKind.ink) {
      final last = ui.Offset(points[points.length - 2], points.last);
      final step = _step / viewport.scaleOf(sketch.page);
      if ((at - last).distance < step) return;
    } else {
      points.length = 2;
    }
    points.addAll([at.dx, at.dy]);
    sketch.changed();
    onChange();
  }

  /// Ends the drawing. Returns false if it is too small to be one, so that
  /// [event] was a tap.
  bool end(PointerUpEvent event, String author) {
    final sketch = _current;
    if (sketch == null || event.pointer != _pointer) return true;
    _current = null;
    if (sketch.kind == PdfAnnotationKind.ink) {
      _saveInk(sketch, event.timeStamp, author);
      return true;
    }
    final [left, top, right, bottom] = sketch.box;
    final size = ui.Offset(right - left, bottom - top).distance;
    if (size * viewport.scaleOf(sketch.page) < kTouchSlop / 2) {
      _drop(sketch);
      return false;
    }
    final hasEnds =
        sketch.kind == PdfAnnotationKind.line ||
        sketch.kind == PdfAnnotationKind.arrow;
    _save(
      sketch,
      () => document.addAnnotation(
        sketch.kind,
        page: sketch.page,
        boxes: sketch.box,
        strokes: [if (hasEnds) sketch.points],
        color: sketch.color,
        lineWidth: sketch.width,
        author: author,
      ),
    );
    return true;
  }

  /// Moves [annotation] by [distance] in points, and shows it there at once if
  /// it is a drawing.
  void showMoved(PdfAnnotation annotation, ui.Offset distance) {
    final sketch =
        _Sketch(
            annotation.page,
            annotation.kind,
            ui.Color(annotation.color),
            annotation.lineWidth,
            Duration.zero,
          )
          .._path = outlinePath(
            drawingPath(
              annotation.kind,
              annotation.strokes,
              annotation.boxes,
              annotation.lineWidth,
            ),
          ).shift(distance);
    _sketches.add(sketch);
    finishInk();
    _save(sketch, () => document.moveAnnotation(annotation, distance));
    onChange();
  }

  /// Leaves out what is being drawn.
  void cancel() {
    final sketch = _current;
    if (sketch == null) return;
    _current = null;
    _drop(sketch);
  }

  /// The next stroke is not to be added to the last ink.
  void finishInk() => _ink = null;

  void _drop(_Sketch sketch) {
    _sketches.remove(sketch);
    onChange();
  }

  /// The ink that [sketch] goes on with, or a new one.
  _Ink _inkFor(_Sketch sketch) {
    final last = _ink;
    final isMore =
        last != null &&
        last.sketch.page == sketch.page &&
        last.sketch.color == sketch.color &&
        last.sketch.width == sketch.width &&
        sketch.begin - last.end < _pause;
    if (last != null && isMore) return last;
    return _ink = _Ink(sketch);
  }

  void _saveInk(_Sketch sketch, Duration time, String author) {
    final ink = _inkFor(sketch)
      ..sketch = sketch
      ..end = time
      ..strokes.add(sketch.points);
    final strokes = [...ink.strokes];
    _save(sketch, () async {
      final saved = ink.saved;
      if (saved != null) {
        final more = await document.updateAnnotation(saved, strokes: strokes);
        ink.saved = more;
        if (more != null) return;
        // It was taken back or removed in the meantime.
        ink.strokes.removeWhere((stroke) => !identical(stroke, sketch.points));
      }
      ink.saved = await document.addAnnotation(
        PdfAnnotationKind.ink,
        page: sketch.page,
        strokes: [sketch.points],
        color: sketch.color,
        lineWidth: sketch.width,
        author: author,
      );
    });
  }

  void _save(_Sketch sketch, Future<void> Function() save) {
    _saving = _saving.then((_) async {
      try {
        await save();
        sketch.isSaved = true;
        onChange();
      } on Object {
        // A page that cannot be changed doesn't keep it.
        _drop(sketch);
      }
    });
  }

  /// Paints what [page] doesn't show yet on [canvas], whose unit is a point.
  void paint(ui.Canvas canvas, int page) {
    _sketches.removeWhere(
      (sketch) => sketch.isSaved && viewport.isRedrawn(sketch.page),
    );
    for (final sketch in _sketches) {
      if (sketch.page != page) continue;
      canvas.drawPath(
        sketch.path,
        ui.Paint()
          ..color = sketch.color
          ..style = ui.PaintingStyle.stroke
          ..strokeCap = ui.StrokeCap.round
          ..strokeJoin = ui.StrokeJoin.round
          ..strokeWidth = sketch.width
          ..colorFilter = viewport.colorFilter,
      );
    }
  }
}
