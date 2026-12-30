import 'dart:math' as math;

import 'package:fluffy_pdf/src/api/pdf_annotation.dart';
import 'package:fluffy_pdf/src/api/pdf_form.dart';
import 'package:fluffy_pdf/src/view/view_editor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Something in a `PdfView` that is being changed, for widgets that do it.
///
/// It is made anew whenever the view moves, so builders always get one that
/// is right.
abstract final class PdfEdit {
  const PdfEdit(this._editor);

  final ViewEditor _editor;

  /// Where it is in the view, which follows as the pages move.
  Rect get area;

  /// Ends the change, which takes the widget away. Does nothing if something
  /// else is being changed by now.
  void close();

  Rect _place(int page, double left, double top, double right, double bottom) {
    final viewport = _editor.viewport;
    return Rect.fromPoints(
      viewport.positionOf(page, Offset(left, top)),
      viewport.positionOf(page, Offset(right, bottom)),
    );
  }

  /// Puts [child] right over it.
  Widget over(Widget child) => Positioned.fromRect(rect: area, child: child);

  /// Puts [child] below it, or above it if there is more room. It gets less
  /// than [height] if there is not enough, and is as high as it likes without.
  Widget beside(Widget child, {double? width, double? height}) {
    final view = _editor.viewport.view;
    final area = this.area;
    final below = view.height - area.bottom;
    final isBelow = below >= math.min(height ?? 200, 200) || below > area.top;
    const gap = 6.0;
    const least = 44.0;
    final wide = width ?? math.max(area.width, 160);
    final room = switch (isBelow) {
      true => below,
      false => area.top,
    };
    return Positioned(
      left: math.max(0, math.min(area.left, view.width - wide)),
      width: wide,
      top: switch (isBelow) {
        true => math.max(0, area.bottom + gap),
        false => null,
      },
      bottom: switch (isBelow) {
        true => null,
        false => math.max(0, view.height - area.top + gap),
      },
      height: switch (height) {
        null => null,
        _ => math.max(least, math.min(height, room - gap * 2)),
      },
      child: child,
    );
  }
}

/// The field of a form that is being filled in.
final class PdfFieldEdit extends PdfEdit {
  @internal
  const PdfFieldEdit(super._editor, this.field, this.box);

  /// The field as it is now.
  final PdfFormField field;

  /// Which of its places was tapped.
  final PdfFieldBox box;

  @override
  Rect get area => _place(box.page, box.left, box.top, box.right, box.bottom);

  @override
  void close() {
    if (_editor.openField?.field.name == field.name) _editor.close();
  }

  /// Logical pixels to a point of the page.
  double get scale {
    final viewport = _editor.viewport;
    return viewport.layout.scale(box.page) * viewport.zoom;
  }

  /// About how large its text is on the screen.
  double get textSize {
    final height = box.bottom - box.top;
    final size = switch (field.textSize > 0) {
      true => field.textSize,
      false when field.isMultiline => 12.0,
      false => (height * 0.7).clamp(4, 12).toDouble(),
    };
    return math.max(1, size * scale);
  }

  /// Puts [values] into it: the text, or the values of what was chosen. It
  /// stays open.
  Future<void> fill(List<String> values) => _editor.fill(field, values);

  /// Draws a signature into it. The points of [strokes] go from 0 to 1 across
  /// a sheet that is [aspect] times as wide as high. Without any, it is
  /// cleared.
  Future<void> sign(List<List<Offset>> strokes, {required double aspect}) =>
      _editor.sign(field, strokes, aspect);

  /// Goes to the next field to type or choose in, as the Tab key does.
  Future<void> next() => _editor.openNext(1);

  Future<void> previous() => _editor.openNext(-1);
}

/// The annotation that is selected.
final class PdfAnnotationEdit extends PdfEdit {
  @internal
  const PdfAnnotationEdit(super._editor, this.annotation);

  /// The annotation as it is now.
  final PdfAnnotation annotation;

  @override
  Rect get area {
    final [left, top, right, bottom] = annotation.bounds;
    return _place(annotation.page, left, top, right, bottom);
  }

  @override
  void close() {
    if (_editor.selected?.id == annotation.id) _editor.select(null);
  }

  Future<void> update({String? text, Color? color}) =>
      _editor.document.updateAnnotation(annotation, text: text, color: color);

  Future<void> remove() {
    close();
    return _editor.document.removeAnnotation(annotation);
  }
}
