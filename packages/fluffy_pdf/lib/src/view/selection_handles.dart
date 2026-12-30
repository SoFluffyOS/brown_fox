import 'dart:math' as math;

import 'package:fluffy_pdf/src/text/page_lines.dart';
import 'package:fluffy_pdf/src/view/text_selection.dart';
import 'package:fluffy_pdf/src/view/viewport.dart';
import 'package:flutter/widgets.dart';

/// Where the selection starts and ends in the view.
typedef SelectionEdges = ({Rect? start, Rect? end});

/// Finds the edges of [selection] in [viewport]. An edge is a line as high as
/// the text, or null if its page is not in view.
SelectionEdges findEdges(PdfViewport viewport, PdfTextSelection selection) {
  Rect? edge(TextPlace? place, {required bool isStart}) {
    if (place == null) return null;
    final (from, to) = viewport.visiblePages;
    if (place.page < from || place.page > to) return null;
    final text = selection.textOf(place.page);
    if (text == null || text.text.isEmpty) return null;
    // The end belongs to the letter before it.
    final letter = switch (isStart) {
      true => math.min(place.index, text.text.length - 1),
      false => math.max(0, place.index - 1),
    };
    final boxes = text.boxesOf(letter, letter + 1);
    if (boxes.isEmpty) return null;
    final [left, top, right, bottom] = boxes;
    final x = switch (isStart) {
      true => left,
      false => right,
    };
    return Rect.fromPoints(
      viewport.positionOf(place.page, Offset(x, top)),
      viewport.positionOf(place.page, Offset(x, bottom)),
    );
  }

  return (
    start: edge(selection.start, isStart: true),
    end: edge(selection.end, isStart: false),
  );
}

/// A drop below one end of the selection, to drag that end.
final class SelectionHandle extends StatelessWidget {
  const SelectionHandle({
    required this.isStart,
    required this.color,
    required this.onStart,
    required this.onDrag,
    required this.onEnd,
    super.key,
  });

  /// How much of the view the handle takes, which is more than is painted.
  static const double extent = 44;
  static const double _size = 20;

  final bool isStart;
  final Color color;
  final void Function(Offset global) onStart;
  final void Function(Offset global) onDrag;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    const round = Radius.circular(_size / 2);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onPanStart: (details) => onStart(details.globalPosition),
      onPanUpdate: (details) => onDrag(details.globalPosition),
      onPanEnd: (_) => onEnd(),
      onPanCancel: onEnd,
      child: Align(
        alignment: switch (isStart) {
          true => Alignment.topRight,
          false => Alignment.topLeft,
        },
        child: Container(
          width: _size,
          height: _size,
          decoration: BoxDecoration(
            color: color,
            // The sharp corner points at the text.
            borderRadius: BorderRadius.only(
              topLeft: switch (isStart) {
                true => round,
                false => Radius.zero,
              },
              topRight: switch (isStart) {
                true => Radius.zero,
                false => round,
              },
              bottomLeft: round,
              bottomRight: round,
            ),
          ),
        ),
      ),
    );
  }
}
