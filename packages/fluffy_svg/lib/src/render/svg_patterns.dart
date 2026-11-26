import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_svg/src/geometry/geometry.dart';
import 'package:fluffy_svg/src/render/svg_names.dart';

/// What patterns need from the renderer drawing them.
abstract interface class SvgPatternHost {
  DocumentArena get arena;

  /// [raw], a length, in user units against [basis] for percentages.
  double parseLength(String raw, double basis);

  double get viewportWidth;
  double get viewportHeight;

  /// Draws the children of [node] as the document draws them.
  void drawChildren(ui.Canvas canvas, int node);

  /// The transform of the canvas shapes are drawn on now, for the
  /// resolution a tile is drawn at.
  Affine get deviceTransform;

  /// Maps the box `(minX, minY, width, height)` of [node]'s `viewBox` onto
  /// a [width] by [height] viewport, by its `preserveAspectRatio`.
  Affine fitViewBox(
    int node,
    (double, double, double, double) box,
    double width,
    double height,
  );

  /// The `viewBox` of [node], if it has a usable one.
  (double, double, double, double)? viewBoxOf(int node);

  /// The point the `transform-origin` of [node] names, in user units.
  (double, double) transformOriginOf(int node);
}

/// SVG `<pattern>` paint as Chrome draws it: a tile from `x`, `y`, `width`
/// and `height` in `patternUnits`, its content in `patternContentUnits` or
/// fitted by `viewBox`, turned by `patternTransform`, every attribute and
/// the content taken from the patterns `href` names when missing, drawn at
/// the resolution the shape is shown at and repeated.
final class SvgPatterns {
  SvgPatterns(this.host);

  final SvgPatternHost host;

  DocumentArena get _arena => host.arena;
  late final AtomTable _atoms = _arena.atoms;
  late final SvgNames _names = SvgNames.of(_atoms);

  /// The patterns whose tiles are being drawn: one used inside its own
  /// tile paints nothing, as in Chrome.
  final List<int> _drawing = [];

  /// The largest side a tile is drawn with.
  static const int maxTile = 2048;

  int _referenced(int node) {
    final href =
        _arena.attribute(node, _names.href) ??
        _arena.attribute(node, _names.xlinkHref);
    if (href == null || !href.startsWith('#')) return DocumentArena.noNode;
    final target = _arena.elementById(_atoms.intern(href.substring(1)));
    if (target == DocumentArena.noNode) return target;
    if (_atoms.resolve(_arena.tagAtom[target]) != 'pattern') {
      return DocumentArena.noNode;
    }
    return target;
  }

  /// The pattern in [pattern]'s `href` chain that sets [attribute].
  int _with(int pattern, int attribute) {
    var current = pattern;
    for (var hop = 0; hop < 8 && current != DocumentArena.noNode; hop++) {
      if (_arena.hasAttribute(current, attribute)) return current;
      current = _referenced(current);
    }
    return DocumentArena.noNode;
  }

  String? _attribute(int pattern, int attribute) {
    final owner = _with(pattern, attribute);
    if (owner == DocumentArena.noNode) return null;
    return _arena.attribute(owner, attribute);
  }

  /// The pattern in the chain whose children are the content.
  int _content(int pattern) {
    var current = pattern;
    for (var hop = 0; hop < 8 && current != DocumentArena.noNode; hop++) {
      var child = _arena.firstChildIdx[current];
      while (child != DocumentArena.noNode) {
        if (_arena.isElement(child)) return current;
        child = _arena.nextSiblingIdx[child];
      }
      current = _referenced(current);
    }
    return DocumentArena.noNode;
  }

  /// Whether [pattern], in `objectBoundingBox` units, cannot paint a shape
  /// whose box, [bounds], has no width or no height, so the paint's
  /// fallback color is used instead.
  bool needsFallback(int pattern, ui.Rect bounds) =>
      _boxUnits(pattern) && (bounds.width <= 0 || bounds.height <= 0);

  bool _boxUnits(int pattern) =>
      (_attribute(pattern, _names.patternUnits) ?? 'objectBoundingBox')
          .trim() !=
      'userSpaceOnUse';

  /// [turn] about the `transform-origin` of [pattern], in user space.
  Affine _aboutOrigin(int pattern, Affine turn) {
    final (x, y) = host.transformOriginOf(pattern);
    if (x == 0 && y == 0) return turn;
    return Affine.translate(
      x,
      y,
    ).multiply(turn).multiply(Affine.translate(-x, -y));
  }

  /// The shader that paints [pattern] over a shape whose box is [bounds],
  /// or `null` when the pattern paints nothing.
  ui.Shader? shaderFor(
    int pattern,
    ui.Rect bounds, {
    Affine space = Affine.identity,
  }) {
    if (_drawing.contains(pattern) || _drawing.length > 8) return null;
    final boxUnits = _boxUnits(pattern);
    if (boxUnits && (bounds.width <= 0 || bounds.height <= 0)) return null;
    double length(int attribute, double basis, double origin) {
      final raw = _attribute(pattern, attribute);
      if (raw == null) {
        return switch (boxUnits) {
          true => origin,
          false => 0,
        };
      }
      if (!boxUnits) return host.parseLength(raw, basis);
      final fraction = switch (raw.trim().endsWith('%')) {
        true => host.parseLength(raw, 1),
        false => double.tryParse(raw.trim()) ?? 0,
      };
      return origin + fraction * basis;
    }

    final tile = switch (boxUnits) {
      true => ui.Rect.fromLTWH(
        length(_names.x, bounds.width, bounds.left),
        length(_names.y, bounds.height, bounds.top),
        length(_names.width, bounds.width, 0),
        length(_names.height, bounds.height, 0),
      ),
      false => ui.Rect.fromLTWH(
        length(_names.x, host.viewportWidth, 0),
        length(_names.y, host.viewportHeight, 0),
        length(_names.width, host.viewportWidth, 0),
        length(_names.height, host.viewportHeight, 0),
      ),
    };
    if (tile.width <= 0 || tile.height <= 0) return null;
    final content = _content(pattern);
    if (content == DocumentArena.noNode) return null;
    final transform = space.multiply(
      switch (_attribute(pattern, _names.patternTransform)) {
        final raw? => _aboutOrigin(pattern, Affine.parseAttribute(raw)),
        null => Affine.identity,
      },
    );
    final device = host.deviceTransform.multiply(transform);
    final scaleX = math.sqrt(device.a * device.a + device.b * device.b);
    final scaleY = math.sqrt(device.c * device.c + device.d * device.d);
    if (scaleX <= 0 || scaleY <= 0) return null;
    final pixelsWide = (tile.width * scaleX).ceil().clamp(1, maxTile);
    final pixelsHigh = (tile.height * scaleY).ceil().clamp(1, maxTile);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..scale(pixelsWide / tile.width, pixelsHigh / tile.height);
    final viewBoxOwner = _with(pattern, _names.viewBox);
    final box = switch (viewBoxOwner) {
      DocumentArena.noNode => null,
      final owner => host.viewBoxOf(owner),
    };
    if (box != null) {
      final aspectOwner = switch (_with(pattern, _names.preserveAspectRatio)) {
        DocumentArena.noNode => viewBoxOwner,
        final owner => owner,
      };
      canvas.transform(
        host.fitViewBox(aspectOwner, box, tile.width, tile.height).toMatrix4(),
      );
    } else if ((_attribute(pattern, _names.patternContentUnits) ?? '').trim() ==
        'objectBoundingBox') {
      canvas.scale(bounds.width, bounds.height);
    }
    _drawing.add(pattern);
    try {
      host.drawChildren(canvas, content);
    } finally {
      _drawing.removeLast();
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(pixelsWide, pixelsHigh);
    picture.dispose();
    final placement = transform
        .multiply(Affine.translate(tile.left, tile.top))
        .multiply(
          Affine.scale(tile.width / pixelsWide, tile.height / pixelsHigh),
        );
    return ui.ImageShader(
      image,
      ui.TileMode.repeated,
      ui.TileMode.repeated,
      placement.toMatrix4(),
      filterQuality: ui.FilterQuality.medium,
    );
  }
}
