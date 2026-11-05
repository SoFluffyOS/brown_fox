import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/geometry/geometry.dart';
import 'package:fluffy_svg/src/render/svg_basic_shapes.dart';

/// What clip paths and masks need from the renderer drawing them.
abstract interface class SvgMaskingHost {
  DocumentArena get arena;

  /// The style of [node] where it is drawn.
  ComputedStyle styleOf(int node);

  /// The outline of the basic shape [node], `null` for other elements.
  ui.Path? shapeOutline(int node);

  /// The `transform` of [node].
  Affine transformOf(int node);

  /// The box of what [node] draws in its own user space.
  ui.Rect? localBounds(int node);

  /// The element an `href` of [node] names, or [DocumentArena.noNode].
  int referencedBy(int node);

  /// [raw], a length, in user units against [basis] for percentages.
  double parseLength(String raw, double basis);

  double get viewportWidth;
  double get viewportHeight;

  /// Draws the children of [node] as the document draws them.
  void drawChildren(ui.Canvas canvas, int node);

  /// Draws the `<text>` [node] filled with [paint] and nothing else.
  void drawTextSolid(ui.Canvas canvas, int node, ui.Paint paint);
}

/// How an element is clipped: by a path set on the canvas before it is
/// drawn, or by a layer its drawing is masked with after.
sealed class SvgClip {
  const SvgClip();
}

/// No clip, or one that does not resolve: the element is drawn whole.
final class SvgNoClip extends SvgClip {
  const SvgNoClip();
}

/// A clip that is a path in the element's user space.
final class SvgPathClip extends SvgClip {
  const SvgPathClip(this.path);

  final ui.Path path;
}

/// A clip drawn as coverage after the element: text, `<use>` or nested
/// clip paths that a path cannot carry.
final class SvgLayerClip extends SvgClip {
  const SvgLayerClip(this.clipPath, this.element);

  final int clipPath;
  final int element;
}

/// Clip paths and masks as Chrome applies them: `clipPathUnits` and
/// `maskContentUnits` in the bounding box, the transform of the clip path,
/// clip paths on clip paths and on their children (a cycle of them broken
/// where it closes, as Chrome breaks it), `clip-rule`, text in
/// clip paths, a clip path without valid children clipping everything, and
/// masks by luminance (of colors over black, so transparency counts) or
/// alpha within their region.
final class SvgMasking {
  SvgMasking(this.host);

  final SvgMaskingHost host;

  DocumentArena get _arena => host.arena;
  late final AtomTable _atoms = _arena.atoms;
  late final int _clipPathUnits = _atoms.intern('clippathunits');
  late final int _maskUnits = _atoms.intern('maskunits');
  late final int _maskContentUnits = _atoms.intern('maskcontentunits');
  late final int _maskType = _atoms.intern('mask-type');
  late final int _styleAttr = _atoms.intern('style');
  late final int _x = _atoms.intern('x');
  late final int _y = _atoms.intern('y');
  late final int _width = _atoms.intern('width');
  late final int _height = _atoms.intern('height');
  late final int _maskAttr = _atoms.intern('mask');

  static final RegExp _url = RegExp(r'''url\(\s*["']?#([^"')\s]+)["']?\s*\)''');

  /// The element `url(#id)` in [reference] names when its tag is [tag].
  int _target(String reference, String tag) {
    final match = _url.firstMatch(reference);
    if (match == null) return DocumentArena.noNode;
    final target = _arena.elementById(_atoms.intern(match.group(1) ?? ''));
    if (target == DocumentArena.noNode) return target;
    if (_atoms.resolve(_arena.tagAtom[target]) != tag) {
      return DocumentArena.noNode;
    }
    return target;
  }

  int _clipPathOf(ComputedStyle style) {
    final atom = style.rawAtom(Prop.clipPath);
    if (atom < 0) return DocumentArena.noNode;
    return _target(_atoms.resolve(atom), 'clippath');
  }

  /// How [element], styled [style], is clipped.
  SvgClip clipOf(int element, ComputedStyle style) {
    final clipPath = _clipPathOf(style);
    if (clipPath == DocumentArena.noNode) return _shapeClip(element, style);
    // Chrome lays out no clip path that is display: none, and clips by none.
    if (host.styleOf(clipPath).isDisplayNone) return const SvgNoClip();
    final needsLayer =
        _clipPathOf(host.styleOf(clipPath)) != DocumentArena.noNode ||
        _children(clipPath).any(
          (child) =>
              _tag(child) == 'text' ||
              _tag(child) == 'use' ||
              _clipPathOf(host.styleOf(child)) != DocumentArena.noNode,
        );
    if (needsLayer) return SvgLayerClip(clipPath, element);
    final content = _contentMatrix(clipPath, element);
    if (content == null) return SvgPathClip(ui.Path());
    ui.Path? union;
    for (final child in _children(clipPath)) {
      final outline = _outline(child);
      if (outline == null) continue;
      union = switch (union) {
        final existing? => ui.Path.combine(
          ui.PathOperation.union,
          existing,
          outline,
        ),
        null => outline,
      };
    }
    final shape = union ?? ui.Path();
    return SvgPathClip(switch (content.isIdentity) {
      true => shape,
      false => shape.transform(content.toMatrix4()),
    });
  }

  /// The clip of a CSS basic shape `clip-path` gives [element] (see
  /// [svgBasicShape]), or none.
  SvgClip _shapeClip(int element, ComputedStyle style) {
    final atom = style.rawAtom(Prop.clipPath);
    if (atom < 0) return const SvgNoClip();
    final value = _atoms.resolve(atom);
    if (!value.contains('(')) return const SvgNoClip();
    final fill = host.localBounds(element) ?? ui.Rect.zero;
    final stroked = style.kindOf(Prop.stroke) != ValueKind.none;
    final diagonal = math.sqrt(
      (host.viewportWidth * host.viewportWidth +
              host.viewportHeight * host.viewportHeight) /
          2,
    );
    final halfStroke = switch (stroked) {
      true => style.lengthOf(Prop.strokeWidth, diagonal) / 2,
      false => 0.0,
    };
    final shape = svgBasicShape(value.toLowerCase(), (
      fill: fill,
      stroke: fill.inflate(halfStroke),
      view: ui.Rect.fromLTWH(0, 0, host.viewportWidth, host.viewportHeight),
    ), host.parseLength);
    if (shape == null) return const SvgNoClip();
    return SvgPathClip(shape);
  }

  /// The outline [child] of a clip path adds, in the clip path's space.
  ui.Path? _outline(int child) {
    final style = host.styleOf(child);
    if (style.isDisplayNone || !style.isVisible) return null;
    final outline = host.shapeOutline(child);
    if (outline == null) return null;
    final matrix = host.transformOf(child);
    final moved = switch (matrix.isIdentity) {
      true => outline,
      false => outline.transform(matrix.toMatrix4()),
    };
    moved.fillType = _rule(style);
    return moved;
  }

  static ui.PathFillType _rule(ComputedStyle style) =>
      switch (style.keywordOf(Prop.clipRule) == Kw.evenodd) {
        true => ui.PathFillType.evenOdd,
        false => ui.PathFillType.nonZero,
      };

  Iterable<int> _children(int node) sync* {
    var child = _arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      if (_arena.isElement(child)) yield child;
      child = _arena.nextSiblingIdx[child];
    }
  }

  String _tag(int node) => _atoms.resolve(_arena.tagAtom[node]);

  /// The transform from a clip path's contents to the clipped element's
  /// user space: its own transform, and the element's bounding box for
  /// `clipPathUnits="objectBoundingBox"`. `null` when that box is empty.
  Affine? _contentMatrix(int clipPath, int element) {
    var matrix = host.transformOf(clipPath);
    final boxUnits =
        (_arena.attribute(clipPath, _clipPathUnits) ?? '').trim() ==
        'objectBoundingBox';
    if (!boxUnits) return matrix;
    final box = host.localBounds(element);
    if (box == null || box.isEmpty) return null;
    matrix = matrix
        .multiply(Affine.translate(box.left, box.top))
        .multiply(Affine.scale(box.width, box.height));
    return matrix;
  }

  /// Keeps of the layer drawn since the last `saveLayer` what the clip
  /// path [clip] covers, then closes that layer.
  void applyLayerClip(ui.Canvas canvas, SvgLayerClip clip) {
    canvas.saveLayer(null, ui.Paint()..blendMode = ui.BlendMode.dstIn);
    _coverage(canvas, clip.clipPath, clip.element, const {});
    canvas
      ..restore()
      ..restore();
  }

  /// Draws in opaque black what [clipPath] covers for [element]. A clip
  /// path that names one of [within], the clip paths it is part of, or
  /// itself, is clipped by none there, as Chrome draws such a cycle.
  void _coverage(
    ui.Canvas canvas,
    int clipPath,
    int element,
    Set<int> within,
  ) {
    final content = _contentMatrix(clipPath, element);
    if (content == null) return;
    final inside = {...within, clipPath};
    int nested(int node) {
      final named = _clipPathOf(host.styleOf(node));
      if (inside.contains(named)) return DocumentArena.noNode;
      return named;
    }

    final outer = nested(clipPath);
    if (outer != DocumentArena.noNode) canvas.saveLayer(null, ui.Paint());
    canvas.save();
    if (!content.isIdentity) canvas.transform(content.toMatrix4());
    final black = ui.Paint()..color = const ui.Color(0xFF000000);
    for (final child in _children(clipPath)) {
      final own = nested(child);
      if (own != DocumentArena.noNode) canvas.saveLayer(null, ui.Paint());
      _coverChild(canvas, child, black);
      if (own != DocumentArena.noNode) {
        canvas.saveLayer(null, ui.Paint()..blendMode = ui.BlendMode.dstIn);
        _coverage(canvas, own, child, inside);
        canvas
          ..restore()
          ..restore();
      }
    }
    canvas.restore();
    if (outer != DocumentArena.noNode) {
      canvas.saveLayer(null, ui.Paint()..blendMode = ui.BlendMode.dstIn);
      _coverage(canvas, outer, element, inside);
      canvas
        ..restore()
        ..restore();
    }
  }

  void _coverChild(ui.Canvas canvas, int child, ui.Paint black) {
    final style = host.styleOf(child);
    if (style.isDisplayNone || !style.isVisible) return;
    var node = child;
    var matrix = host.transformOf(child);
    if (_tag(child) == 'use') {
      final target = host.referencedBy(child);
      if (target == DocumentArena.noNode) return;
      final kind = _tag(target);
      if (kind != 'text' && host.shapeOutline(target) == null) return;
      final x = host.parseLength(
        _arena.attribute(child, _x) ?? '0',
        host.viewportWidth,
      );
      final y = host.parseLength(
        _arena.attribute(child, _y) ?? '0',
        host.viewportHeight,
      );
      matrix = matrix
          .multiply(Affine.translate(x, y))
          .multiply(host.transformOf(target));
      node = target;
    }
    canvas.save();
    if (!matrix.isIdentity) canvas.transform(matrix.toMatrix4());
    if (_tag(node) == 'text') {
      host.drawTextSolid(canvas, node, black);
    } else if (host.shapeOutline(node) case final outline?) {
      outline.fillType = _rule(style);
      canvas.drawPath(outline, black);
    }
    canvas.restore();
  }

  // ───────────── masks ─────────────

  /// The `<mask>` the `mask` attribute or style of [node] names.
  int maskOf(int node, ComputedStyle style) {
    final attribute = _arena.attribute(node, _maskAttr);
    if (attribute != null) return _target(attribute, 'mask');
    final atom = style.rawAtom(Prop.maskImage);
    if (atom < 0) return DocumentArena.noNode;
    return _target(_atoms.resolve(atom), 'mask');
  }

  bool _alphaMask(int mask) {
    final declared =
        '${_arena.attribute(mask, _maskType) ?? ''} '
                '${_arena.attribute(mask, _styleAttr) ?? ''}'
            .toLowerCase();
    return RegExp(r'mask-type\s*:?\s*alpha').hasMatch(declared) ||
        declared.trim() == 'alpha';
  }

  /// The region of [mask] for [element] in its user space.
  ui.Rect? _maskRegion(int mask, int element) {
    final userUnits =
        (_arena.attribute(mask, _maskUnits) ?? '').trim() == 'userSpaceOnUse';
    if (userUnits) {
      final vw = host.viewportWidth;
      final vh = host.viewportHeight;
      double read(int name, double fallback, double basis) =>
          switch (_arena.attribute(mask, name)) {
            final raw? => host.parseLength(raw, basis),
            null => fallback,
          };
      return ui.Rect.fromLTWH(
        read(_x, -0.1 * vw, vw),
        read(_y, -0.1 * vh, vh),
        read(_width, 1.2 * vw, vw),
        read(_height, 1.2 * vh, vh),
      );
    }
    final box = host.localBounds(element);
    if (box == null || box.isEmpty) return null;
    double fraction(int name, double fallback) {
      final raw = _arena.attribute(mask, name);
      if (raw == null) return fallback;
      if (raw.trim().endsWith('%')) return host.parseLength(raw, 1);
      return double.tryParse(raw.trim()) ?? fallback;
    }

    return ui.Rect.fromLTWH(
      box.left + fraction(_x, -0.1) * box.width,
      box.top + fraction(_y, -0.1) * box.height,
      fraction(_width, 1.2) * box.width,
      fraction(_height, 1.2) * box.height,
    );
  }

  /// Keeps of the layer drawn since the last `saveLayer` what [mask]
  /// lets through for [element], then closes that layer.
  void applyMask(ui.Canvas canvas, int mask, int element, {int depth = 0}) {
    final region = _maskRegion(mask, element);
    final alpha = _alphaMask(mask);
    final paint = ui.Paint()..blendMode = ui.BlendMode.dstIn;
    if (!alpha) {
      paint.colorFilter = const ui.ColorFilter.matrix(<double>[
        0, 0, 0, 0, 0, //
        0, 0, 0, 0, 0,
        0, 0, 0, 0, 0,
        0.2126, 0.7152, 0.0722, 0, 0,
      ]);
    }
    canvas.saveLayer(null, paint);
    if (region != null && !region.isEmpty && depth < 4) {
      // A `mask` on the `<mask>` masks nothing: Chrome applies none.
      canvas.clipRect(region);
      if (!alpha) {
        // Luminance over black counts transparency: a half transparent
        // white lets half through.
        canvas.drawRect(region, ui.Paint()..color = const ui.Color(0xFF000000));
      }
      canvas.save();
      final boxContent =
          (_arena.attribute(mask, _maskContentUnits) ?? '').trim() ==
          'objectBoundingBox';
      final box = host.localBounds(element);
      final drawable = !boxContent || (box != null && !box.isEmpty);
      if (boxContent && box != null && !box.isEmpty) {
        canvas
          ..translate(box.left, box.top)
          ..scale(box.width, box.height);
      }
      if (drawable) host.drawChildren(canvas, mask);
      canvas.restore();
    }
    canvas
      ..restore()
      ..restore();
  }
}
