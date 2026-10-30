import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/transform_list.dart';
import 'package:fluffy_render/src/layout/transform_matrix.dart';
import 'package:fluffy_render/src/layout/transform_style.dart';

/// How a box stands in 3D, as painting, hit testing and geometry read it:
/// the perspective its parent sees it through, and whether it shares its
/// parent's 3D space (`transform-style: preserve-3d`) or is drawn flat into
/// the parent's plane.
final class ThreeDSpace {
  ThreeDSpace(this.engine);

  final LayoutEngine engine;

  /// Whether the page uses anything that needs this: a perspective, a
  /// shared 3D space or a hidden back face. A page without them treats each
  /// transform on its own.
  bool get inUse => engine.styles.uses3D;

  int _parentElement(int node) {
    final arena = engine.arena;
    final parent = arena.flatParent(node);
    if (parent == DocumentArena.noNode || !arena.isElement(parent)) {
      return DocumentArena.noNode;
    }
    return parent;
  }

  /// Whether [node] is drawn in its parent's 3D space instead of flat into
  /// the parent's plane.
  bool sharesParentSpace(int node) {
    final parent = _parentElement(node);
    if (parent == DocumentArena.noNode) return false;
    return engine.style(parent).keeps3D;
  }

  /// The perspective the parent of [node] sees it through, about the
  /// parent's `perspective-origin`, with the parent's border box at
  /// ([parentLeft], [parentTop]); `null` when the parent sets none.
  TransformMatrix? perspectiveOver(
    int node,
    double parentLeft,
    double parentTop,
  ) {
    final parent = _parentElement(node);
    if (parent == DocumentArena.noNode) return null;
    final style = engine.style(parent);
    if (!style.hasPerspective) return null;
    final (originX, originY) = style.perspectiveOrigin(
      engine.arena.atoms,
      engine.width(parent),
      engine.height(parent),
    );
    return TransformStyle.aboutPoint(
      TransformMatrix.perspective(style.pxOf(Prop.perspective)),
      parentLeft + originX,
      parentTop + originY,
    );
  }

  /// The matrix that places the border box of [node] at ([left], [top]),
  /// [width] by [height], in its parent's space: the parent's perspective
  /// after the box's own transform; `null` when there is neither.
  TransformMatrix? boxMatrix(
    int node,
    ComputedStyle style, {
    required double left,
    required double top,
    required double width,
    required double height,
    required double parentLeft,
    required double parentTop,
    TransformList? animated,
  }) {
    final transformed = style.hasTransform || animated != null;
    final own = switch (transformed) {
      true => style.boxTransform(
        engine.arena.atoms,
        left: left,
        top: top,
        width: width,
        height: height,
        rootFontSize: engine.rootFontSize,
        animated: animated,
      ),
      false => null,
    };
    final perspective = perspectiveOver(node, parentLeft, parentTop);
    if (perspective == null) return own;
    return switch (own) {
      final TransformMatrix matrix => perspective.multiply(matrix),
      null => perspective,
    };
  }

  /// Whether anything 3D reaches [node]: it keeps or hides in 3D, or its
  /// parent gives it a perspective or a 3D space. Such a box is painted
  /// whole each frame, as its looks follow its ancestors' turns.
  bool touches(int node, ComputedStyle style) {
    if (style.keeps3D || style.hidesBackface) return true;
    final parent = _parentElement(node);
    if (parent == DocumentArena.noNode) return false;
    final parentStyle = engine.style(parent);
    return parentStyle.keeps3D || parentStyle.hasPerspective;
  }

  /// How near the viewer the center of [node] stands in a shared 3D space
  /// whose matrix up to the box's parent is [space], with the parent's
  /// border box at ([parentLeft], [parentTop]): larger is nearer. Boxes of
  /// one 3D space are drawn far to near.
  double depthIn(
    TransformMatrix space,
    int node,
    double parentLeft,
    double parentTop,
  ) {
    final style = engine.style(node);
    final store = engine.store;
    final left = parentLeft + engine.x(node) + store.offsetX[node];
    final top = parentTop + engine.y(node) + store.offsetY[node];
    final width = engine.width(node);
    final height = engine.height(node);
    final placed = boxMatrix(
      node,
      style,
      left: left,
      top: top,
      width: width,
      height: height,
      parentLeft: parentLeft,
      parentTop: parentTop,
      animated: engine.animated.of(node)?.transform,
    );
    final matrix = switch (placed) {
      final TransformMatrix own => space.multiply(own),
      null => space,
    };
    return depthOf(matrix, left + width / 2, top + height / 2);
  }

  /// How near the viewer the point ([x], [y]) of a plane drawn through
  /// [matrix] stands: larger is nearer.
  static double depthOf(TransformMatrix matrix, double x, double y) {
    final (_, _, z, w) = matrix.map(x, y, 0, 1);
    if (w.abs() < 1e-9) return z * 1e9;
    return z / w;
  }
}
