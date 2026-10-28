import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

/// A reflection of the layout frame, per axis: a point `p` goes to
/// `scale * p + shift`, with a scale of 1 or -1.
typedef Reflection = ({
  double scaleX,
  double shiftX,
  double scaleY,
  double shiftY,
});

/// What the boxes that mirror what they hold do to an absolutely positioned
/// box, which is painted and hit apart from the content it stands in.
final class PlacedMirrors {
  PlacedMirrors(this.engine);

  final LayoutEngine engine;

  /// The reflection that takes the absolutely positioned [node] to where the
  /// page shows it, once its parent's origin ([originX], [originY]) is
  /// known, for a layer owned by [owner] that is painted outside what that
  /// box mirrors; or `null` when nothing mirrors it.
  ///
  /// The boxes it stands in mirror it with their content, up to [owner]; one
  /// it is placed against mirrors it across its padding box, and the boxes
  /// between it and that one do not mirror it at all.
  Reflection? of(int node, double originX, double originY, int owner) {
    final writing = engine.writing;
    if (!writing.inUse) return null;
    final arena = engine.arena;
    final position = engine.style(node).position;
    // A fixed box is laid out against the viewport.
    if (position == Kw.fixed) return null;
    final placed = position == Kw.absolute;
    final against = switch (placed) {
      true => writing.containerOf(node),
      false => DocumentArena.noNode,
    };
    var passing = placed;
    var scaleX = 1.0;
    var shiftX = 0.0;
    var scaleY = 1.0;
    var shiftY = 0.0;
    var x = originX;
    var y = originY;
    var cursor = arena.flatParent(node);
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      final meets = cursor == against;
      if (!passing || meets) {
        final (:block, :lines) = engine.mirrorSums(cursor, padding: meets);
        if (lines != null) {
          scaleX = -scaleX;
          shiftX = 2 * x + lines - shiftX;
        }
        if (block != null) {
          scaleY = -scaleY;
          shiftY = 2 * y + block - shiftY;
        }
      }
      if (meets) passing = false;
      if (cursor == owner || writing.isRoot(cursor)) break;
      x -= engine.x(cursor) + engine.store.offsetX[cursor];
      y -= engine.y(cursor) + engine.store.offsetY[cursor];
      cursor = arena.flatParent(cursor);
    }
    if (scaleX == 1 && scaleY == 1) return null;
    return (scaleX: scaleX, shiftX: shiftX, scaleY: scaleY, shiftY: shiftY);
  }
}
