import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/geometry/geometry.dart';
import 'package:fluffy_svg/src/parser/parser.dart';
import 'package:fluffy_svg/src/render/svg_attribute_cache.dart';
import 'package:fluffy_svg/src/render/svg_broken_image.dart';
import 'package:fluffy_svg/src/render/svg_embedded.dart';
import 'package:fluffy_svg/src/render/svg_filter.dart';
import 'package:fluffy_svg/src/render/svg_gradients.dart';
import 'package:fluffy_svg/src/render/svg_instance_styles.dart';
import 'package:fluffy_svg/src/render/svg_markers.dart';
import 'package:fluffy_svg/src/render/svg_masking.dart';
import 'package:fluffy_svg/src/render/svg_patterns.dart';
import 'package:fluffy_svg/src/render/svg_text_layout.dart';
import 'package:fluffy_svg/src/text/text.dart';

/// Draws the SVG elements of a styled arena onto a canvas: shapes and paths,
/// groups with transforms, opacity and clip paths, linear and radial
/// gradients, `use` and `symbol`, and plain text. Colors and strokes come
/// from the cascade, so classes, `<style>` and inheritance all apply.
final class SvgRenderer
    implements
        SvgTextHost,
        SvgFilterHost,
        SvgMaskingHost,
        SvgPatternHost,
        SvgGradientHost,
        SvgMarkerHost {
  SvgRenderer({
    required this.arena,
    required StyleEngine styles,
    this.text,
    this.embeds,
    this.foreignContent,
    this.mayBlend = true,
    this.instances,
    bool customProperties = true,
  }) : _pool = styles.pool,
       _preStyled = false,
       _customProperties = customProperties,
       _makeStyles = (() => styles);

  /// A renderer of a document whose elements were given their styles from
  /// [pool] without a cascade (see `SvgStyleMemo`): [styles] makes the
  /// style engine only when drawing needs one, for a copy `<use>` shows
  /// whose style [instances] does not keep. [customProperties] is false
  /// when no element declares any.
  SvgRenderer.preStyled({
    required this.arena,
    required StylePool pool,
    required StyleEngine Function() styles,
    bool customProperties = true,
    this.instances,
    this.text,
    this.embeds,
    this.mayBlend = true,
  }) : _pool = pool,
       _preStyled = true,
       _customProperties = customProperties,
       _makeStyles = styles,
       foreignContent = null;

  /// Where the styles of copies are kept, for a document without custom
  /// properties, whose copies' styles follow from where their elements
  /// stand and what they inherit.
  final SvgInstanceStyles? instances;

  final StylePool _pool;
  final bool _preStyled;
  final bool _customProperties;
  final StyleEngine Function() _makeStyles;

  /// False when no element of the document can have a `mix-blend-mode`,
  /// as a standalone file that never names it: the picture then needs no
  /// group of its own, and finding that out styles every element, even
  /// those in `<defs>` that are never drawn.
  final bool mayBlend;

  /// Where `<image>` finds the pictures it shows; none are shown without.
  final SvgEmbeds? embeds;

  /// Paints the HTML content of the `<foreignObject>` [node], laid out by
  /// the page, with its box's corner at the origin of [canvas]; standalone
  /// pictures, which have no page to lay it out, draw none.
  final void Function(ui.Canvas canvas, int node)? foreignContent;

  @override
  final DocumentArena arena;

  /// The style engine of the document, made when first read by a renderer
  /// of a document styled without one.
  late final StyleEngine styles = _makeStyles();
  @override
  final SvgTextStyler? text;

  late final SvgTextLayout _textLayout = SvgTextLayout(this);
  late final SvgFilterEffect _filters = SvgFilterEffect(this);
  late final SvgMasking _masking = SvgMasking(this);
  late final SvgPatterns _patterns = SvgPatterns(this);
  late final SvgGradients _gradients = SvgGradients(this);
  late final SvgMarkers _markers = SvgMarkers(this);

  /// Draws the markers of the shape [node], when its style asks for them.
  void _drawMarkers(ui.Canvas canvas, int node, ComputedStyle style) {
    if (!_markers.hasMarkers(style)) return;
    final sink = SvgVertexSink();
    switch (_atoms.resolve(arena.tagAtom[node])) {
      case 'path':
        SvgPathParser.parseInto(arena.attribute(node, _d) ?? '', sink);
      case 'line':
        sink
          ..command()
          ..moveTo(
            _length(node, _x1, _viewportWidth),
            _length(node, _y1, _viewportHeight),
          )
          ..command()
          ..lineTo(
            _length(node, _x2, _viewportWidth),
            _length(node, _y2, _viewportHeight),
          );
      case 'polyline' || 'polygon':
        final numbers = _pointsOf(node);
        for (var index = 0; index + 1 < numbers.length; index += 2) {
          sink.command();
          switch (index == 0) {
            case true:
              sink.moveTo(numbers[0], numbers[1]);
            case false:
              sink.lineTo(numbers[index], numbers[index + 1]);
          }
        }
        if (_atoms.resolve(arena.tagAtom[node]) == 'polygon') {
          sink
            ..command()
            ..close();
        }
      default:
        return;
    }
    final outerContext = _paintContext;
    _paintContext = _PaintContext(style, outerContext);
    _markers.draw(canvas, style, sink.vertices, _strokeWidthOf(style));
    _paintContext = outerContext;
  }

  /// The canvas shapes are being drawn on, whose transform sets the
  /// resolution patterns are drawn at.
  ui.Canvas? _activeCanvas;

  /// Whether drawing read the resolution of the canvas it drew on, as
  /// filters and pattern tiles do, which are rasterized at it: a picture
  /// recorded so cannot be scaled.
  bool readsResolution = false;

  /// Whether a filter primitive was drawn before its shader arrived.
  bool waitsForShaders = false;

  @override
  void shadersMissing() => waitsForShaders = true;

  @override
  Affine get deviceTransform {
    readsResolution = true;
    if (_recordingCopies > 0) _copyReadsPlace = true;
    final canvas = _activeCanvas;
    if (canvas == null) return Affine.identity;
    final m = canvas.getTransform();
    return Affine(m[0], m[1], m[4], m[5], m[12], m[13]);
  }

  @override
  Affine fitViewBox(
    int node,
    (double, double, double, double) box,
    double width,
    double height,
  ) => _fitted(node, box, width, height);

  @override
  (double, double, double, double)? viewBoxOf(int node) => _box(node);

  @override
  ui.Path? shapeOutline(int node) => switch (_atoms.resolve(
    arena.tagAtom[node],
  )) {
    'line' => _line(node),
    _ => _shapePath(node),
  };

  @override
  Affine transformOf(int node) => _matrixOf(node, styleOf(node));

  @override
  int referencedBy(int node) => _referenced(node);

  @override
  void drawChildren(ui.Canvas canvas, int node) {
    if (_depth > 24) return;
    _depth++;
    final outer = _copyParent;
    final active = _activeCanvas;
    _copyParent = null;
    _children(canvas, node);
    _depth--;
    _copyParent = outer;
    // A pattern's tile is drawn on a canvas of its own, ended once drawn:
    // the shape it paints goes on reading the canvas it is drawn on.
    _activeCanvas = active;
  }

  @override
  SvgEmbedded? pictureAt(String href) => embeds?.lookup(href);

  @override
  int elementById(String id) => arena.elementById(_atoms.intern(id));

  @override
  void drawReferenced(ui.Canvas canvas, int node) {
    if (_depth > 24) return;
    _depth++;
    final outer = _copyParent;
    final active = _activeCanvas;
    _copyParent = null;
    _element(canvas, node);
    _depth--;
    _copyParent = outer;
    _activeCanvas = active;
  }

  @override
  void drawTextSolid(ui.Canvas canvas, int node, ui.Paint paint) =>
      _textLayout.draw(canvas, node, styleOf(node), solid: paint);

  @override
  ui.Rect? localBounds(int node) {
    final savedWidth = _viewportWidth;
    final savedHeight = _viewportHeight;
    try {
      return _ownExtent(node, Affine.identity);
    } finally {
      _viewportWidth = savedWidth;
      _viewportHeight = savedHeight;
    }
  }

  /// [localBounds] of [node] as it reads now, worked out when first asked:
  /// most copies a `<use>` shows never paint with their context's paint
  /// servers, and the box of each would cost as much as drawing it.
  ui.Rect? Function() _boundsLater(int node) {
    final width = _viewportWidth;
    final height = _viewportHeight;
    final depth = _depth;
    return () {
      final savedWidth = _viewportWidth;
      final savedHeight = _viewportHeight;
      final savedDepth = _depth;
      _viewportWidth = width;
      _viewportHeight = height;
      _depth = depth;
      try {
        return _ownExtent(node, Affine.identity);
      } finally {
        _viewportWidth = savedWidth;
        _viewportHeight = savedHeight;
        _depth = savedDepth;
      }
    };
  }

  @override
  ComputedStyle styleOf(int node) => switch (_preStyled) {
    true => _pool[arena.styleId[node]],
    false => styles.styleOf(node),
  };

  @override
  (double, double) transformOriginOf(int node) {
    final style = styleOf(node);
    final origin = style.rawAtom(Prop.transformOrigin);
    if (origin < 0) return (0, 0);
    return _origin(_atoms.resolve(origin), _referenceBox(node, style));
  }

  @override
  ui.Paint? paintFor(
    ComputedStyle style,
    int prop,
    double opacity,
    ui.Rect bounds,
  ) => _paintFor(style, prop, opacity, bounds);

  @override
  double parseLength(String raw, double basis) => _parseLength(raw, basis);

  @override
  double lengthIn(String raw, double basis, int element) {
    final outer = _lengthStyle;
    _lengthStyle = styleOf(element);
    final length = _parseLength(raw, basis);
    _lengthStyle = outer;
    return length;
  }

  @override
  ui.Path? textPathOf(int textPath) {
    // Its own `path`, as far as it is valid, comes before the one it
    // names.
    if (arena.attribute(textPath, _pathTag) case final data?) {
      final own = SvgPathParser.parse(data);
      if (own.computeMetrics().any((segment) => segment.length > 0)) {
        return own;
      }
    }
    final target = _referenced(textPath);
    // Chrome lays text along a <path> alone.
    if (target == DocumentArena.noNode || arena.tagAtom[target] != _pathTag) {
      return null;
    }
    final shape = _pathOf(target);
    // The path is laid in the user space of the text, through its own
    // transform.
    final turn = _matrixOf(target, styleOf(target));
    if (turn.isIdentity) return shape;
    return shape.transform(turn.toMatrix4());
  }

  @override
  double? authorLengthOf(int textPath) {
    final target = _referenced(textPath);
    if (target == DocumentArena.noNode) return null;
    final raw = arena.attribute(target, _pathLength);
    final length = double.tryParse(raw?.trim() ?? '');
    if (length == null || length <= 0) return null;
    return length;
  }

  @override
  double get viewportWidth => _viewportWidth;

  @override
  double get viewportHeight => _viewportHeight;

  late final SvgAttributeCache _kept = SvgAttributeCache(arena);

  /// Path data read into numbers before drawing, by element (see
  /// [readPaths]), each dropped as its path is made.
  Map<int, SvgPathData>? _readPaths;
  var _readPathsVersion = -1;

  /// The boxes of paths made from [SvgPathData], so drawing does not ask
  /// the engine for them.
  final Expando<ui.Rect> _knownBounds = Expando();

  /// Gives the path data of `<path>` elements read into numbers beforehand,
  /// as a document parsed on another isolate brings it: drawing makes
  /// their paths from it instead of parsing their `d` again, while the
  /// document's attributes stay as they are.
  void readPaths(Map<int, SvgPathData> paths) {
    _readPaths = paths;
    _readPathsVersion = arena.attributeVersion;
  }

  /// How many references (`<use>`, a pattern's tile, a mask, a marker, an
  /// element a filter images) the element drawn now is reached through:
  /// a loop the checks for cycles miss stops after 24.
  int _depth = 0;

  /// How deep the element drawn now stands in the elements drawn.
  int _nesting = 0;

  /// The deepest elements are drawn: Chrome's XML parser reads no deeper.
  static const int maxNesting = SvgXmlParser.maxDepth;

  late final AtomTable _atoms = arena.atoms;
  late final int _viewBox = _atoms.intern('viewbox');
  late final int _preserve = _atoms.intern('preserveaspectratio');
  late final int _x = _atoms.intern('x');
  late final int _y = _atoms.intern('y');
  late final int _width = _atoms.intern('width');
  late final int _height = _atoms.intern('height');
  late final int _cx = _atoms.intern('cx');
  late final int _cy = _atoms.intern('cy');
  late final int _r = _atoms.intern('r');
  late final int _rx = _atoms.intern('rx');
  late final int _ry = _atoms.intern('ry');
  late final int _x1 = _atoms.intern('x1');
  late final int _y1 = _atoms.intern('y1');
  late final int _x2 = _atoms.intern('x2');
  late final int _y2 = _atoms.intern('y2');
  late final int _points = _atoms.intern('points');
  late final int _d = _atoms.intern('d');
  late final int _transform = _atoms.intern('transform');
  late final int _href = _atoms.intern('href');
  late final int _pathLength = _atoms.intern('pathlength');

  /// The atom of `path`, the element and the `<textPath>` attribute.
  late final int _pathTag = _atoms.intern('path');
  late final int _xlinkHref = _atoms.intern('xlink:href');

  /// Paints the `<svg>` element [svg] into [dest].
  ///
  /// A host that applies the root's `opacity` to its box itself, as a page
  /// does to an inline `<svg>`, passes false for [opacity].
  void paint(
    ui.Canvas canvas,
    int svg,
    ui.Rect dest, {
    String? aspect,
    bool opacity = true,
  }) {
    if (dest.width <= 0 || dest.height <= 0) return;
    canvas.save();
    canvas.clipRect(dest);
    final (fit, width, height) = viewportOf(svg, dest, aspect: aspect);
    if (!fit.isIdentity) canvas.transform(fit.toMatrix4());
    paintContent(canvas, svg, width, height, opacity: opacity);
    canvas.restore();
  }

  /// How the `<svg>` element [svg] drawn into [dest] maps its user space
  /// onto the canvas (its `viewBox` fitted by its `preserveAspectRatio`,
  /// or [aspect] in its place), and the width and height of its viewport
  /// in user space, which percentages read.
  (Affine, double, double) viewportOf(
    int svg,
    ui.Rect dest, {
    String? aspect,
  }) {
    _aspectOverride = switch (aspect) {
      final value? => (svg, value),
      null => null,
    };
    final box = _box(svg);
    if (box == null) {
      return (
        Affine.translate(dest.left, dest.top),
        dest.width,
        dest.height,
      );
    }
    final (minX, minY, boxWidth, boxHeight) = box;
    final (align, slice) = _aspect(svg);
    var scaleX = dest.width / boxWidth;
    var scaleY = dest.height / boxHeight;
    if (align != null) {
      final scale = switch (slice) {
        true => math.max(scaleX, scaleY),
        false => math.min(scaleX, scaleY),
      };
      scaleX = scale;
      scaleY = scale;
    }
    final spareX = dest.width - boxWidth * scaleX;
    final spareY = dest.height - boxHeight * scaleY;
    final offsetX = switch (align) {
      (final horizontal, _)? => spareX * horizontal,
      null => 0.0,
    };
    final offsetY = switch (align) {
      (_, final vertical)? => spareY * vertical,
      null => 0.0,
    };
    final fit = Affine(
      scaleX,
      0,
      0,
      scaleY,
      dest.left + offsetX - minX * scaleX,
      dest.top + offsetY - minY * scaleY,
    );
    return (fit, boxWidth, boxHeight);
  }

  /// Paints what the `<svg>` element [svg] holds in its own user space,
  /// with its own clip, mask, opacity and filter, in a viewport [width] by
  /// [height] (see [viewportOf]).
  void paintContent(
    ui.Canvas canvas,
    int svg,
    double width,
    double height, {
    bool opacity = true,
  }) {
    _viewportWidth = width;
    _viewportHeight = height;
    _depth = 0;
    _nesting = 0;
    _root = svg;
    if (_painting == 0) {
      _drawn = 0;
      _outerWidth = width;
      _outerHeight = height;
      _textLayout.keepsLayouts = true;
    }
    _painting++;
    try {
      _paintRoot(canvas, svg, opacity: opacity);
    } finally {
      _painting--;
      if (_painting == 0) _forgetInstances();
    }
  }

  /// How deep [paintContent] calls are nested, as an `<feImage>` or a
  /// pattern draws more of the document while it is drawn.
  var _painting = 0;

  void _paintRoot(ui.Canvas canvas, int svg, {required bool opacity}) {
    canvas.save();
    // The root's own clip, mask, opacity and filter apply to the picture.
    final rootStyle = styleOf(svg);
    final clip = _masking.clipOf(svg, rootStyle);
    if (clip case SvgPathClip(:final path)) canvas.clipPath(path);
    // The picture is a group of its own: what blends in it blends with the
    // picture, not with what it is drawn over.
    final blends = _blendsInside(svg);
    if (blends) canvas.saveLayer(null, ui.Paint());
    final rootOpacity = switch (opacity) {
      true => rootStyle.opacity,
      false => 1.0,
    };
    if (rootOpacity < 1) {
      canvas.saveLayer(
        null,
        ui.Paint()..color = ui.Color.fromRGBO(0, 0, 0, rootOpacity),
      );
    }
    final mask = _masking.maskOf(svg, rootStyle);
    if (mask != DocumentArena.noNode) canvas.saveLayer(null, ui.Paint());
    if (clip is SvgLayerClip) canvas.saveLayer(null, ui.Paint());
    _drawFiltered(
      canvas,
      svg,
      rootStyle,
      _filterOf(rootStyle),
      (target) => _children(target, svg),
    );
    if (clip case final SvgLayerClip layer) {
      _masking.applyLayerClip(canvas, layer);
    }
    if (mask != DocumentArena.noNode) _masking.applyMask(canvas, mask, svg);
    if (rootOpacity < 1) canvas.restore();
    if (blends) canvas.restore();
    canvas.restore();
  }

  /// The `transform` of the root [svg] shown in [box], about its
  /// `transform-origin` in the box, its middle by default, as the box of an
  /// outer `<svg>` is transformed.
  Affine rootTransform(int svg, ui.Rect box) {
    final style = styleOf(svg);
    final turn = _ownTransform(svg, style);
    if (turn.isIdentity) return turn;
    final savedWidth = _viewportWidth;
    final savedHeight = _viewportHeight;
    _viewportWidth = box.width;
    _viewportHeight = box.height;
    final origin = style.rawAtom(Prop.transformOrigin);
    final (x, y) = switch (origin < 0) {
      true => (box.width / 2, box.height / 2),
      false => _origin(_atoms.resolve(origin), ui.Offset.zero & box.size),
    };
    _viewportWidth = savedWidth;
    _viewportHeight = savedHeight;
    return Affine.translate(
      box.left + x,
      box.top + y,
    ).multiply(turn).multiply(Affine.translate(-box.left - x, -box.top - y));
  }

  /// The `background-color` of the root [svg], when it has one that shows.
  ui.Color? rootBackground(int svg) {
    final style = styleOf(svg);
    if (style.kindOf(Prop.backgroundColor) != ValueKind.color) return null;
    final color = style.numberOf(Prop.backgroundColor).toInt();
    if ((color >>> 24) == 0) return null;
    return ui.Color(color);
  }

  /// The blend mode `mix-blend-mode` gives [style], or `null` for `normal`.
  ui.BlendMode? _blendOf(ComputedStyle style) {
    final atom = style.rawAtom(Prop.mixBlendMode);
    if (atom < 0) return null;
    return switch (_atoms.resolve(atom).trim().toLowerCase()) {
      'multiply' => ui.BlendMode.multiply,
      'screen' => ui.BlendMode.screen,
      'overlay' => ui.BlendMode.overlay,
      'darken' => ui.BlendMode.darken,
      'lighten' => ui.BlendMode.lighten,
      'color-dodge' => ui.BlendMode.colorDodge,
      'color-burn' => ui.BlendMode.colorBurn,
      'hard-light' => ui.BlendMode.hardLight,
      'soft-light' => ui.BlendMode.softLight,
      'difference' => ui.BlendMode.difference,
      'exclusion' => ui.BlendMode.exclusion,
      'hue' => ui.BlendMode.hue,
      'saturation' => ui.BlendMode.saturation,
      'color' => ui.BlendMode.color,
      'luminosity' => ui.BlendMode.luminosity,
      'plus-lighter' => ui.BlendMode.plus,
      _ => null,
    };
  }

  bool _isolates(ComputedStyle style) {
    final atom = style.rawAtom(Prop.isolation);
    return atom >= 0 && _atoms.resolve(atom).trim().toLowerCase() == 'isolate';
  }

  /// Whether an element under [svg] blends with its backdrop.
  bool _blendsInside(int svg) {
    if (!mayBlend) return false;
    for (final node in arena.descendants(svg)) {
      if (!arena.isElement(node)) continue;
      if (_blendOf(styleOf(node)) != null) return true;
    }
    return false;
  }

  double _viewportWidth = 100;
  double _viewportHeight = 100;

  /// The box [target], an element inside the `<svg>` element [svg] drawn
  /// into [dest], covers on the page, as `getBoundingClientRect()` reads it:
  /// the bounds of [cornersOf]. `null` when it is not shown.
  ui.Rect? boundsOf(int svg, ui.Rect dest, int target) {
    final corners = cornersOf(svg, dest, target);
    if (corners == null) return null;
    return ui.Rect.fromLTRB(
      corners.map((corner) => corner.$1).reduce(math.min),
      corners.map((corner) => corner.$2).reduce(math.min),
      corners.map((corner) => corner.$1).reduce(math.max),
      corners.map((corner) => corner.$2).reduce(math.max),
    );
  }

  /// The corners, on the page, of the bounding box of [target], an element
  /// inside the `<svg>` element [svg] drawn into [dest]: its box in its own
  /// user space (its geometry without stroke, or the boxes of what it holds
  /// through their transforms), carried by every transform on the way, as
  /// Chrome maps an SVG element's box for `getBoundingClientRect()`.
  /// `null` when it is not shown.
  List<(double, double)>? cornersOf(int svg, ui.Rect dest, int target) {
    final placed = placeOf(svg, dest, target);
    if (placed == null) return null;
    final (matrix, placedBox) = placed;
    // What draws nothing is a point at its user space's origin, as Chrome
    // measures an empty group.
    final box = placedBox ?? ui.Rect.zero;
    return [
      matrix.apply(box.left, box.top),
      matrix.apply(box.right, box.top),
      matrix.apply(box.right, box.bottom),
      matrix.apply(box.left, box.bottom),
    ];
  }

  /// Where [target], an element inside the `<svg>` element [svg] drawn
  /// into [dest], stands: the matrix from its user space, its own transform
  /// applied, to the page, and its bounding box in that space (`null` when
  /// it draws nothing). `null` when it is not shown. An `<svg>` with no
  /// area maps no viewBox: what it holds is measured in its user units from
  /// its corner, as Chrome measures it.
  (Affine, ui.Rect?)? placeOf(int svg, ui.Rect dest, int target) {
    final empty = dest.width <= 0 || dest.height <= 0;
    final chain = <int>[];
    var cursor = target;
    while (cursor != svg) {
      if (cursor == DocumentArena.noNode) return null;
      chain.add(cursor);
      cursor = arena.parentIdx[cursor];
    }
    if (!arena.isElement(target)) return null;
    // What an element that draws nothing itself holds, such as a `<defs>`,
    // is not shown where it stands.
    for (final node in chain) {
      if (_hidden.contains(_atoms.resolve(arena.tagAtom[node]))) return null;
    }
    if (styleOf(target).isDisplayNone) return null;
    final savedWidth = _viewportWidth;
    final savedHeight = _viewportHeight;
    var matrix = Affine.translate(dest.left, dest.top);
    _viewportWidth = dest.width;
    _viewportHeight = dest.height;
    if (_box(svg) case final box? when !empty) {
      matrix = matrix.multiply(_fitted(svg, box, dest.width, dest.height));
      _viewportWidth = box.$3;
      _viewportHeight = box.$4;
    }
    try {
      for (var index = chain.length - 1; index >= 0; index--) {
        matrix = _enter(matrix, chain[index]);
      }
      _placedOnPage = matrix;
      return (matrix, _ownExtent(target, Affine.identity));
    } finally {
      _placedOnPage = null;
      _viewportWidth = savedWidth;
      _viewportHeight = savedHeight;
    }
  }

  /// The box a `<foreignObject>` [node] lays out its content in, in its
  /// user space, `null` when it is empty: its `x`, `y`, `width` and
  /// `height`, percentages of the viewport.
  ui.Rect? _foreignBox(int node) {
    final width = _length(node, _width, _viewportWidth);
    final height = _length(node, _height, _viewportHeight);
    if (width <= 0 || height <= 0) return null;
    return ui.Rect.fromLTWH(
      _length(node, _x, _viewportWidth),
      _length(node, _y, _viewportHeight),
      width,
      height,
    );
  }

  /// [outer] with the transform of [node] applied, and an inner `<svg>`'s
  /// viewport, whose size its children's percentages then read.
  Affine _enter(Affine outer, int node) {
    var matrix = outer.multiply(_matrixOf(node, styleOf(node)));
    if (_atoms.resolve(arena.tagAtom[node]) != 'svg') return matrix;
    final width = _length(node, _width, _viewportWidth, _viewportWidth);
    final height = _length(node, _height, _viewportHeight, _viewportHeight);
    matrix = matrix.multiply(
      Affine.translate(
        _length(node, _x, _viewportWidth),
        _length(node, _y, _viewportHeight),
      ),
    );
    if (_box(node) case final box?) {
      matrix = matrix.multiply(_fitted(node, box, width, height));
      _viewportWidth = box.$3;
      _viewportHeight = box.$4;
    }
    return matrix;
  }

  /// The page box of [node] and what it holds under [outer], its own
  /// transform not yet applied.
  ui.Rect? _extent(int node, Affine outer) {
    if (!arena.isElement(node)) return null;
    final name = _atoms.resolve(arena.tagAtom[node]);
    if (_hidden.contains(name)) return null;
    if (styleOf(node).isDisplayNone) return null;
    final savedWidth = _viewportWidth;
    final savedHeight = _viewportHeight;
    final matrix = _enter(outer, node);
    try {
      return _ownExtent(node, matrix);
    } finally {
      _viewportWidth = savedWidth;
      _viewportHeight = savedHeight;
    }
  }

  /// The box of what the `<symbol>` [symbol] holds, shown by the `<use>`
  /// [use] at [placed]: fitted into the size of the `<use>`, the whole
  /// viewport where it sets none, as it is drawn.
  ui.Rect? _symbolExtent(int use, int symbol, Affine placed) {
    if (styleOf(symbol).isDisplayNone) return null;
    final width = _length(use, _width, _viewportWidth, _viewportWidth);
    final height = _length(use, _height, _viewportHeight, _viewportHeight);
    final savedWidth = _viewportWidth;
    final savedHeight = _viewportHeight;
    var matrix = placed.multiply(_matrixOf(symbol, styleOf(symbol)));
    if (_box(symbol) case final box?) {
      matrix = matrix.multiply(_fitted(symbol, box, width, height));
      _viewportWidth = box.$3;
      _viewportHeight = box.$4;
    }
    try {
      ui.Rect? union;
      var child = arena.firstChildIdx[symbol];
      while (child != DocumentArena.noNode) {
        if (_extent(child, matrix) case final rect?) {
          union = union?.expandToInclude(rect) ?? rect;
        }
        child = arena.nextSiblingIdx[child];
      }
      return union;
    } finally {
      _viewportWidth = savedWidth;
      _viewportHeight = savedHeight;
    }
  }

  /// The `<text>` [node] lies in, or [DocumentArena.noNode].
  int _enclosingText(int node) {
    var cursor = arena.parentIdx[node];
    while (cursor != DocumentArena.noNode) {
      if (arena.tagAtom[cursor] == _textTag) return cursor;
      cursor = arena.parentIdx[cursor];
    }
    return DocumentArena.noNode;
  }

  late final int _textTag = _atoms.intern('text');

  /// The matrix from the user space of the element whose box [placeOf] is
  /// working out to the page, or `null` outside it: the boxes of what it
  /// holds are taken in that space, and text among them is measured at the
  /// size it is drawn at on the page.
  Affine? _placedOnPage;

  /// How many times its user units text under [matrix], in the space of
  /// [_placedOnPage], is drawn on the page; 1 outside [placeOf].
  double _textScale(Affine matrix) => switch (_placedOnPage) {
    final page? => _screenScale(page.multiply(matrix)),
    null => 1,
  };

  /// How many times its user units text under [matrix] is drawn on the
  /// screen, as Chrome scales the font of SVG text: the mean of the
  /// scales along the two axes.
  static double _screenScale(Affine matrix) {
    final across = matrix.a * matrix.a + matrix.b * matrix.b;
    final down = matrix.c * matrix.c + matrix.d * matrix.d;
    return math.sqrt((across + down) / 2);
  }

  /// The page box of what [node] draws under [matrix], which already holds
  /// its own transform.
  ui.Rect? _ownExtent(int node, Affine matrix) {
    final name = _atoms.resolve(arena.tagAtom[node]);
    if (name == 'text') {
      return switch (_textLayout.bounds(
        node,
        styleOf(node),
        scale: _textScale(matrix),
      )) {
        final box? => _mapped(box, matrix),
        null => null,
      };
    }
    if (name == 'tspan' || name == 'textpath') {
      final text = _enclosingText(node);
      if (text == DocumentArena.noNode) return null;
      return switch (_textLayout.boundsWithin(
        text,
        styleOf(text),
        node,
        scale: _textScale(matrix),
      )) {
        final box? => _mapped(box, matrix),
        null => null,
      };
    }
    if (name == 'image') {
      return switch (_imageBox(node)) {
        (final box, _)? => _mapped(box, matrix),
        null => null,
      };
    }
    if (name == 'foreignobject') {
      return switch (_foreignBox(node)) {
        final box? => _mapped(box, matrix),
        null => null,
      };
    }
    if (name == 'use') {
      final target = _referenced(node);
      if (target == DocumentArena.noNode || _depth > 24) return null;
      _depth++;
      final placed = Affine.translate(
        _length(node, _x, _viewportWidth),
        _length(node, _y, _viewportHeight),
      );
      final isSymbol = _atoms.resolve(arena.tagAtom[target]) == 'symbol';
      final box = switch (isSymbol) {
        true => _symbolExtent(node, target, placed),
        false => _extent(target, placed),
      };
      _depth--;
      return switch (box) {
        final found? => _mapped(found, matrix),
        null => null,
      };
    }
    {
      // A path is boxed by the extremes its curves reach, not by their
      // control points.
      if (name == 'path') {
        final data = arena.attribute(node, _d) ?? '';
        return switch (SvgPathBounds.of(data)) {
          final box? => _mapped(box, matrix),
          null => _mapped(ui.Rect.zero, matrix),
        };
      }
      final shape = switch (name) {
        'line' => _line(node),
        _ => _shapePath(node),
      };
      if (shape != null) return _mapped(shape.getBounds(), matrix);
      // The boxes of what it holds, each carried into its space as a box,
      // as Chrome unites them.
      ui.Rect? union;
      var child = arena.firstChildIdx[node];
      while (child != DocumentArena.noNode) {
        if (_extent(child, Affine.identity) case final rect?) {
          union = union?.expandToInclude(rect) ?? rect;
        }
        child = arena.nextSiblingIdx[child];
      }
      return switch (union) {
        final found? => _mapped(found, matrix),
        null => null,
      };
    }
  }

  static ui.Rect _mapped(ui.Rect rect, Affine matrix) {
    final corners = [
      matrix.apply(rect.left, rect.top),
      matrix.apply(rect.right, rect.top),
      matrix.apply(rect.left, rect.bottom),
      matrix.apply(rect.right, rect.bottom),
    ];
    var left = double.infinity;
    var top = double.infinity;
    var right = double.negativeInfinity;
    var bottom = double.negativeInfinity;
    for (final (x, y) in corners) {
      left = math.min(left, x);
      top = math.min(top, y);
      right = math.max(right, x);
      bottom = math.max(bottom, y);
    }
    return ui.Rect.fromLTRB(left, top, right, bottom);
  }

  /// What [_fit] does to a canvas, as a matrix.
  Affine _fitted(
    int node,
    (double, double, double, double) box,
    double width,
    double height,
  ) {
    final (minX, minY, boxWidth, boxHeight) = box;
    final (align, slice) = _aspect(node);
    var scaleX = width / boxWidth;
    var scaleY = height / boxHeight;
    if (align != null) {
      final scale = switch (slice) {
        true => math.max(scaleX, scaleY),
        false => math.min(scaleX, scaleY),
      };
      scaleX = scale;
      scaleY = scale;
    }
    final offsetX = switch (align) {
      (final horizontal, _)? => (width - boxWidth * scaleX) * horizontal,
      null => 0.0,
    };
    final offsetY = switch (align) {
      (_, final vertical)? => (height - boxHeight * scaleY) * vertical,
      null => 0.0,
    };
    return Affine.translate(offsetX, offsetY)
        .multiply(Affine.scale(scaleX, scaleY))
        .multiply(Affine.translate(-minX, -minY));
  }

  /// Whether everything under [root] is painted in `currentColor` alone
  /// (or not at all), with no gradient, pattern, image, filter or mask: a
  /// picture drawn once can then be tinted to any color.
  bool usesOnlyCurrentColor(int root) {
    var painted = false;
    for (final node in arena.descendants(root)) {
      if (!arena.isElement(node)) continue;
      final name = _atoms.resolve(arena.tagAtom[node]);
      if (name == 'image' ||
          name == 'filter' ||
          name == 'mask' ||
          name == 'lineargradient' ||
          name == 'radialgradient' ||
          name == 'pattern') {
        return false;
      }
      final style = styleOf(node);
      if (style.rawAtom(Prop.filter) >= 0 &&
          _atoms.resolve(style.rawAtom(Prop.filter)).trim() != 'none') {
        return false;
      }
      final drawn = switch (name) {
        'path' ||
        'rect' ||
        'circle' ||
        'ellipse' ||
        'line' ||
        'polyline' ||
        'polygon' ||
        'text' => true,
        _ => false,
      };
      if (!drawn) continue;
      for (final prop in [Prop.fill, Prop.stroke]) {
        switch (style.kindOf(prop)) {
          case ValueKind.none:
            break;
          case ValueKind.currentColor:
            painted = true;
          default:
            return false;
        }
      }
    }
    return painted;
  }

  /// Whether [svg] has a usable `viewBox`.
  bool hasViewBox(int svg) => _box(svg) != null;

  (double, double, double, double)? _box(int svg) =>
      _kept.viewBox(svg, () => _readBox(svg));

  /// `viewBox` attributes read since the process started; for tests.
  static int viewBoxesRead = 0;

  /// Blurs made for filters drawn as layers since the process started; for
  /// tests.
  static int get layerBlursMade => SvgFilterEffect.layerBlursMade;

  static final RegExp _listSeparators = RegExp(r'[\s,]+');
  static final RegExp _spaces = RegExp(r'\s+');

  (double, double, double, double)? _readBox(int svg) {
    viewBoxesRead++;
    final raw = arena.attribute(svg, _viewBox);
    if (raw == null) return null;
    final parts = raw
        .trim()
        .split(_listSeparators)
        .map(double.tryParse)
        .toList();
    if (parts.length != 4) return null;
    final minX = parts[0];
    final minY = parts[1];
    final width = parts[2];
    final height = parts[3];
    if (minX == null || minY == null || width == null || height == null) {
      return null;
    }
    if (width <= 0 || height <= 0) return null;
    return (minX, minY, width, height);
  }

  /// The `preserveAspectRatio` of [svg]: the horizontal and vertical
  /// alignment as 0, 0.5 or 1 (or `null` for `none`), and whether to slice.
  /// The `preserveAspectRatio` that replaces an element's own, as an
  /// `<image>` gives the document it shows.
  (int, String)? _aspectOverride;

  ((double, double)?, bool) _aspect(int svg) => switch (_aspectOverride) {
    (final node, final value) when node == svg => _readAspect(value.trim()),
    _ => _kept.aspect(
      svg,
      () => _readAspect(
        (arena.attribute(svg, _preserve) ?? 'xMidYMid meet').trim(),
      ),
    ),
  };

  ((double, double)?, bool) _readAspect(String raw) {
    final words = raw.split(_spaces);
    var align = words.first.toLowerCase();
    if (align == 'defer' && words.length > 1) align = words[1].toLowerCase();
    final slice = words.contains('slice');
    if (align == 'none') return (null, slice);
    double horizontal() => switch (true) {
      _ when align.contains('xmin') => 0.0,
      _ when align.contains('xmax') => 1.0,
      _ => 0.5,
    };
    double vertical() => switch (true) {
      _ when align.contains('ymin') => 0.0,
      _ when align.contains('ymax') => 1.0,
      _ => 0.5,
    };
    return ((horizontal(), vertical()), slice);
  }

  void _children(ui.Canvas canvas, int node) {
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      _element(canvas, child);
      child = arena.nextSiblingIdx[child];
    }
  }

  /// Elements drawn with the canvas saved around them since the process
  /// started; for tests.
  static int savedElements = 0;

  /// Elements whose content leaves the canvas as it found it.
  static const Set<String> _drawsInPlace = {
    'g',
    'a',
    'path',
    'rect',
    'circle',
    'ellipse',
    'line',
    'polyline',
    'polygon',
  };

  static const Set<String> _hidden = {
    'defs',
    'symbol',
    'lineargradient',
    'radialgradient',
    'clippath',
    'mask',
    'pattern',
    'marker',
    'style',
    'title',
    'desc',
    'metadata',
    'filter',
    'script',
    'stop',
  };

  /// What the next element drawn inherits from when it is part of the copy
  /// a `<use>` shows: the style and custom properties of its parent in the
  /// copy. `null` outside a copy, where elements have their own styles.
  ({int styleId, Map<int, String> scope})? _copyParent;

  Map<int, String> _customScopeOf(int node) => switch (_customProperties) {
    true => styles.customScopeOf(node),
    false => const {},
  };

  /// The style of [node] where it is drawn, and what its children in a copy
  /// inherit.
  (ComputedStyle, ({int styleId, Map<int, String> scope})?) _styleHere(
    int node,
  ) {
    final parent = _copyParent;
    if (parent == null) return (styleOf(node), null);
    final kept = switch (_customProperties) {
      true => null,
      false => instances,
    };
    if (kept?.styleOf(node, parent.styleId) case final styleId?) {
      return (_pool[styleId], (styleId: styleId, scope: parent.scope));
    }
    final (styleId, scope) = styles.instanceStyle(
      node,
      parent.styleId,
      parent.scope,
    );
    kept?.keep(node, parent.styleId, styleId);
    return (_pool[styleId], (styleId: styleId, scope: scope));
  }

  /// The language `systemLanguage` is matched against.
  String language = 'en-US';

  late final int _requiredExtensions = _atoms.intern('requiredextensions');
  late final int _systemLanguage = _atoms.intern('systemlanguage');

  /// Whether the conditional attributes of [node] let it be drawn: no
  /// `requiredExtensions` (none are supported) and a `systemLanguage` that
  /// names the user's language or another form of it.
  bool _passes(int node) {
    if (arena.hasAttribute(node, _requiredExtensions)) return false;
    final languages = arena.attribute(node, _systemLanguage);
    if (languages == null) return true;
    final own = language.toLowerCase();
    final ownPrimary = own.split('-').first;
    for (final raw in languages.split(',')) {
      final tag = raw.trim().toLowerCase();
      if (tag.isEmpty) continue;
      if (tag == own || tag.split('-').first == ownPrimary) return true;
    }
    return false;
  }

  void _element(ui.Canvas canvas, int node) {
    if (!arena.isElement(node)) return;
    final name = _atoms.resolve(arena.tagAtom[node]);
    if (_hidden.contains(name)) return;
    if (!_passes(node)) return;
    elementsDrawn++;
    if (++_drawn > maxElements) return;
    final (style, copy) = _styleHere(node);
    if (style.isDisplayNone) return;
    if (_nesting >= maxNesting) return;
    _nesting++;
    final outer = _copyParent;
    _copyParent = copy;
    final matrix = _matrixOf(node, style);
    final clip = _masking.clipOf(node, style);
    // A blend mode mixes the element with what is behind it; isolation
    // keeps the blends inside a group from reaching further.
    final blend = _blendOf(style);
    final isolated = blend != null || _isolates(style);
    final filter = _filterOf(style);
    final mask = _masking.maskOf(node, style);
    // Most elements of a picture are shapes and groups drawn as they are:
    // they leave the canvas as they found it, so it is not saved for them.
    final plain =
        matrix.isIdentity &&
        clip is SvgNoClip &&
        !isolated &&
        style.opacity >= 1 &&
        filter is _NoFilter &&
        _drawsInPlace.contains(name) &&
        mask == DocumentArena.noNode;
    if (plain) {
      _content(canvas, node, name, style, copy);
      _copyParent = outer;
      _nesting--;
      return;
    }
    savedElements++;
    canvas.save();
    if (!matrix.isIdentity) canvas.transform(matrix.toMatrix4());
    _withEffects(
      canvas,
      node,
      style,
      clip: clip,
      blend: blend,
      isolated: isolated,
      filter: filter,
      mask: mask,
      (target) => _content(target, node, name, style, copy),
    );
    canvas.restore();
    _copyParent = outer;
    _nesting--;
  }

  /// Draws what [draw] paints for [node], whose style is [style], through
  /// its [clip], [blend] mode, opacity, [mask] and [filter], on [canvas]
  /// already saved.
  void _withEffects(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    void Function(ui.Canvas canvas) draw, {
    required SvgClip clip,
    required ui.BlendMode? blend,
    required bool isolated,
    required _Filter filter,
    required int mask,
  }) {
    if (clip case SvgPathClip(:final path)) canvas.clipPath(path);
    if (isolated) {
      canvas.saveLayer(
        null,
        ui.Paint()..blendMode = blend ?? ui.BlendMode.srcOver,
      );
    }
    final opacity = style.opacity;
    final layered = opacity < 1;
    if (layered) {
      canvas.saveLayer(
        null,
        ui.Paint()..color = ui.Color.fromRGBO(0, 0, 0, opacity),
      );
    }
    if (mask != DocumentArena.noNode) canvas.saveLayer(null, ui.Paint());
    if (clip is SvgLayerClip) canvas.saveLayer(null, ui.Paint());
    _drawFiltered(canvas, node, style, filter, draw);
    if (clip case final SvgLayerClip layer) {
      _masking.applyLayerClip(canvas, layer);
    }
    if (mask != DocumentArena.noNode) _masking.applyMask(canvas, mask, node);
    if (layered) canvas.restore();
    if (isolated) canvas.restore();
  }

  @override
  bool hasEffects(int element) {
    final style = styleOf(element);
    return style.opacity < 1 ||
        _masking.clipOf(element, style) is! SvgNoClip ||
        _masking.maskOf(element, style) != DocumentArena.noNode ||
        _filterOf(style) is! _NoFilter ||
        _blendOf(style) != null;
  }

  @override
  void drawWithEffects(
    ui.Canvas canvas,
    int element,
    void Function(ui.Canvas canvas) draw,
  ) {
    final style = styleOf(element);
    final blend = _blendOf(style);
    canvas.save();
    _withEffects(
      canvas,
      element,
      style,
      clip: _masking.clipOf(element, style),
      blend: blend,
      isolated: blend != null || _isolates(style),
      filter: _filterOf(style),
      mask: _masking.maskOf(element, style),
      draw,
    );
    canvas.restore();
  }

  /// Draws what [draw] paints for [node], whose style is [style], through
  /// [filter].
  void _drawFiltered(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    _Filter filter,
    void Function(ui.Canvas canvas) draw, {
    ui.Rect? box,
  }) {
    switch (filter) {
      case _NoFilter():
        draw(canvas);
      case _BrokenFilter():
        break;
      case _FilterElement(:final element)
          when (_filtering[node] ?? 0) >= _filters.reentries(element):
        // An element an <feImage> reaches while it is being filtered is
        // drawn unfiltered (see [SvgFilterEffect.reentries]).
        draw(canvas);
      case _FilterElement(:final element):
        _filtering[node] = (_filtering[node] ?? 0) + 1;
        if (!_filters.drawsAsLayer(element)) readsResolution = true;
        _filters.apply(canvas, node, element, draw);
        _filtering[node] = (_filtering[node] ?? 1) - 1;
      case _FilterFunctions(:final functions):
        readsResolution = true;
        // Their lengths in `em` are of the element's font.
        final outer = _lengthStyle;
        _lengthStyle = style;
        final applied = _filters.applyFunctions(
          canvas,
          node,
          functions,
          draw,
          box: box,
        );
        _lengthStyle = outer;
        // An invalid function leaves the element unfiltered.
        if (!applied) draw(canvas);
      case _FilterChain(:final steps)
          when !steps.every(
            (step) => switch (step) {
              _FilterFunctions(:final functions) => _filters.validFunctions(
                node,
                functions,
              ),
              _ => true,
            },
          ):
        // An invalid function leaves the element unfiltered.
        draw(canvas);
      case _FilterChain(:final steps):
        // Each filter of the list filters what the ones before it drew,
        // which covers as far as their regions and reach go.
        final extents = <ui.Rect?>[localBounds(node)];
        for (final step in steps) {
          final before = extents.last;
          extents.add(switch (step) {
            _FilterElement(:final element) => _filters.regionFor(
              node,
              element,
            ),
            _FilterFunctions(:final functions) => before?.inflate(
              _filters.reachOf(node, functions),
            ),
            _ => before,
          });
        }
        // The filters of a list each filter the element once: the ones
        // inside the others are no element an <feImage> reached again.
        final depth = _filtering[node] ?? 0;
        void through(ui.Canvas target, int count) {
          if (count == 0) {
            draw(target);
            return;
          }
          final outer = _filtering[node] ?? 0;
          _filtering[node] = depth;
          _drawFiltered(
            target,
            node,
            style,
            steps[count - 1],
            (inner) => through(inner, count - 1),
            box: extents[count - 1],
          );
          _filtering[node] = outer;
        }

        through(canvas, steps.length);
    }
  }

  /// The `<filter>` element a CSS `filter` value names when it is a single
  /// `url(#id)`, or [DocumentArena.noNode]. One without primitives counts:
  /// it hides what it filters.
  int filterNamed(String value) => switch (_filterOfText(value.trim())) {
    _FilterElement(:final element) => element,
    _BrokenFilter() => _brokenFilterOf(value),
    _ => DocumentArena.noNode,
  };

  int _brokenFilterOf(String value) {
    final match = RegExp(
      r'''^url\(\s*["']?#([^"')\s]+)["']?\s*\)$''',
    ).firstMatch(value.trim());
    if (match == null) return DocumentArena.noNode;
    return arena.elementById(_atoms.intern(match.group(1) ?? ''));
  }

  /// Draws what [draw] draws through the `<filter>` [filter], for an HTML
  /// box whose border box is [box] (the bounding box the filter's
  /// `objectBoundingBox` units read), as Chrome applies `filter: url()`
  /// to a box of the page. A filter without primitives draws nothing.
  void drawFiltered(
    ui.Canvas canvas,
    int filter,
    ui.Rect box,
    void Function(ui.Canvas canvas) draw,
  ) {
    if (!_filters.hasPrimitives(filter)) return;
    final savedWidth = _viewportWidth;
    final savedHeight = _viewportHeight;
    _viewportWidth = box.width;
    _viewportHeight = box.height;
    _activeCanvas = canvas;
    try {
      readsResolution = true;
      _filters.apply(canvas, filter, filter, draw, box: box);
    } finally {
      _viewportWidth = savedWidth;
      _viewportHeight = savedHeight;
    }
  }

  /// Whether the `<filter>` [filter] is drawn as a layer of the canvas,
  /// which a recording can replay at any scale, rather than rasterized at
  /// the resolution it is drawn at.
  bool filterDrawsAsLayer(int filter) => _filters.drawsAsLayer(filter);

  /// How many times each element is being filtered, so one an `<feImage>`
  /// reaches again is filtered no deeper than Chrome filters it.
  final Map<int, int> _filtering = {};

  /// The `<filter>` the `filter` style of [style] names.
  _Filter _filterOf(ComputedStyle style) {
    final atom = style.rawAtom(Prop.filter);
    if (atom < 0) return const _NoFilter();
    return _filterOfText(_atoms.resolve(atom).trim());
  }

  /// The filter a `filter` value [text] names: a `<filter>` by its URL,
  /// CSS filter functions, or a list of both, each filtering what those
  /// before it drew. In a list, a URL that names no filter is left out, as
  /// Chrome leaves it.
  _Filter _filterOfText(String text) {
    final single = RegExp(
      r'^url\(((?:[^()]|\([^()]*\))*)\)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (single != null) return _filterOfUrl(single.group(1) ?? '');
    final calls = [
      for (final call in RegExp(
        r'([a-zA-Z-]+)\(((?:[^()]|\([^()]*\))*)\)',
      ).allMatches(text))
        ((call.group(1) ?? '').toLowerCase(), call.group(2) ?? ''),
    ];
    if (calls.isEmpty) return const _NoFilter();
    final steps = <_Filter>[];
    var functions = <(String, String)>[];
    for (final (name, arguments) in calls) {
      if (name != 'url') {
        functions.add((name, arguments.toLowerCase()));
        continue;
      }
      if (functions.isNotEmpty) steps.add(_FilterFunctions(functions));
      functions = [];
      switch (_filterOfUrl(arguments)) {
        case _NoFilter():
          break;
        case _BrokenFilter():
          return const _BrokenFilter();
        case final named:
          steps.add(named);
      }
    }
    if (functions.isNotEmpty) steps.add(_FilterFunctions(functions));
    return switch (steps.length) {
      0 => const _NoFilter(),
      1 => steps.first,
      _ => _FilterChain(steps),
    };
  }

  /// The `<filter>` the argument [url] of a `url()` names. One in another
  /// document names nothing, as Chrome loads no filter from one.
  _Filter _filterOfUrl(String url) {
    final match = RegExp(
      r'''^\s*["']?#([^"')\s]+)["']?\s*$''',
    ).firstMatch(url);
    if (match == null) return const _NoFilter();
    final target = arena.elementById(_atoms.intern(match.group(1) ?? ''));
    final isFilter =
        target != DocumentArena.noNode &&
        _atoms.resolve(arena.tagAtom[target]) == 'filter';
    // A filter that is not there leaves the element unfiltered; one without
    // primitives hides it.
    if (!isFilter) return const _NoFilter();
    if (!_filters.hasPrimitives(target)) return const _BrokenFilter();
    return _FilterElement(target);
  }

  void _content(
    ui.Canvas canvas,
    int node,
    String name,
    ComputedStyle style,
    ({int styleId, Map<int, String> scope})? copy,
  ) {
    final visible = style.isVisible;
    switch (name) {
      case 'g' || 'a':
        _children(canvas, node);
      case 'switch':
        // Only the first child whose conditions pass, even one not shown.
        // A standalone picture cannot lay out HTML, so a foreignObject is
        // passed over for the fallback after it, as draw.io's labels have.
        var child = arena.firstChildIdx[node];
        while (child != DocumentArena.noNode) {
          final drawable =
              foreignContent != null ||
              _atoms.resolve(arena.tagAtom[child]) != 'foreignobject';
          if (arena.isElement(child) && drawable && _passes(child)) {
            _element(canvas, child);
            break;
          }
          child = arena.nextSiblingIdx[child];
        }
      case 'svg':
        final size = _useSize;
        _useSize = null;
        switch (size) {
          case (final svg, final width, final height) when svg == node:
            _nested(canvas, node, useWidth: width, useHeight: height);
          default:
            _nested(canvas, node);
        }
      case 'use':
        final outerContext = _paintContext;
        // A paint server the use gives is laid out on the use's box, in its
        // user space, whichever shape of the copy it paints.
        final m = canvas.getTransform();
        _paintContext = _PaintContext(
          style,
          outerContext,
          space: Affine(m[0], m[1], m[4], m[5], m[12], m[13]),
          measure: _boundsLater(node),
        );
        _use(canvas, node, copy);
        _paintContext = outerContext;
      case 'path':
        _paintShape(canvas, node, style, _pathOf(node), markers: true);
      case 'rect':
        _paintShape(canvas, node, style, _rect(node));
      case 'circle':
        _paintShape(canvas, node, style, _circle(node));
      case 'ellipse':
        _paintShape(canvas, node, style, _ellipse(node));
      case 'line':
        _paintShape(canvas, node, style, _line(node), markers: true);
      case 'polyline':
        _paintShape(
          canvas,
          node,
          style,
          _poly(node, close: false),
          markers: true,
        );
      case 'polygon':
        _paintShape(
          canvas,
          node,
          style,
          _poly(node, close: true),
          markers: true,
        );
      case 'text':
        if (visible) _drawText(canvas, node, style);
      case 'image':
        if (visible) _drawImage(canvas, node);
      case 'foreignobject':
        _drawForeign(canvas, node);
    }
  }

  void _drawForeign(ui.Canvas canvas, int node) {
    final paint = foreignContent;
    final box = _foreignBox(node);
    if (paint == null || box == null) return;
    // Its content is clipped to its box, as Chrome's user-agent sheet has
    // it hide what overflows.
    canvas
      ..save()
      ..clipRect(box)
      ..translate(box.left, box.top);
    paint(canvas, node);
    canvas.restore();
  }

  late final int _imageAtom = _atoms.intern('image');
  late final int _feImageAtom = _atoms.intern('feimage');

  /// The `href`s of the `<image>` and `<feImage>` elements under [root].
  List<String> imageHrefs(int root) => [
    for (final node in arena.descendants(root))
      if (arena.tagAtom[node] == _imageAtom ||
          arena.tagAtom[node] == _feImageAtom)
        ?_hrefOf(node),
  ];

  /// Whether [root] has `<text>`, whose glyphs change when fonts arrive.
  bool hasText(int root) {
    final text = _atoms.intern('text');
    for (final node in arena.descendants(root)) {
      if (arena.tagAtom[node] == text) return true;
    }
    return false;
  }

  /// The box an `<image>` shows its picture in, and the picture.
  (ui.Rect, SvgEmbedded)? _imageBox(int node) {
    final href = _hrefOf(node);
    if (href == null) return null;
    final picture = embeds?.lookup(href);
    if (picture == null || picture.width <= 0 || picture.height <= 0) {
      return null;
    }
    final declaredWidth = _length(node, _width, _viewportWidth, -1);
    final declaredHeight = _length(node, _height, _viewportHeight, -1);
    final ratio = picture.width / picture.height;
    final (width, height) = switch ((declaredWidth >= 0, declaredHeight >= 0)) {
      (true, true) => (declaredWidth, declaredHeight),
      (true, false) => (declaredWidth, declaredWidth / ratio),
      (false, true) => (declaredHeight * ratio, declaredHeight),
      (false, false) => (picture.width, picture.height),
    };
    final viewport = ui.Rect.fromLTWH(
      _length(node, _x, _viewportWidth),
      _length(node, _y, _viewportHeight),
      width,
      height,
    );
    return (viewport, picture);
  }

  void _drawImage(ui.Canvas canvas, int node) {
    final found = _imageBox(node);
    if (found == null) return;
    final (viewport, picture) = found;
    if (viewport.isEmpty) return;
    final fit = _fitted(
      node,
      (0, 0, picture.width, picture.height),
      viewport.width,
      viewport.height,
    );
    final (originX, originY) = fit.apply(0, 0);
    final (cornerX, cornerY) = fit.apply(picture.width, picture.height);
    final target = ui.Rect.fromLTRB(
      viewport.left + originX,
      viewport.top + originY,
      viewport.left + cornerX,
      viewport.top + cornerY,
    );
    canvas.save();
    canvas.clipRect(viewport);
    switch (picture) {
      case SvgRasterEmbedded(:final image):
        canvas.drawImageRect(
          image,
          ui.Rect.fromLTWH(0, 0, picture.width, picture.height),
          target,
          ui.Paint()..filterQuality = imageQuality(styleOf(node)),
        );
      case SvgBrokenEmbedded():
        // Scaled up smoothly, as Chrome scales its icon.
        canvas.drawImageRect(
          SvgBrokenImage.image,
          ui.Rect.fromLTWH(0, 0, picture.width, picture.height),
          target,
          ui.Paint()..filterQuality = ui.FilterQuality.low,
        );
      case SvgVectorEmbedded(:final paint):
        // Chrome fits an SVG into the image box by the SVG's own
        // preserveAspectRatio, not the image's, and stretches one without
        // a viewBox to fill it.
        paint(canvas, viewport);
    }
    canvas.restore();
  }

  /// How a bitmap is filtered as it is scaled: without smoothing when
  /// `image-rendering` keeps hard pixel edges, as Chrome draws `pixelated`
  /// and `crisp-edges`.
  @override
  ui.FilterQuality imageQuality(ComputedStyle style) {
    final atom = style.rawAtom(Prop.imageRendering);
    if (atom < 0) return ui.FilterQuality.medium;
    return switch (_atoms.resolve(atom).trim().toLowerCase()) {
      // Chrome smooths optimizeSpeed, as auto.
      'pixelated' || 'crisp-edges' => ui.FilterQuality.none,
      _ => ui.FilterQuality.medium,
    };
  }

  Affine _matrixOf(int node, ComputedStyle style) {
    final matrix = _ownTransform(node, style);
    if (matrix.isIdentity) return matrix;
    final origin = style.rawAtom(Prop.transformOrigin);
    if (origin < 0) return matrix;
    final (x, y) = _origin(_atoms.resolve(origin), _referenceBox(node, style));
    if (x == 0 && y == 0) return matrix;
    return Affine.translate(
      x,
      y,
    ).multiply(matrix).multiply(Affine.translate(-x, -y));
  }

  /// The transform of [node]: the CSS `translate`, `rotate` and `scale`
  /// properties, then its `transform` (the attribute, or the property).
  Affine _ownTransform(int node, ComputedStyle style) {
    final individual = _individualTransform(style);
    if (arena.hasAttribute(node, _transform)) {
      final own = _kept.transform(node, () {
        final attribute = arena.attribute(node, _transform) ?? '';
        return switch (attribute.trim().isEmpty) {
          true => null,
          false => Affine.parseAttribute(attribute),
        };
      });
      if (own != null) {
        return switch (individual.isIdentity) {
          true => own,
          false => individual.multiply(own),
        };
      }
    }
    final atom = style.rawAtom(Prop.transform);
    if (atom >= 0) {
      final text = _atoms.resolve(atom);
      if (text.toLowerCase() != 'none') {
        // Percentages are of the reference box: the viewport, unless
        // `transform-box` names the element's own.
        final box = _referenceBox(node, style);
        return individual.multiply(
          Affine.parse(
            text,
            width: box.width,
            height: box.height,
            fontSize: style.fontSize,
          ),
        );
      }
    }
    return individual;
  }

  Affine _individualTransform(ComputedStyle style) {
    String? text(int prop) => switch (style.rawAtom(prop)) {
      final atom when atom >= 0 => _atoms.resolve(atom),
      _ => null,
    };
    final translate = text(Prop.translate);
    final rotate = text(Prop.rotate);
    final scale = text(Prop.scale);
    if (translate == null && rotate == null && scale == null) {
      return Affine.identity;
    }
    final list = individualTransforms(translate, rotate, scale);
    if (list.isEmpty) return Affine.identity;
    return Affine.parse(
      list,
      width: _viewportWidth,
      height: _viewportHeight,
      fontSize: style.fontSize,
    );
  }

  /// The point a `transform-origin` names, against the viewport as the
  /// `view-box` transform box SVG elements have by default.
  ///
  /// [box] is the reference box (see [_referenceBox]).
  (double, double) _origin(String raw, ui.Rect box) {
    final words = raw.trim().toLowerCase().split(RegExp(r'\s+'));
    if (words.isEmpty || words.first == 'none') return (0, 0);
    double? horizontal(String word) => switch (word) {
      'left' => box.left,
      'center' => box.center.dx,
      'right' => box.right,
      'top' || 'bottom' => null,
      _ => box.left + _parseLength(word, box.width),
    };
    double? vertical(String word) => switch (word) {
      'top' => box.top,
      'center' => box.center.dy,
      'bottom' => box.bottom,
      'left' || 'right' => null,
      _ => box.top + _parseLength(word, box.height),
    };
    final first = words.first;
    final second = switch (words.length > 1) {
      true => words[1],
      false => 'center',
    };
    // A vertical keyword first swaps the pair: `top left`.
    final swapped = vertical(first) != null && horizontal(first) == null;
    if (swapped) {
      return (horizontal(second) ?? box.center.dx, vertical(first) ?? box.top);
    }
    return (horizontal(first) ?? box.left, vertical(second) ?? box.center.dy);
  }

  /// The box `transform-origin` refers to: the element's own bounding box
  /// for `transform-box: fill-box` (or `stroke-box`, taken as the same),
  /// else the viewport, as `view-box` has it.
  ui.Rect _referenceBox(int node, ComputedStyle style) {
    final viewport = ui.Rect.fromLTWH(0, 0, _viewportWidth, _viewportHeight);
    final atom = style.rawAtom(Prop.transformBox);
    if (atom < 0) return viewport;
    final ownBox = switch (_atoms.resolve(atom).trim().toLowerCase()) {
      'fill-box' || 'stroke-box' || 'content-box' || 'border-box' => true,
      _ => false,
    };
    if (!ownBox) return viewport;
    return localBounds(node) ?? viewport;
  }

  // ───────────── lengths ─────────────

  double _length(int node, int attribute, double basis, [double fallback = 0]) {
    final raw = arena.attribute(node, attribute);
    if (raw == null) return fallback;
    final outer = _lengthStyle;
    _lengthStyle = styleOf(node);
    try {
      return _parseLength(raw, basis, fallback);
    } finally {
      _lengthStyle = outer;
    }
  }

  /// The style font-relative lengths are read in: the element's whose
  /// attribute is read.
  ComputedStyle? _lengthStyle;

  /// The root `<svg>`, whose font sizes `rem` and `rlh` read.
  int _root = DocumentArena.noNode;

  final Map<ComputedStyle, double> _zeroWidths = HashMap.identity();

  /// The advance of `0` in [style], which `ch` reads.
  double _zeroWidth(ComputedStyle style) {
    final styler = text;
    if (styler == null) return style.fontSize * 0.5;
    return _zeroWidths[style] ??= () {
      final paragraph =
          (ui.ParagraphBuilder(ui.ParagraphStyle())
                ..pushStyle(styler.textStyle(style, color: 0xFF000000))
                ..addText('0'))
              .build()
            ..layout(const ui.ParagraphConstraints(width: double.infinity));
      final width = paragraph.maxIntrinsicWidth;
      paragraph.dispose();
      return width;
    }();
  }

  double _fontRelative(String unit, double number) {
    final style = _lengthStyle;
    final size = style?.fontSize ?? 16;
    final root = switch (_root) {
      DocumentArena.noNode => null,
      final svg => styleOf(svg),
    };
    return switch (unit) {
      'em' => number * size,
      'rem' => number * (root?.fontSize ?? 16),
      'ex' =>
        number *
            switch (style) {
              final known? => text?.xHeight(known) ?? size * 0.5,
              null => size * 0.5,
            },
      'ch' =>
        number *
            switch (style) {
              final known? => _zeroWidth(known),
              null => size * 0.5,
            },
      'ic' => number * size,
      'lh' => number * (style?.lineHeightPx ?? size * 1.2),
      'rlh' => number * (root?.lineHeightPx ?? 16 * 1.2),
      _ => number,
    };
  }

  double _parseLength(String raw, double basis, [double fallback = 0]) {
    final match = _lengthPattern.firstMatch(raw);
    if (match == null) return fallback;
    final number = double.tryParse(match.group(1) ?? '');
    // A number past the range of a float is an error, as Chrome reads it.
    if (number == null || !(number.abs() <= _floatMax)) return fallback;
    final (viewportWidth, viewportHeight) =
        cssViewport ?? (_outerWidth, _outerHeight);
    return switch ((match.group(2) ?? '').toLowerCase()) {
      '' || 'px' => number,
      '%' => number * basis / 100,
      final unit
          when unit == 'em' ||
              unit == 'rem' ||
              unit == 'ex' ||
              unit == 'ch' ||
              unit == 'ic' ||
              unit == 'lh' ||
              unit == 'rlh' =>
        _fontRelative(unit, number),
      'q' => number * 96 / 25.4 / 4,
      'pt' => number * 4 / 3,
      'pc' => number * 16,
      'in' => number * 96,
      'cm' => number * 96 / 2.54,
      'mm' => number * 96 / 25.4,
      'vw' || 'vi' => number * viewportWidth / 100,
      'vh' || 'vb' => number * viewportHeight / 100,
      'vmin' => number * math.min(viewportWidth, viewportHeight) / 100,
      'vmax' => number * math.max(viewportWidth, viewportHeight) / 100,
      // A unit no length has makes the value an error.
      _ => fallback,
    };
  }

  static const double _floatMax = 3.4028234663852886e38;

  static final RegExp _lengthPattern = RegExp(
    r'^\s*([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)\s*([a-zA-Z%]*)\s*$',
  );

  /// The size, in CSS pixels, of the viewport `vw`, `vh`, `vmin` and
  /// `vmax` are shares of: for a picture shown as an image, the size it is
  /// shown at. Unset, the viewport of the outermost `<svg>` drawn.
  (double, double)? cssViewport;

  /// The viewport of the outermost `<svg>` being drawn.
  var _outerWidth = 100.0;
  var _outerHeight = 100.0;

  // ───────────── shapes ─────────────

  ui.Path _pathOf(int node) => _kept.path(node, () => _parsedPath(node));

  /// The path of [node]'s `d`, read where it lies in the document's source
  /// when it can be: a flag's paths are most of its text.
  ui.Path _parsedPath(int node) {
    final read = switch (_readPathsVersion == arena.attributeVersion) {
      true => _readPaths?.remove(node),
      false => null,
    };
    if (read != null) {
      final path = read.toPath();
      if (read.bounds case final bounds?) _knownBounds[path] = bounds;
      return path;
    }
    final slot = arena.findAttribute(node, _d);
    if (slot == DocumentArena.noNode) return ui.Path();
    final source = arena.sourceOf(arena.attrBuffer[slot]);
    if (source is StringSourceText && !arena.attrOverrides.containsKey(slot)) {
      final start = arena.attrStart[slot];
      final end = start + arena.attrLength[slot];
      if (SvgPathParser.parseSpan(source.text, start, end) case final path?) {
        return path;
      }
    }
    return SvgPathParser.parse(arena.attributeAt(slot));
  }

  ui.Path _rect(int node) {
    final x = _length(node, _x, _viewportWidth);
    final y = _length(node, _y, _viewportHeight);
    final style = styleOf(node);
    final width = _sized(node, style, Prop.width, _width, _viewportWidth);
    final height = _sized(node, style, Prop.height, _height, _viewportHeight);
    var rx = _length(node, _rx, _viewportWidth, -1);
    var ry = _length(node, _ry, _viewportHeight, -1);
    if (rx < 0 && ry < 0) {
      rx = 0;
      ry = 0;
    } else if (rx < 0) {
      rx = ry;
    } else if (ry < 0) {
      ry = rx;
    }
    // A negative width or height is an error: the rect draws nothing.
    if (width <= 0 || height <= 0) return ui.Path();
    rx = math.min(rx, width / 2);
    ry = math.min(ry, height / 2);
    final rect = ui.Rect.fromLTWH(
      x,
      y,
      math.max(0, width),
      math.max(0, height),
    );
    return ui.Path()..addRRect(
      ui.RRect.fromRectAndRadius(rect, ui.Radius.elliptical(rx, ry)),
    );
  }

  /// The `width` or `height` of a shape: the CSS property when a sheet or
  /// the `style` attribute sets it, as SVG 2 has them, else the attribute.
  double _sized(
    int node,
    ComputedStyle style,
    int prop,
    int attribute,
    double basis,
  ) => switch (style.kindOf(prop) == ValueKind.length) {
    true => style.lengthOf(prop, basis),
    false => _length(node, attribute, basis),
  };

  ui.Path _circle(int node) {
    final radius = _length(
      node,
      _r,
      math.sqrt(
        (_viewportWidth * _viewportWidth + _viewportHeight * _viewportHeight) /
            2,
      ),
    );
    // A negative radius is an error: the circle draws nothing.
    if (radius <= 0) return ui.Path();
    return ui.Path()..addOval(
      ui.Rect.fromCircle(
        center: ui.Offset(
          _length(node, _cx, _viewportWidth),
          _length(node, _cy, _viewportHeight),
        ),
        radius: radius,
      ),
    );
  }

  ui.Path _ellipse(int node) {
    var rx = _length(node, _rx, _viewportWidth, -1);
    var ry = _length(node, _ry, _viewportHeight, -1);
    if (rx < 0) rx = ry;
    if (ry < 0) ry = rx;
    return ui.Path()..addOval(
      ui.Rect.fromCenter(
        center: ui.Offset(
          _length(node, _cx, _viewportWidth),
          _length(node, _cy, _viewportHeight),
        ),
        width: math.max(0, rx) * 2,
        height: math.max(0, ry) * 2,
      ),
    );
  }

  ui.Path _line(int node) => ui.Path()
    ..moveTo(
      _length(node, _x1, _viewportWidth),
      _length(node, _y1, _viewportHeight),
    )
    ..lineTo(
      _length(node, _x2, _viewportWidth),
      _length(node, _y2, _viewportHeight),
    );

  /// The numbers of [node]'s `points`; none when something else is among
  /// them, as Chrome takes the whole list for an error then.
  List<double> _pointsOf(int node) {
    final raw = arena.attribute(node, _points) ?? '';
    final rest = raw.replaceAll(_pointNumber, '').replaceAll(_separators, '');
    if (rest.isNotEmpty) return const [];
    return [
      for (final match in _pointNumber.allMatches(raw))
        double.tryParse(match.group(0) ?? '') ?? 0,
    ];
  }

  static final RegExp _pointNumber = RegExp(
    r'[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?',
  );
  static final RegExp _separators = RegExp(r'[\s,]');

  ui.Path _poly(int node, {required bool close}) {
    final path = ui.Path();
    final numbers = _pointsOf(node);
    for (var index = 0; index + 1 < numbers.length; index += 2) {
      switch (index == 0) {
        case true:
          path.moveTo(numbers[0], numbers[1]);
        case false:
          path.lineTo(numbers[index], numbers[index + 1]);
      }
    }
    if (close) path.close();
    return path;
  }

  /// Paints [path], the shape of [node], and its markers when it has
  /// them, in the order `paint-order` gives: fill, stroke and markers
  /// unless it names others first.
  void _paintShape(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    ui.Path path, {
    bool markers = false,
  }) {
    final visible = style.isVisible;
    for (final part in _paintOrder(style)) {
      switch (part) {
        case _PaintPart.fill when visible:
          _drawShape(canvas, node, style, path, stroke: false);
        case _PaintPart.stroke when visible:
          _drawShape(canvas, node, style, path, fill: false);
        case _PaintPart.markers when markers:
          _drawMarkers(canvas, node, style);
        default:
          break;
      }
    }
  }

  static const List<_PaintPart> _normalOrder = [
    _PaintPart.fill,
    _PaintPart.stroke,
    _PaintPart.markers,
  ];

  /// The parts of a shape in the order its `paint-order` paints them: those
  /// it names, then the rest in their normal order; the normal order for a
  /// value that is an error.
  List<_PaintPart> _paintOrder(ComputedStyle style) {
    final atom = style.rawAtom(Prop.paintOrder);
    if (atom < 0) return _normalOrder;
    final named = <_PaintPart>[];
    for (final word
        in _atoms
            .resolve(atom)
            .trim()
            .toLowerCase()
            .split(
              RegExp(r'\s+'),
            )) {
      final part = switch (word) {
        'fill' => _PaintPart.fill,
        'stroke' => _PaintPart.stroke,
        'markers' => _PaintPart.markers,
        _ => null,
      };
      if (part == null) {
        if (word == 'normal' || word.isEmpty) continue;
        return _normalOrder;
      }
      // A part named twice makes the value an error.
      if (named.contains(part)) return _normalOrder;
      named.add(part);
    }
    return [
      ...named,
      for (final part in _normalOrder)
        if (!named.contains(part)) part,
    ];
  }

  void _drawShape(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    ui.Path path, {
    bool fill = true,
    bool stroke = true,
  }) {
    _activeCanvas = canvas;
    final bounds = _knownBounds[path] ?? path.getBounds();
    if (fill) _fillShape(canvas, node, style, path, bounds);
    if (stroke) _strokeShape(canvas, style, path, bounds);
  }

  void _fillShape(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    ui.Path path,
    ui.Rect bounds,
  ) {
    final fill = _paintFor(
      style,
      Prop.fill,
      style.numberOf(Prop.fillOpacity),
      bounds,
    );
    // A shape without area fills nothing; the rasterizer would still cover
    // the pixels a flat path runs along.
    final hasArea =
        bounds.width > 0 &&
        bounds.height > 0 &&
        _atoms.resolve(arena.tagAtom[node]) != 'line';
    if (fill != null && hasArea) {
      path.fillType = switch (style.keywordOf(Prop.fillRule) == Kw.evenodd) {
        true => ui.PathFillType.evenOdd,
        false => ui.PathFillType.nonZero,
      };
      canvas.drawPath(path, fill..isAntiAlias = _smooth(style));
    }
  }

  /// Whether a shape is drawn anti-aliased: Chrome draws one in
  /// `shape-rendering` `crispEdges` or `optimizeSpeed` with hard edges.
  bool _smooth(ComputedStyle style) {
    final atom = style.rawAtom(Prop.shapeRendering);
    if (atom < 0) return true;
    return switch (_atoms.resolve(atom).trim().toLowerCase()) {
      'crispedges' || 'optimizespeed' => false,
      _ => true,
    };
  }

  void _strokeShape(
    ui.Canvas canvas,
    ComputedStyle style,
    ui.Path path,
    ui.Rect bounds,
  ) {
    final width = _strokeWidthOf(style);
    if (width <= 0) return;
    final stroke = _paintFor(
      style,
      Prop.stroke,
      style.numberOf(Prop.strokeOpacity),
      bounds,
    );
    if (stroke == null) return;
    stroke
      ..style = ui.PaintingStyle.stroke
      ..isAntiAlias = _smooth(style)
      ..strokeWidth = width
      ..strokeCap = switch (style.keywordOf(Prop.strokeLinecap)) {
        Kw.roundCap => ui.StrokeCap.round,
        Kw.square => ui.StrokeCap.square,
        _ => ui.StrokeCap.butt,
      }
      ..strokeJoin = switch (style.keywordOf(Prop.strokeLinejoin)) {
        Kw.roundCap => ui.StrokeJoin.round,
        Kw.bevel => ui.StrokeJoin.bevel,
        _ => ui.StrokeJoin.miter,
      }
      ..strokeMiterLimit = style.numberOf(Prop.strokeMiterlimit);
    final dashes = _dashes(style);
    canvas.drawPath(
      switch (dashes) {
        final list? => _dashed(
          path,
          list,
          style.lengthOf(Prop.strokeDashoffset, _diagonal),
          caps: stroke.strokeCap != ui.StrokeCap.butt,
        ),
        null => path,
      },
      stroke,
    );
  }

  /// The length percentages of a stroke are taken of: the viewport's
  /// diagonal over the square root of two.
  double get _diagonal => math.sqrt(
    (_viewportWidth * _viewportWidth + _viewportHeight * _viewportHeight) / 2,
  );

  double _strokeWidthOf(ComputedStyle style) =>
      style.lengthOf(Prop.strokeWidth, _diagonal);

  List<double>? _dashes(ComputedStyle style) {
    final atom = style.rawAtom(Prop.strokeDasharray);
    if (atom < 0) return null;
    final text = _atoms.resolve(atom).trim();
    if (text.isEmpty || text.toLowerCase() == 'none') return null;
    // Font-relative dashes are of the element's own font.
    final outer = _lengthStyle;
    _lengthStyle = style;
    final values = [
      for (final part in text.split(RegExp(r'[\s,]+')))
        if (part.isNotEmpty) _parseLength(part, _diagonal),
    ];
    _lengthStyle = outer;
    if (values.isEmpty || values.any((value) => value < 0)) return null;
    if (values.every((value) => value == 0)) return null;
    return switch (values.length.isOdd) {
      true => [...values, ...values],
      false => values,
    };
  }

  /// [source] cut into the dashes of [pattern]; with [caps], a dash of no
  /// length is kept as a stub along the path, which a round or square cap
  /// draws as a dot, as Chrome draws it.
  ui.Path _dashed(
    ui.Path source,
    List<double> pattern,
    double offset, {
    bool caps = false,
  }) {
    final result = ui.Path();
    final total = pattern.fold(0.0, (sum, value) => sum + value);
    if (total <= 0) return source;
    for (final metric in source.computeMetrics()) {
      var distance = -(offset % total);
      var index = 0;
      var guard = 0;
      while (distance < metric.length && guard++ < 20000) {
        final length = pattern[index % pattern.length];
        if (index.isEven) {
          final start = math.max(0.0, distance);
          final end = math.min(metric.length, distance + length);
          if (end > start) {
            final piece = metric.extractPath(start, end);
            result.addPath(piece, ui.Offset.zero);
          } else if (caps && length == 0 && distance >= 0) {
            final tangent = metric.getTangentForOffset(start);
            if (tangent != null) {
              final at = tangent.position;
              final along = tangent.vector * 1e-3;
              result
                ..moveTo(at.dx, at.dy)
                ..lineTo(at.dx + along.dx, at.dy + along.dy);
            }
          }
        }
        distance += length;
        index++;
      }
    }
    return result;
  }

  // ───────────── paint servers ─────────────

  /// The element `context-fill` and `context-stroke` name the paints of:
  /// the `<use>` whose copy is drawn, or the shape whose markers are.
  _PaintContext? _paintContext;

  /// The fill or stroke of the context element, as [reference] names it;
  /// none outside a `<use>` or a marker.
  ui.Paint? _contextPaint(
    String reference,
    double opacity,
    ui.Rect bounds,
    Affine toCanvas,
  ) {
    final context = _paintContext;
    if (context == null) return null;
    // The context's own paint may name its context in turn.
    _paintContext = context.outer;
    final (contextBounds, contextSpace) = switch ((
      context.bounds,
      context.space,
      _activeCanvas,
    )) {
      (final box?, final space?, final canvas?) => (
        box,
        _relative(space, canvas),
      ),
      _ => (bounds, toCanvas),
    };
    try {
      return _paintFor(
        context.style,
        switch (reference) {
          'context-fill' => Prop.fill,
          _ => Prop.stroke,
        },
        opacity,
        contextBounds,
        space: contextSpace,
      );
    } finally {
      _paintContext = context;
    }
  }

  late final int _patternAtom = _atoms.intern('pattern');

  /// Whether [node] is a gradient or pattern a paint can use: one that is
  /// rendered, as Chrome uses no paint server inside `display: none` or
  /// under conditions that fail.
  bool _isPaintServer(int node) {
    if (node == DocumentArena.noNode) return false;
    final isServer =
        arena.tagAtom[node] == _patternAtom || _gradients.isGradient(node);
    if (!isServer) return false;
    for (
      var current = node;
      current != DocumentArena.noNode;
      current = arena.parentIdx[current]
    ) {
      if (!arena.isElement(current)) continue;
      if (styleOf(current).isDisplayNone) return false;
      // Its own conditions do not apply: it is not drawn, but used.
      if (current != node && !_passes(current)) return false;
    }
    return true;
  }

  /// The fallback color after a paint's `url()`, [raw]: a color or
  /// `currentColor`, or nothing for `none` or no fallback.
  ui.Paint? _fallbackPaint(
    ui.Paint paint,
    ComputedStyle style,
    String raw,
    double opacity,
  ) {
    final text = raw.trim().toLowerCase();
    if (text.isEmpty || text == 'none') return null;
    final color = switch (text) {
      'currentcolor' => style.color,
      _ => CssColor.parse(text),
    };
    if (color == null) return null;
    return paint..color = _withOpacity(color, opacity);
  }

  /// The transform from the user space whose canvas transform is [space]
  /// to the user space [canvas] draws in now.
  Affine _relative(Affine space, ui.Canvas canvas) {
    if (_recordingCopies > 0) _copyReadsPlace = true;
    final m = canvas.getTransform();
    final current = Affine(m[0], m[1], m[4], m[5], m[12], m[13]);
    final inverse = current.inverse();
    if (inverse == null) return Affine.identity;
    return inverse.multiply(space);
  }

  /// The paint of [prop] of [style] for a shape whose box is [bounds], in
  /// the user space [space] maps onto the current one.
  ui.Paint? _paintFor(
    ComputedStyle style,
    int prop,
    double opacity,
    ui.Rect bounds, {
    Affine space = Affine.identity,
  }) {
    final paint = ui.Paint()..isAntiAlias = true;
    switch (style.kindOf(prop)) {
      case ValueKind.color:
        return paint
          ..color = _withOpacity(style.numberOf(prop).toInt(), opacity);
      case ValueKind.currentColor:
        return paint..color = _withOpacity(style.color, opacity);
      case ValueKind.atom:
        final reference = _atoms.resolve(style.numberOf(prop).toInt());
        if (reference case 'context-fill' || 'context-stroke') {
          return _contextPaint(reference, opacity, bounds, space);
        }
        final match = RegExp(
          r'''url\(\s*["']?#([^"')\s]+)["']?\s*\)\s*(.*)$''',
        ).firstMatch(reference);
        if (match == null) return null;
        final target = arena.elementById(_atoms.intern(match.group(1) ?? ''));
        ui.Paint? fallback() =>
            _fallbackPaint(paint, style, match.group(2) ?? '', opacity);
        if (!_isPaintServer(target)) return fallback();
        final isPattern = arena.tagAtom[target] == _patternAtom;
        final unusable = switch (isPattern) {
          true => _patterns.needsFallback(target, bounds),
          false => _gradients.needsFallback(target, bounds),
        };
        if (unusable) return fallback();
        final shader = switch (isPattern) {
          true => _patterns.shaderFor(target, bounds, space: space),
          false => _gradients.shaderFor(target, bounds, space: space),
        };
        if (shader == null) return null;
        return paint
          ..shader = shader
          ..color = ui.Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0));
      default:
        return null;
    }
  }

  ui.Color _withOpacity(int argb, double opacity) {
    final alpha = (((argb >> 24) & 0xFF) * opacity.clamp(0.0, 1.0)).round();
    return ui.Color((alpha << 24) | (argb & 0x00FFFFFF));
  }

  String? _hrefOf(int node) =>
      arena.attribute(node, _href) ?? arena.attribute(node, _xlinkHref);

  int _referenced(int node) => _kept.reference(node, () {
    final href = _hrefOf(node);
    if (href == null || !href.startsWith('#')) return DocumentArena.noNode;
    return arena.elementById(_atoms.intern(href.substring(1)));
  });

  ui.Path? _shapePath(int node) =>
      switch (_atoms.resolve(arena.tagAtom[node])) {
        'path' => _pathOf(node),
        'rect' => _rect(node),
        'circle' => _circle(node),
        'ellipse' => _ellipse(node),
        'polygon' => _poly(node, close: true),
        'polyline' => _poly(node, close: false),
        _ => null,
      };

  // ───────────── structure ─────────────

  /// Maps the viewBox [box] of [node] onto a [width] by [height] viewport at
  /// the origin, honouring `preserveAspectRatio`.
  void _fit(
    ui.Canvas canvas,
    int node,
    (double, double, double, double) box,
    double width,
    double height,
  ) {
    final (minX, minY, boxWidth, boxHeight) = box;
    final (align, slice) = _aspect(node);
    var scaleX = width / boxWidth;
    var scaleY = height / boxHeight;
    if (align != null) {
      final scale = switch (slice) {
        true => math.max(scaleX, scaleY),
        false => math.min(scaleX, scaleY),
      };
      scaleX = scale;
      scaleY = scale;
    }
    final offsetX = switch (align) {
      (final horizontal, _)? => (width - boxWidth * scaleX) * horizontal,
      null => 0.0,
    };
    final offsetY = switch (align) {
      (_, final vertical)? => (height - boxHeight * scaleY) * vertical,
      null => 0.0,
    };
    canvas.translate(offsetX, offsetY);
    canvas.scale(scaleX, scaleY);
    canvas.translate(-minX, -minY);
  }

  /// Whether the `overflow` of [node] lets its content show past its
  /// viewport; an inner `<svg>`, a `<symbol>` and a `<marker>` clip by
  /// default.
  bool _overflows(int node) {
    final raw = (arena.attribute(node, _overflowAttr) ?? '').trim();
    if (raw == 'visible' || raw == 'auto') return true;
    final inline = arena.attribute(node, _styleAttr) ?? '';
    return RegExp(r'overflow\s*:\s*(visible|auto)').hasMatch(inline);
  }

  late final int _overflowAttr = _atoms.intern('overflow');

  /// The size a `<use>` gives the `<svg>` it is about to draw.
  (int, double?, double?)? _useSize;
  late final int _styleAttr = _atoms.intern('style');

  /// Draws the inner `<svg>` [node]; a `<use>` that shows it gives its
  /// size as [useWidth] and [useHeight].
  void _nested(
    ui.Canvas canvas,
    int node, {
    double? useWidth,
    double? useHeight,
  }) {
    final x = _length(node, _x, _viewportWidth);
    final y = _length(node, _y, _viewportHeight);
    final box = _box(node);
    // Without a size an inner `<svg>` fills its parent's viewport.
    final width =
        useWidth ?? _length(node, _width, _viewportWidth, _viewportWidth);
    final height =
        useHeight ?? _length(node, _height, _viewportHeight, _viewportHeight);
    if (width <= 0 || height <= 0) return;
    final savedWidth = _viewportWidth;
    final savedHeight = _viewportHeight;
    canvas.save();
    canvas.translate(x, y);
    if (!_overflows(node)) {
      canvas.clipRect(ui.Rect.fromLTWH(0, 0, width, height));
    }
    // Percentages inside are of this viewport: its viewBox, or its size.
    _viewportWidth = width;
    _viewportHeight = height;
    if (box != null) {
      _fit(canvas, node, box, width, height);
      _viewportWidth = box.$3;
      _viewportHeight = box.$4;
    }
    _children(canvas, node);
    canvas.restore();
    _viewportWidth = savedWidth;
    _viewportHeight = savedHeight;
  }

  late final int _useAtom = _atoms.intern('use');

  /// Whether the `<use>` [node] leads back to itself, through the element
  /// it references, the uses inside that, and so on.
  bool _useCycles(int node) => _kept.cycles(node, () => _findsCycle(node));

  bool _findsCycle(int node) {
    final path = <int>{};
    final acyclic = <int>{};
    bool visit(int use) {
      if (path.contains(use)) return true;
      if (acyclic.contains(use)) return false;
      final target = _referenced(use);
      if (target == DocumentArena.noNode) return false;
      path.add(use);
      for (final inner in arena.descendants(target)) {
        if (!arena.isElement(inner) || arena.tagAtom[inner] != _useAtom) {
          continue;
        }
        if (visit(inner)) return true;
      }
      if (arena.tagAtom[target] == _useAtom && visit(target)) return true;
      path.remove(use);
      acyclic.add(use);
      return false;
    }

    return visit(node);
  }

  /// Draws the copy of what [node] references, which inherits from [node],
  /// itself in a copy when [copy] is its style there: the colors and custom
  /// properties of the `<use>` reach the copy.
  void _use(
    ui.Canvas canvas,
    int node,
    ({int styleId, Map<int, String> scope})? copy,
  ) {
    final target = _referenced(node);
    if (target == DocumentArena.noNode) return;
    // A copy that would contain itself is not drawn at all, as in Chrome.
    if (_useCycles(node) || _depth > 24) return;
    _depth++;
    final outer = _copyParent;
    _copyParent =
        copy ?? (styleId: arena.styleId[node], scope: _customScopeOf(node));
    final x = _length(node, _x, _viewportWidth);
    final y = _length(node, _y, _viewportHeight);
    canvas.save();
    canvas.translate(x, y);
    final name = _atoms.resolve(arena.tagAtom[target]);
    if (name == 'symbol') {
      final box = _box(target);
      // `width` and `height` of the `<use>` default to the whole viewport.
      final width = _length(node, _width, _viewportWidth, _viewportWidth);
      final height = _length(node, _height, _viewportHeight, _viewportHeight);
      final savedWidth = _viewportWidth;
      final savedHeight = _viewportHeight;
      final (symbolStyle, _) = _styleHere(target);
      final turn = _matrixOf(target, symbolStyle);
      if (!turn.isIdentity) canvas.transform(turn.toMatrix4());
      final symbolOpacity = symbolStyle.opacity;
      if (symbolOpacity < 1) {
        canvas.saveLayer(
          null,
          ui.Paint()..color = ui.Color.fromRGBO(0, 0, 0, symbolOpacity),
        );
      }
      if (!_overflows(target)) {
        canvas.clipRect(ui.Rect.fromLTWH(0, 0, width, height));
      }
      if (box != null) {
        _fit(canvas, target, box, width, height);
        _viewportWidth = box.$3;
        _viewportHeight = box.$4;
      }
      final (_, symbol) = _styleHere(target);
      _copyParent = symbol;
      _children(canvas, target);
      if (symbolOpacity < 1) canvas.restore();
      _viewportWidth = savedWidth;
      _viewportHeight = savedHeight;
    } else if (name == 'svg') {
      // The size of the `<use>` replaces the size of an `<svg>` it shows.
      final hasWidth = arena.hasAttribute(node, _width);
      final hasHeight = arena.hasAttribute(node, _height);
      final useWidth = switch (hasWidth) {
        true => _length(node, _width, _viewportWidth),
        false => null,
      };
      final useHeight = switch (hasHeight) {
        true => _length(node, _height, _viewportHeight),
        false => null,
      };
      _useSize = (target, useWidth, useHeight);
      _element(canvas, target);
      _useSize = null;
    } else {
      _drawCopy(canvas, target);
    }
    _copyParent = outer;
    canvas.restore();
    _depth--;
  }

  /// Elements drawn since the process started; for tests.
  static int elementsDrawn = 0;

  /// What copies of an element drew, by the element, the style the copy
  /// inherits and the viewport, kept while the document is drawn: a copy
  /// alike to one drawn before is that picture again, as the 27 stars of
  /// the flag of Brazil, each a dozen elements deep in `<use>`, are.
  final Map<(int, int, double, double), ui.Picture> _copies = {};

  /// How many elements each picture of [_copies] drew.
  final Map<(int, int, double, double), int> _copyWeights = {};

  /// Elements drawn by this paint, a copy replayed counting all it drew.
  var _drawn = 0;

  /// The most elements one paint draws: copies of copies of a `<use>` can
  /// stand for more elements than any picture could draw in time.
  static const int maxElements = 500000;

  /// Copies being recorded, and whether one met something that reads
  /// where it is drawn, which a picture replayed elsewhere would get wrong.
  var _recordingCopies = 0;
  var _copyReadsPlace = false;

  void _forgetInstances() {
    _textLayout.keepsLayouts = false;
    for (final picture in _copies.values) {
      picture.dispose();
    }
    _copies.clear();
    _copyWeights.clear();
    _copyPlain.clear();
  }

  /// Draws the copy of [target] a `<use>` shows, from what an alike copy
  /// drew when it is one whose picture does not depend on where it is.
  void _drawCopy(ui.Canvas canvas, int target) {
    final parent = _copyParent;
    final keeps =
        parent != null &&
        parent.scope.isEmpty &&
        _plainPaints(_pool[parent.styleId]) &&
        _plainCopy(target, 0);
    if (!keeps) {
      _element(canvas, target);
      return;
    }
    final key = (target, parent.styleId, _viewportWidth, _viewportHeight);
    if (_copies[key] case final kept?) {
      final weight = _copyWeights[key] ?? 0;
      if (_drawn + weight > maxElements) return;
      _drawn += weight;
      canvas.drawPicture(kept);
      return;
    }
    final before = _drawn;
    final recorder = ui.PictureRecorder();
    final outerReads = _copyReadsPlace;
    _copyReadsPlace = false;
    _recordingCopies++;
    _element(ui.Canvas(recorder), target);
    _recordingCopies--;
    final picture = recorder.endRecording();
    canvas.drawPicture(picture);
    if (_copyReadsPlace) {
      picture.dispose();
    } else {
      _copies[key] = picture;
      _copyWeights[key] = _drawn - before;
    }
    _copyReadsPlace = outerReads || _copyReadsPlace;
  }

  /// Whether the paints [style] passes down are colours, not paint servers
  /// laid out on the `<use>`'s box or the context's paints.
  static bool _plainPaints(ComputedStyle style) =>
      style.kindOf(Prop.fill) != ValueKind.atom &&
      style.kindOf(Prop.stroke) != ValueKind.atom;

  final Map<int, bool> _copyPlain = {};

  /// Whether [node] and what it holds are shapes, groups and copies of
  /// such, painted in colours, with no clip, mask, filter, marker, blend or
  /// effect on the stroke: what they draw depends on nothing but their
  /// styles and the viewport.
  bool _plainCopy(int node, int depth) {
    if (_copyPlain[node] case final known?) return known;
    if (depth > 8) return false;
    _copyPlain[node] = false;
    final plain = _plainHere(node, depth);
    _copyPlain[node] = plain;
    return plain;
  }

  bool _plainHere(int node, int depth) {
    if (!arena.isElement(node)) return true;
    final name = _atoms.resolve(arena.tagAtom[node]);
    if (_hidden.contains(name)) return true;
    if (name != 'use' && !_drawsInPlace.contains(name)) return false;
    final style = styleOf(node);
    final effects =
        !_plainPaints(style) ||
        style.rawAtom(Prop.clipPath) >= 0 ||
        style.rawAtom(Prop.filter) >= 0 ||
        style.rawAtom(Prop.mixBlendMode) >= 0 ||
        style.rawAtom(Prop.vectorEffect) >= 0 ||
        _markers.hasMarkers(style) ||
        _masking.maskOf(node, style) != DocumentArena.noNode;
    if (effects) return false;
    if (name == 'use') {
      final target = _referenced(node);
      return target == DocumentArena.noNode || _plainCopy(target, depth + 1);
    }
    var child = arena.firstChildIdx[node];
    while (child != DocumentArena.noNode) {
      if (!_plainCopy(child, depth + 1)) return false;
      child = arena.nextSiblingIdx[child];
    }
    return true;
  }

  // ───────────── text ─────────────

  void _drawText(ui.Canvas canvas, int node, ComputedStyle style) {
    _activeCanvas = canvas;
    _textLayout.draw(canvas, node, style);
  }
}

/// The parts of a shape `paint-order` orders.
enum _PaintPart { fill, stroke, markers }

/// What the `filter` of an element asks for.
sealed class _Filter {
  const _Filter();
}

final class _NoFilter extends _Filter {
  const _NoFilter();
}

/// A filter that hides the element: one without primitives.
final class _BrokenFilter extends _Filter {
  const _BrokenFilter();
}

/// CSS filter functions: `blur()`, `drop-shadow()` and the color ones.
final class _FilterFunctions extends _Filter {
  const _FilterFunctions(this.functions);

  final List<(String, String)> functions;
}

/// Filters applied one after the other, each to what the ones before it
/// drew.
final class _FilterChain extends _Filter {
  const _FilterChain(this.steps);

  final List<_Filter> steps;
}

final class _FilterElement extends _Filter {
  const _FilterElement(this.element);

  final int element;
}

/// The style of an element whose paints `context-fill` and
/// `context-stroke` name, and the context it was drawn in.
final class _PaintContext {
  _PaintContext(this.style, this.outer, {this.space, this.measure});

  final ComputedStyle style;
  final _PaintContext? outer;

  /// The canvas transform of the context element's user space, and its box
  /// there, which its paint servers are laid out on; `null` for a marker's
  /// shape, whose own box serves.
  final Affine? space;
  final ui.Rect? Function()? measure;
  late final ui.Rect? bounds = measure?.call();
}
