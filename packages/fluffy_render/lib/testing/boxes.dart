import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';

/// A border box in document coordinates.
typedef Box = ({double x, double y, double width, double height});

/// Reads absolute geometry out of a laid-out [FluffyDocument].
extension DocumentBoxes on FluffyDocument {
  Box box(int node) {
    var x = 0.0;
    var y = 0.0;
    var cursor = node;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      x += layout.x(cursor);
      y += layout.y(cursor);
      cursor = arena.parentIdx[cursor];
    }
    return (
      x: x,
      y: y,
      width: layout.width(node),
      height: layout.height(node),
    );
  }

  Box boxOf(String id) => box(byId(id));

  /// Border box position and size as `[x, y, w, h]` for compact assertions.
  List<double> rect(String id) {
    final value = boxOf(id);
    return [value.x, value.y, value.width, value.height];
  }
}
