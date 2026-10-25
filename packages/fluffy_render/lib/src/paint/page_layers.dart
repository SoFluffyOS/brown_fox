import 'dart:ui' as ui;

import 'package:fluffy_render/src/paint/html_painter.dart';

/// An animated box recorded on its own, without its transform and opacity,
/// with the clips and transforms around it when it was recorded.
final class LayeredBox {
  LayeredBox({
    required this.node,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.bounds,
    required this.state,
    required this.content,
  });

  final int node;
  final double x;
  final double y;
  final double width;
  final double height;

  /// What the box and its overflow cover, for its opacity layer.
  final ui.Rect bounds;
  final List<void Function(ui.Canvas canvas)> state;
  final ui.Picture content;
}

/// A page recorded so that its animated boxes can move without recording
/// it again: segments of what stays, and between them the boxes whose
/// transform or opacity an animation changes, drawn with their values of
/// the frame each time it is replayed.
final class PageLayers {
  PageLayers();

  /// The fixed and sticky boxes left out, to paint on top.
  MovingBoxes moving = MovingBoxes.none;

  /// Pictures and [LayeredBox]es in paint order.
  final List<Object> parts = [];

  /// Whether replaying shows the page as it is when only animated values
  /// changed: false when an animated box was painted inside another, or
  /// inside a layer, and so is frozen in a segment.
  var replayable = true;

  int get approximateBytesUsed {
    var bytes = 0;
    for (final part in parts) {
      switch (part) {
        case final ui.Picture picture:
          bytes += picture.approximateBytesUsed;
        case final LayeredBox box:
          bytes += box.content.approximateBytesUsed;
      }
    }
    return bytes;
  }

  /// Whether it holds animated boxes, so it has something to replay.
  bool get hasBoxes => parts.any((part) => part is LayeredBox);

  void dispose() {
    for (final part in parts) {
      switch (part) {
        case final ui.Picture picture:
          picture.dispose();
        case final LayeredBox box:
          box.content.dispose();
      }
    }
    parts.clear();
  }
}
