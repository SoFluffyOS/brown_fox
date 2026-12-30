import 'dart:ui' as ui;

import 'package:fluffy_pdf/src/view/text_finder.dart';
import 'package:fluffy_pdf/src/view/text_selection.dart';
import 'package:flutter/foundation.dart';

/// Paints what is selected and what was found over the pages.
final class TextMarks {
  TextMarks(this.selection, this.finder);

  final PdfTextSelection selection;
  final PdfTextFinder finder;

  ui.Color selectionColor = const ui.Color(0x662F7CF6);
  ui.Color matchColor = const ui.Color(0x66FFD400);
  ui.Color currentMatchColor = const ui.Color(0x99FF8A00);

  late final Listenable changes = Listenable.merge([selection, finder]);

  /// Paints the marks of [page] on [canvas], whose unit is a point of it.
  void paint(ui.Canvas canvas, int page) {
    if (finder.count > 0) {
      final other = ui.Paint()..color = matchColor;
      final current = ui.Paint()..color = currentMatchColor;
      finder.visitPage(page, (match, {required isCurrent}) {
        final paint = switch (isCurrent) {
          true => current,
          false => other,
        };
        _paintBoxes(canvas, match.boxes, paint);
      });
    }
    if (selection.isEmpty) return;
    _paintBoxes(
      canvas,
      selection.boxesOn(page),
      ui.Paint()..color = selectionColor,
    );
  }

  void _paintBoxes(ui.Canvas canvas, List<double> boxes, ui.Paint paint) {
    for (var i = 0; i + 3 < boxes.length; i += 4) {
      canvas.drawRect(
        ui.Rect.fromLTRB(boxes[i], boxes[i + 1], boxes[i + 2], boxes[i + 3]),
        paint,
      );
    }
  }
}
