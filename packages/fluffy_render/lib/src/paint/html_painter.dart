import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/interaction/selection/selection.dart';
import 'package:fluffy_render/src/layout/collapsed_borders.dart';
import 'package:fluffy_render/src/layout/first_line_styles.dart';
import 'package:fluffy_render/src/layout/layout.dart';
import 'package:fluffy_render/src/layout/range_parts.dart';
import 'package:fluffy_render/src/layout/transform_style.dart';
import 'package:fluffy_render/src/paint/background_painter.dart';
import 'package:fluffy_render/src/paint/blend_plan.dart';
import 'package:fluffy_render/src/paint/border_image.dart';
import 'package:fluffy_render/src/paint/border_ring.dart';
import 'package:fluffy_render/src/paint/box_decoration.dart';
import 'package:fluffy_render/src/paint/box_shadow_painter.dart';
import 'package:fluffy_render/src/paint/broken_image_icon.dart';
import 'package:fluffy_render/src/paint/clip_shape.dart';
import 'package:fluffy_render/src/paint/control_painter.dart';
import 'package:fluffy_render/src/paint/field_geometry.dart';
import 'package:fluffy_render/src/paint/filter_effect.dart';
import 'package:fluffy_render/src/paint/focus_ring.dart';
import 'package:fluffy_render/src/paint/moving_recordings.dart';
import 'package:fluffy_render/src/paint/page_layers.dart';
import 'package:fluffy_render/src/paint/segment_canvas.dart';
import 'package:fluffy_render/src/text/svg_text_styles.dart';
import 'package:fluffy_render/src/text/text_shadows.dart';
import 'package:fluffy_svg/fluffy_svg.dart';

/// Which of a context's deferred boxes a flush paints: a negative `z-index`
/// goes under the content, found only once the rest is painted.
enum _Layers { all, negative, nonNegative }

/// A box left for the positioned layer of its stacking context. Kept in a
/// pool, so a frame allocates none once the pool has grown.
final class _Deferred {
  var node = 0;
  var originX = 0.0;
  var originY = 0.0;
  var z = 0;
  var rank = 0;
  var order = 0;

  /// How near the viewer it stands in its context's shared 3D space, 0
  /// outside one.
  var depth = 0.0;

  /// What the clipping boxes it was sent on from cut it to, for a box with a
  /// negative `z-index` painted under its stacking context's content.
  ui.Rect? clip;

  /// How the boxes it stands in mirror it, when they mirror what they hold.
  Reflection? mirror;
}

/// The boxes left for one stacking context's positioned layer, or for a
/// clipping box that is not one, which paints those of its positioned
/// descendants under its own clip and scroll.
final class _Context {
  final List<_Deferred> deferred = [];

  /// The box whose layer this is.
  var owner = DocumentArena.noNode;

  /// Where boxes with a negative `z-index` go instead, for a box that is
  /// not a stacking context: under its stacking context's content.
  _Context? up;

  /// The padding box of the clipping box this context is for, which still
  /// cuts the boxes it sends [up].
  ui.Rect? clip;

  /// How far the clipping box this context is for has scrolled its content,
  /// which boxes sent [up] move with.
  ui.Offset scroll = ui.Offset.zero;
}

/// A box that moves with the scroll offset, left out of a recorded page and
/// painted on top of it each frame: a fixed box, or a sticky one.
final class _Moving {
  const _Moving(
    this.node,
    this.parentX,
    this.parentY,
    this.fixed, {
    this.backdrop = false,
  });

  final int node;
  final double parentX;
  final double parentY;
  final bool fixed;

  /// Whether it is the `::backdrop` of [node], not the box itself.
  final bool backdrop;
}

/// The fixed and sticky boxes a [HtmlPainter.paintPage] call left out, to
/// paint on top of the recording with [HtmlPainter.paintMoving].
final class MovingBoxes {
  const MovingBoxes._(this._boxes);

  /// The boxes of several recordings shown together, each once, in the order
  /// they were first found.
  factory MovingBoxes.merge(Iterable<MovingBoxes> parts) {
    final seen = <int>{};
    return MovingBoxes._([
      for (final part in parts)
        for (final box in part._boxes)
          if (seen.add(box.node * 2 + (box.backdrop ? 1 : 0))) box,
    ]);
  }

  static const none = MovingBoxes._([]);

  final List<_Moving> _boxes;

  bool get isEmpty => _boxes.isEmpty;
}

/// Paints a laid-out document: backgrounds, borders, text, list markers,
/// replaced content and form controls, in CSS stacking order. Subtrees outside
/// the visible rectangle are skipped using the overflow extents recorded at
/// layout time, and long child lists are searched rather than walked.
final class HtmlPainter {
  HtmlPainter(this.document, {this.showScrollbars = true})
    : _controls = ControlPainter(document.layout),
      _backgrounds = BackgroundPainter(
        document.arena.atoms,
        zeroAdvance: document.layout.text.zeroAdvance,
        rootFontSize: () => document.layout.rootFontSize,
      ),
      _shadows = BoxShadowPainter(
        document.arena.atoms,
        () => (
          rootFontSize: document.layout.rootFontSize,
          viewportWidth: document.layout.viewportWidth,
          viewportHeight: document.layout.viewportHeight,
        ),
      ),
      _borderImages = BorderImagePainter(document.arena.atoms),
      _svgEmbeds = _PageSvgEmbeds(document.layout) {
    _backgrounds.viewport = _fixedBackgroundArea;
    _backgrounds.containerBasis = _engine.styles.containerUnitBasis;
  }

  /// The view a fixed background is placed against: it stands still as the
  /// page scrolls, so a page recorded to be replayed at any scroll offset
  /// no longer is.
  ui.Rect _fixedBackgroundArea() {
    if (_splitsMoving) _scrollBound = true;
    return ui.Rect.fromLTWH(
      _engine.scrolledAcross,
      _scrollY,
      _engine.viewportWidth,
      _engine.viewportHeight,
    );
  }

  final FluffyDocument document;

  /// Whether scroll containers draw their overlay scrollbars.
  final bool showScrollbars;

  /// Whether the text of each paragraph is recorded once and played back
  /// after, for a page drawn again frame after frame; a page drawn once
  /// into a picture of its own and let go of draws its text straight in.
  bool recordsText = true;
  final ControlPainter _controls;
  final BackgroundPainter _backgrounds;
  final BoxShadowPainter _shadows;
  final BorderImagePainter _borderImages;
  late final SvgRenderer _svg = SvgRenderer(
    arena: document.arena,
    styles: document.styles,
    text: SvgTextStyles(document.layout.text),
    embeds: _svgEmbeds,
    foreignContent: _paintForeign,
  );

  /// Paints the page again once the shaders of an SVG filter primitive
  /// drawn before they arrived are there (see [SvgFilterShaders]).
  void _repaintForShaders() {
    if (!_svg.waitsForShaders) return;
    _svg.waitsForShaders = false;
    if (_awaitsShaders) return;
    _awaitsShaders = true;
    SvgFilterShaders.whenLoaded(() {
      _awaitsShaders = false;
      document.notifyRepaint();
    });
  }

  var _awaitsShaders = false;

  /// Paints the HTML content of the `<foreignObject>` [node] as a stacking
  /// context of its own, its corner at the origin of [canvas].
  void _paintForeign(ui.Canvas canvas, int node) {
    final context = _openContext(null, node);
    final savedAbsolute = _absoluteTarget;
    final savedFixed = _fixedTarget;
    _absoluteTarget = context;
    _fixedTarget = context;
    const everything = ui.Rect.largest;
    _paintBox(
      canvas,
      node,
      -_engine.x(node),
      -_engine.y(node),
      everything,
      context,
    );
    _flush(canvas, context, everything);
    _absoluteTarget = savedAbsolute;
    _fixedTarget = savedFixed;
    _closeContext(context);
  }

  final _PageSvgEmbeds _svgEmbeds;
  final BoxDecorationPainter _decoration = BoxDecorationPainter();
  final ui.Paint _layerPaint = ui.Paint();
  final ui.Paint _blendPaint = ui.Paint();
  late final BlendPlan _blends = BlendPlan(document.layout);
  final ui.Paint _imagePaint = ui.Paint();
  final ui.Paint _selectionPaint = ui.Paint();
  late final PageSelection _selection = PageSelection.of(document);
  final ui.Paint _caretPaint = ui.Paint();
  late final ThreeDSpace _space = ThreeDSpace(document.layout);

  /// Per box that shares its 3D space with its children, while they are
  /// painted: its matrix from the plane its 3D space is flattened into.
  final Map<int, TransformMatrix> _accumulated = {};
  static final TransformMatrix _identity = TransformMatrix.identity();

  LayoutEngine get _engine => document.layout;

  /// Releases the shaders the painter kept between frames.
  void dispose() {
    _backgrounds.shaders.clear();
    disposeBrokenImageIcon();
    _movingRecordings.dispose();
  }

  /// Sticky boxes [paintMoving] recorded once and replays each frame at
  /// where they stick, each kept while nothing it depends on changed.
  late final MovingRecordings _movingRecordings = MovingRecordings(document);

  /// Frames a sticky box is painted in, with nothing in it changing, before
  /// it is recorded. A recording draws the whole box, where a frame draws
  /// what shows of it, so it pays only for a box that stays as it is: while
  /// developer.mozilla.org loads, a recording of its two sidebars for each
  /// state of the page doubled its frames, 21 ms to 43, as it was scrolled.
  static const int framesBeforeRecording = 3;

  /// The sticky box [paintMoving] records at its place in the flow.
  var _unstuck = DocumentArena.noNode;

  /// Sticky boxes [paintMoving] replayed from a recording, for tests and
  /// profiling.
  int movingReplays = 0;

  /// Whether everything that changed since the last frame drawn with
  /// [paintMoving] lies inside the fixed and sticky [boxes] a recording of
  /// the page left out, which leaves that recording right: the table of
  /// contents of developer.mozilla.org marking the section in view had the
  /// whole view recorded again.
  bool changeStaysIn(Iterable<MovingBoxes> boxes) =>
      _movingRecordings.changeStaysIn({
        for (final part in boxes)
          for (final box in part._boxes) box.node,
      });

  /// Sticky boxes [paintMoving] recorded, for tests and profiling.
  int get movingRecordings => _movingRecordings.recordings;

  /// Boxes painted in the last frame, for tests and profiling.
  int boxesPainted = 0;

  double _scrollY = 0;

  /// How far the page was scrolled across since the fixed boxes were placed,
  /// which stand against the view where the root moves under it.
  double get _acrossSinceLayout =>
      _engine.scrolledAcross - _engine.acrossAtLayout;

  /// Paints the document for the document-space rectangle [visible].
  /// [scrollY], where the view's top stands for fixed and sticky boxes, is
  /// the top of [visible] unless given: a page drawn a band at a time
  /// gives the scroll offset the whole page has.
  void paint(ui.Canvas canvas, ui.Rect visible, {double? scrollY}) {
    _splitsMoving = false;
    _paintDocument(canvas, visible, scrollY: scrollY);
  }

  final List<_Moving> _moving = [];
  var _splitsMoving = false;
  var _wrapDepth = 0;
  var _scrollBound = false;

  /// Whether what [paintPage] recorded stays right at any scroll offset:
  /// false when a fixed or sticky box sits inside a clip, transform or layer
  /// and so could not be left out.
  bool get pageIsScrollFree => !_scrollBound;

  /// Whether [paintPage] left boxes to [paintMoving].
  bool get hasMovingBoxes => _moving.isNotEmpty;

  /// Paints the document for the document-space rectangle [region] without
  /// the fixed and sticky boxes, which [paintMoving] adds, so the result can
  /// be replayed at any scroll offset inside [region]. Returns the boxes it
  /// left out.
  MovingBoxes paintPage(ui.Canvas canvas, ui.Rect region) {
    _splitsMoving = true;
    _moving.clear();
    _scrollBound = false;
    _wrapDepth = 0;
    _paintDocument(canvas, region);
    _splitsMoving = false;
    if (_moving.isEmpty) return MovingBoxes.none;
    return MovingBoxes._(List.of(_moving));
  }

  /// The layers [paintLayers] is recording, and the canvas it records them
  /// on.
  PageLayers? _layers;
  SegmentCanvas? _segments;

  /// The animated box being recorded on its own, painted without its
  /// transform and opacity.
  var _flattening = DocumentArena.noNode;

  static const ui.Rect _everywhere = ui.Rect.fromLTRB(-1e9, -1e9, 1e9, 1e9);

  /// Records the page for [region] as [paintPage] does, with each box whose
  /// transform or opacity an animation drives recorded on its own between
  /// segments of the rest, so [replay] can show a later frame of the
  /// animations without recording the page again.
  PageLayers paintLayers(ui.Rect region) {
    final layers = PageLayers();
    final canvas = SegmentCanvas();
    _layers = layers;
    _segments = canvas;
    try {
      layers.moving = paintPage(canvas, region);
    } finally {
      _layers = null;
      _segments = null;
    }
    if (canvas.finish() case final picture?) layers.parts.add(picture);
    return layers;
  }

  /// Draws [layers] with the animated values of now.
  void replay(ui.Canvas canvas, PageLayers layers) {
    for (final part in layers.parts) {
      switch (part) {
        case final ui.Picture picture:
          canvas.drawPicture(picture);
        case final LayeredBox box:
          _replayBox(canvas, box);
      }
    }
  }

  void _replayBox(ui.Canvas canvas, LayeredBox box) {
    final style = _engine.style(box.node);
    final animated = _engine.animated.of(box.node);
    final depth = canvas.getSaveCount();
    canvas.save();
    for (final op in box.state) {
      op(canvas);
    }
    final transform = _transformOf(
      style,
      animated,
      box.x,
      box.y,
      box.width,
      box.height,
    );
    if (transform != null) canvas.transform(transform.storage);
    final opacity = animated?.opacity ?? style.opacity;
    final blend = _blends.modeOf(style);
    if (opacity < 1 || blend != null) {
      _blendPaint
        ..color = ui.Color.fromRGBO(0, 0, 0, opacity)
        ..blendMode = blend ?? ui.BlendMode.srcOver;
      canvas.saveLayer(box.bounds, _blendPaint);
    }
    canvas.drawPicture(box.content);
    canvas.restoreToCount(depth);
  }

  /// Records the animated [node] on its own between two segments.
  void _composite(
    SegmentCanvas segments,
    PageLayers layers,
    int node,
    double parentX,
    double parentY,
    ui.Rect bounds,
    _Context context,
  ) {
    if (segments.endSegment() case final picture?) layers.parts.add(picture);
    final state = segments.state();
    final recorder = ui.PictureRecorder();
    final saved = _flattening;
    _flattening = node;
    // Fixed and sticky boxes inside move with it, so they cannot be left out.
    _wrapDepth++;
    try {
      _paintBox(
        ui.Canvas(recorder),
        node,
        parentX,
        parentY,
        _everywhere,
        context,
      );
    } finally {
      _wrapDepth--;
      _flattening = saved;
    }
    layers.parts.add(
      LayeredBox(
        node: node,
        x: bounds.left,
        y: bounds.top,
        width: _engine.width(node),
        height: _engine.height(node),
        bounds: bounds,
        state: state,
        content: recorder.endRecording(),
      ),
    );
  }

  /// Paints the boxes [paintPage] left out, for the viewport [visible]: the
  /// last call's, or [boxes].
  ///
  /// With [recordingsFor], sticky boxes are recorded once and replayed where
  /// they stick each frame, while that state the caller names holds and
  /// nothing in them changed: developer.mozilla.org's two sticky sidebars,
  /// painted whole for every frame of a scroll, were most of it.
  void paintMoving(
    ui.Canvas canvas,
    ui.Rect visible, {
    MovingBoxes? boxes,
    Object? recordingsFor,
  }) {
    final moving = boxes?._boxes ?? _moving;
    if (moving.isEmpty) return;
    _decoration.scale = _engine.deviceScale;
    if (recordingsFor != null) _movingRecordings.beginFrame(recordingsFor);
    _scrollY = visible.top;
    final context = _openContext(null, _engine.rootElement());
    final savedAbsolute = _absoluteTarget;
    final savedFixed = _fixedTarget;
    _absoluteTarget = context;
    _fixedTarget = context;
    for (final box in moving) {
      if (box.backdrop) {
        canvas.save();
        canvas.translate(_acrossSinceLayout, _scrollY);
        _paintBackdrop(canvas, box.node);
        canvas.restore();
        continue;
      }
      if (!box.fixed) {
        if (recordingsFor != null && _replayMoving(canvas, box)) continue;
        _paintBox(canvas, box.node, box.parentX, box.parentY, visible, context);
        continue;
      }
      canvas.save();
      canvas.translate(_acrossSinceLayout, _scrollY);
      _paintBox(
        canvas,
        box.node,
        box.parentX,
        box.parentY,
        visible.shift(ui.Offset(-_acrossSinceLayout, -_scrollY)),
        context,
      );
      canvas.restore();
    }
    _flush(canvas, context, visible);
    _absoluteTarget = savedAbsolute;
    _fixedTarget = savedFixed;
    _closeContext(context);
  }

  void _paintDocument(ui.Canvas canvas, ui.Rect visible, {double? scrollY}) {
    _decoration.scale = _engine.deviceScale;
    boxesPainted = 0;
    _accumulated.clear();
    _scrollY = scrollY ?? visible.top;
    final root = _engine.rootElement();
    if (root == DocumentArena.noNode) return;
    _backgroundSource = _canvasSource(root);
    final canvasColor = _canvasBackground();
    if (canvasColor >> 24 != 0) {
      _layerPaint.color = ui.Color(canvasColor);
      canvas.drawRect(visible, _layerPaint);
    }
    // A page with no background of its own has nothing behind its root
    // stacking context, so what blends in it blends with what the page
    // holds alone, not with whatever the host drew under the page.
    final transparentRoot = canvasColor >> 24 == 0 && _blends.isUsed;
    if (transparentRoot) {
      canvas.saveLayer(
        visible,
        _blendPaint
          ..blendMode = ui.BlendMode.srcOver
          ..color = const ui.Color(0xFF000000),
      );
    }
    _paintCanvasImages(canvas, root, visible);
    final context = _openContext(null, root);
    final savedAbsolute = _absoluteTarget;
    final savedFixed = _fixedTarget;
    final savedTop = _topContext;
    _absoluteTarget = context;
    _fixedTarget = context;
    final top = switch (_engine.arena.topLayer.isEmpty) {
      true => null,
      false => _openContext(null, root),
    };
    _topContext = top;
    switch (_engine.styles.usesNegativeZIndex) {
      case true:
        // Boxes with a negative z-index go under the content of the root
        // context, but are only found while that content and the boxes
        // above it are painted.
        final recorder = ui.PictureRecorder();
        final recording = ui.Canvas(recorder);
        _paintBox(recording, root, 0, 0, visible, context);
        _flush(recording, context, visible, layers: _Layers.nonNegative);
        final content = recorder.endRecording();
        _flush(canvas, context, visible, layers: _Layers.negative);
        canvas.drawPicture(content);
        content.dispose();
      case false:
        _paintBox(canvas, root, 0, 0, visible, context);
    }
    _flush(canvas, context, visible);
    // The top layer is over everything the page draws, in the order its
    // elements were added.
    if (top != null) {
      _flush(canvas, top, visible);
      _closeContext(top);
    }
    _topContext = savedTop;
    _absoluteTarget = savedAbsolute;
    _fixedTarget = savedFixed;
    _closeContext(context);
    if (transparentRoot) canvas.restore();
  }

  final List<_Deferred> _spareItems = [];
  final List<_Context> _spareContexts = [];

  /// Where an absolutely positioned box goes: the context of its containing
  /// block, unless a stacking context comes between, which keeps it.
  _Context? _absoluteTarget;

  /// Where a fixed box goes: the nearest stacking context's.
  _Context? _fixedTarget;

  /// Where the elements of the top layer go, whatever surrounds them.
  _Context? _topContext;

  _Context _openContext(_Context? up, int owner) {
    final context = switch (_spareContexts.isEmpty) {
      true => _Context(),
      false => _spareContexts.removeLast(),
    };
    context
      ..owner = owner
      ..up = up
      ..clip = null
      ..scroll = ui.Offset.zero;
    return context;
  }

  void _closeContext(_Context context) {
    _spareItems.addAll(context.deferred);
    context.deferred.clear();
    context.up = null;
    _spareContexts.add(context);
  }

  /// The element whose background covers the whole canvas: the root, or the
  /// body when the root has none.
  int _canvasSource(int root) {
    final rootStyle = _engine.style(root);
    if (rootStyle.backgroundColor >> 24 != 0 ||
        _backgrounds.hasImages(rootStyle)) {
      return root;
    }
    final body = document.byTag('body');
    if (body == DocumentArena.noNode) return root;
    return body;
  }

  var _backgroundSource = DocumentArena.noNode;

  int _canvasBackground() {
    if (_backgroundSource == DocumentArena.noNode) return 0;
    final own = _engine.style(_backgroundSource).backgroundColor;
    if (own >> 24 != 0) return own;
    return _engine.styles.canvasColor;
  }

  void _paintCanvasImages(ui.Canvas canvas, int root, ui.Rect visible) {
    if (_backgroundSource == DocumentArena.noNode) return;
    final style = _engine.style(_backgroundSource);
    if (!_backgrounds.hasImages(style)) return;
    final rootBox = ui.Rect.fromLTWH(
      0,
      0,
      math.max(_engine.width(root), visible.width),
      math.max(_engine.height(root), visible.height),
    );
    _backgrounds.paintImages(
      canvas,
      style,
      ui.RRect.fromRectAndRadius(visible, ui.Radius.zero),
      rootBox,
      _lookupImage,
      _lookupSvg,
      node: _backgroundSource,
    );
  }

  /// Draws the border of a box: its `border-image` once the image is there,
  /// the plain border before that or when there is none.
  /// The border box [box] of [node] as it is drawn, with the corners
  /// Chrome's theme gives a button it draws; whether it is such a button;
  /// and whether the page decorated the control or gave it a shadow, which
  /// have Chrome draw it by its CSS.
  (ui.RRect, bool, bool) _controlBox(
    int node,
    ComputedStyle style,
    ui.RRect box,
  ) {
    final control = switch (_engine.arena.tagAtom[node]) {
      Atoms.input || Atoms.button || Atoms.textarea => true,
      _ => false,
    };
    if (!control) return (box, false, false);
    final decorated =
        ControlPainter.decoratedByAuthor(style) || _shadows.hasShadow(style);
    final nativeButton = _controls.drawsNativeButton(node, style);
    if (!nativeButton) return (box, false, decorated);
    final shaped = ui.RRect.fromRectAndRadius(
      box.outerRect,
      const ui.Radius.circular(ControlPainter.nativeButtonRadius),
    );
    return (shaped, true, decorated);
  }

  /// Paints the background and border of [node], split between the columns
  /// of a multi-column container into [fragments] (the left, top, width and
  /// height of each from [x], [y]): each shows its stretch of the box as if
  /// they were set end to end, so the first alone has the top edge and the
  /// last alone the bottom, as Chrome slices a box.
  void _paintFragments(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    double x,
    double y,
    Float64List fragments, {
    required bool propagated,
  }) {
    var whole = 0.0;
    for (var index = 3; index < fragments.length; index += 4) {
      whole += fragments[index];
    }
    var before = 0.0;
    for (var index = 0; index + 3 < fragments.length; index += 4) {
      final left = x + fragments[index];
      final top = y + fragments[index + 1];
      final width = fragments[index + 2];
      final height = fragments[index + 3];
      final sliceTop = top - before;
      final slice = _decoration.roundedBox(style, left, sliceTop, width, whole);
      canvas
        ..save()
        ..clipRect(ui.Rect.fromLTWH(left, top, width, height));
      if (!propagated) {
        _decoration.paintBackground(canvas, style, slice);
        if (_backgrounds.hasImages(style)) {
          final box = BoxMetrics(style, width, _engine.units);
          _backgrounds.paintImages(
            canvas,
            style,
            slice,
            ui.Rect.fromLTRB(
              left + box.borderLeft,
              sliceTop + box.borderTop,
              left + width - box.borderRight,
              sliceTop + whole - box.borderBottom,
            ),
            _lookupImage,
            _lookupSvg,
            fixedScrolls: _fixedScrolls(node, style),
            node: node,
          );
        }
      }
      _paintBorders(canvas, style, slice);
      canvas.restore();
      if (index == 0 && style.display == Kw.listItem) {
        _controls.paintMarker(canvas, node, style, left, top, width);
      }
      before += height;
    }
  }

  /// Draws the rules of a multi-column container of [style] whose border
  /// box stands at [x], [y], from [rules] as the layout keeps them: one
  /// between each two columns of a row that both hold content, centred in
  /// their gap, as tall as the row (the last down to the content box's
  /// bottom), on whole device pixels, drawn as Chrome draws the left side of
  /// a border, the right side when the columns run from the right. A
  /// scroll container cuts them off at its padding box, as it does the
  /// columns past its edge; `overflow: clip` does not.
  void _paintColumnRules(
    ui.Canvas canvas,
    ComputedStyle style,
    double x,
    double y,
    double width,
    double height,
    Float64List rules,
  ) {
    final lineStyle = style.keywordOf(Prop.columnRuleStyle);
    if (lineStyle == Kw.none || lineStyle == Kw.hidden) return;
    final thick = style.pxOf(Prop.columnRuleWidth);
    if (thick <= 0) return;
    final color = switch (style.kindOf(Prop.columnRuleColor)) {
      ValueKind.currentColor => style.color,
      _ => style.numberOf(Prop.columnRuleColor).toInt(),
    };
    if (color >> 24 == 0) return;
    final left = x + rules[0];
    final step = rules[1] + rules[2];
    final halfGap = rules[2] / 2;
    final count = rules[3].toInt();
    final fromRight = rules[4] != 0;
    final lastEnds = rules[5] != 0;
    final box = BoxMetrics(style, width, _engine.units);
    final contentBottom = y + height - box.borderBottom - box.paddingBottom;
    final scale = _engine.deviceScale;
    final clipped = style.isScrollContainer;
    if (clipped) {
      canvas
        ..save()
        ..clipRect(
          ui.Rect.fromLTRB(
            x + box.borderLeft,
            y + box.borderTop,
            x + width - box.borderRight,
            y + height - box.borderBottom,
          ),
        );
    }
    double snap(double value) => (value * scale).roundToDouble() / scale;
    final side = switch (fromRight) {
      true => 1,
      false => 3,
    };
    final widths = [0.0, 0.0, 0.0, 0.0];
    final styles = [Kw.none, Kw.none, Kw.none, Kw.none];
    styles[side] = lineStyle;
    final colors = [color, color, color, color];
    for (var at = _rulesHead; at + 2 < rules.length; at += 3) {
      final used = rules[at + 2].toInt();
      if (used < 2) continue;
      final top = y + rules[at];
      final last = at + 3 >= rules.length;
      final bottom = switch (last && lastEnds) {
        true => math.max(top, contentBottom),
        false => top + rules[at + 1],
      };
      for (var column = 1; column < used; column++) {
        final place = switch (fromRight) {
          true => count - column,
          false => column,
        };
        final centre = left + place * step - halfGap;
        final rect = ui.Rect.fromLTRB(
          snap(centre - thick / 2),
          snap(top),
          snap(centre + thick / 2),
          snap(bottom),
        );
        if (rect.isEmpty) continue;
        widths[side] = rect.width;
        BorderRing.paint(
          canvas,
          ui.RRect.fromRectAndCorners(rect),
          widths,
          styles,
          colors,
          scale: scale,
        );
      }
    }
    if (clipped) canvas.restore();
  }

  /// Whether [node] is a table whose borders collapse, or a cell of one,
  /// whose borders the table paints ([_paintCollapsedBorders]).
  bool _tablePaintsBorder(int node) {
    final table = _engine.collapsed.tableOf(node);
    if (table == null) return false;
    final lines = _engine.store.collapsedLines[table];
    if (lines == null) return false;
    return _engine.collapsed.fits(table, lines);
  }

  List<CollapsedSegment>? _collapsedSegments(int table) {
    final lines = _engine.store.collapsedLines[table];
    if (lines == null) return null;
    return _engine.collapsed.segmentsOf(table, lines);
  }

  /// Paints the borders of [table], whose border box is at [x], [y], if
  /// they collapse: each border that wins a grid line whole, centred on it,
  /// over the cells' backgrounds, as Chrome paints them; a line along the
  /// rows as the top side of a border, one between columns as the left.
  void _paintCollapsedBorders(ui.Canvas canvas, int table, double x, double y) {
    if (_engine.collapsed.tableOf(table) != table) return;
    final segments = _collapsedSegments(table);
    if (segments == null) return;
    final scale = _engine.deviceScale;
    double snap(double value) => (value * scale).roundToDouble() / scale;
    for (final segment in segments) {
      final rect = ui.Rect.fromLTRB(
        snap(x + segment.left),
        snap(y + segment.top),
        snap(x + segment.right),
        snap(y + segment.bottom),
      );
      if (rect.isEmpty) continue;
      final side = switch (segment.horizontal) {
        true => 0,
        false => 3,
      };
      final widths = [0.0, 0.0, 0.0, 0.0];
      widths[side] = switch (segment.horizontal) {
        true => rect.height,
        false => rect.width,
      };
      final styles = [Kw.none, Kw.none, Kw.none, Kw.none];
      styles[side] = segment.style;
      final colors = [
        segment.color,
        segment.color,
        segment.color,
        segment.color,
      ];
      BorderRing.paint(
        canvas,
        ui.RRect.fromRectAndCorners(rect),
        widths,
        styles,
        colors,
        scale: scale,
      );
    }
  }

  /// Whether a box of [display] is a table row or row group, whose
  /// background its cells draw.
  static bool _isRowPart(int display) =>
      display == Kw.tableRow ||
      display == Kw.tableRowGroup ||
      display == Kw.tableHeaderGroup ||
      display == Kw.tableFooterGroup;

  /// Whether [node] is a row group: a box of a row group's display, or a
  /// `thead`, `tbody` or `tfoot`, which holds its rows as `contents` here.
  bool _isRowGroup(int node) {
    final display = _engine.style(node).display;
    if (_isRowPart(display) && display != Kw.tableRow) return true;
    final tag = _engine.arena.tagAtom[node];
    return display == Kw.contents &&
        (tag == Atoms.tbody || tag == Atoms.thead || tag == Atoms.tfoot);
  }

  /// Draws under the table cell [cell], whose border box is [cellBox] and
  /// whose row stands at [rowX], [rowY], the backgrounds of its table's
  /// column groups and columns, of its row group and then of its row, each
  /// placed in its own box and cut to the cell, as Chrome paints them.
  void _paintRowParts(
    ui.Canvas canvas,
    int cell,
    ui.Rect cellBox,
    double rowX,
    double rowY,
  ) {
    final engine = _engine;
    final store = engine.store;
    final parent = engine.arena.parentIdx[cell];
    if (parent < 0) return;
    final inRow = engine.style(parent).display == Kw.tableRow;
    if (store.tableColumns.isNotEmpty) {
      // The table, past the row and its group, which hold their boxes
      // from the table's corner.
      var table = parent;
      var tableX = rowX;
      var tableY = rowY;
      if (inRow) {
        tableX = rowX - engine.x(parent) - store.offsetX[parent];
        tableY = rowY - engine.y(parent) - store.offsetY[parent];
        table = engine.arena.parentIdx[parent];
        if (table >= 0 && _isRowGroup(table)) {
          table = engine.arena.parentIdx[table];
        }
      }
      final columns = switch (table < 0) {
        true => null,
        false => store.tableColumns[table],
      };
      if (columns != null) {
        for (var at = 0; at + 5 < columns.length; at += 6) {
          final box = ui.Rect.fromLTWH(
            tableX + columns[at + 2],
            tableY + columns[at + 3],
            columns[at + 4],
            columns[at + 5],
          );
          if (!box.overlaps(cellBox)) continue;
          _paintPartBackground(canvas, columns[at].toInt(), box, cellBox);
        }
      }
    }
    if (!inRow) return;
    final row = parent;
    final group = engine.arena.parentIdx[row];
    if (group >= 0 && _isRowGroup(group)) {
      final groupX = rowX - engine.x(row) - store.offsetX[row];
      final groupY = rowY - engine.y(row) - store.offsetY[row];
      // The group's box holds its rows.
      var left = double.infinity;
      var top = double.infinity;
      var right = double.negativeInfinity;
      var bottom = double.negativeInfinity;
      for (final member in engine.flowChildren(group)) {
        if (engine.style(member).display != Kw.tableRow) continue;
        final memberX = engine.x(member) + store.offsetX[member];
        final memberY = engine.y(member) + store.offsetY[member];
        left = math.min(left, memberX);
        top = math.min(top, memberY);
        right = math.max(right, memberX + engine.width(member));
        bottom = math.max(bottom, memberY + engine.height(member));
      }
      if (left < right && top < bottom) {
        _paintPartBackground(
          canvas,
          group,
          ui.Rect.fromLTRB(
            groupX + left,
            groupY + top,
            groupX + right,
            groupY + bottom,
          ),
          cellBox,
        );
      }
    }
    _paintPartBackground(
      canvas,
      row,
      ui.Rect.fromLTWH(rowX, rowY, engine.width(row), engine.height(row)),
      cellBox,
    );
  }

  /// Draws the background of the table part [part] placed in [box], cut to
  /// [cellBox].
  void _paintPartBackground(
    ui.Canvas canvas,
    int part,
    ui.Rect box,
    ui.Rect cellBox,
  ) {
    final style = _engine.style(part);
    if (!style.isVisible) return;
    final images = _backgrounds.hasImages(style);
    final color = style.numberOf(Prop.backgroundColor).toInt();
    if (!images && color >> 24 == 0) return;
    final rounded = ui.RRect.fromRectAndCorners(box);
    canvas
      ..save()
      ..clipRect(cellBox);
    _decoration.paintBackground(canvas, style, rounded);
    if (images) {
      _backgrounds.paintImages(
        canvas,
        style,
        rounded,
        box,
        _lookupImage,
        _lookupSvg,
        fixedScrolls: _fixedScrolls(part, style),
        node: part,
      );
    }
    canvas.restore();
  }

  /// The numbers ahead of the rows in a container's column rules.
  static const int _rulesHead = 6;

  /// The colours Chrome's theme draws [node], a button it draws
  /// ([nativeButton]), in instead of its own while it is disabled or the
  /// mouse holds it down; `null` for any other box.
  Map<int, int>? _buttonTheme(int node, {required bool nativeButton}) {
    if (!nativeButton) return null;
    final arena = _engine.arena;
    final disabled = arena.hasAttribute(node, Atoms.disabled);
    final pressed = arena.stateFlags[node] & StateFlags.active != 0;
    if (!disabled && !pressed) return null;
    return switch (disabled) {
      true => BoxDecorationPainter.disabledColors,
      false => BoxDecorationPainter.pressedColors,
    };
  }

  void _paintBorders(
    ui.Canvas canvas,
    ComputedStyle style,
    ui.RRect box, {
    bool nativeLine = false,
    Map<int, int>? themed,
    Map<int, int>? sheetColors,
  }) {
    final url = _borderImages.urlOf(style);
    final gradient = _borderImages.gradientOf(style);
    if (url != null || gradient != null) {
      final widths = [
        style.pxOf(Prop.borderTopWidth),
        style.pxOf(Prop.borderRightWidth),
        style.pxOf(Prop.borderBottomWidth),
        style.pxOf(Prop.borderLeftWidth),
      ];
      // The border image area: the border box grown by the outsets.
      double px(CssValue length) => length.resolvePx(
        fontSize: style.fontSize,
        rootFontSize: _engine.rootFontSize,
        viewportWidth: _engine.viewportWidth,
        viewportHeight: _engine.viewportHeight,
      );
      final outsets = _borderImages.outsetsOf(style, widths, px);
      final outer = box.outerRect;
      final area = ui.Rect.fromLTRB(
        outer.left - outsets[3],
        outer.top - outsets[0],
        outer.right + outsets[1],
        outer.bottom + outsets[2],
      );
      final borderImage = switch (url) {
        final source? => switch (_lookupImage(source)) {
          final image? => (image, 1.0),
          null => switch (_lookupSvg(source)) {
            final vector? => _svgImage(source, vector, area),
            null => null,
          },
        },
        null => switch (gradient) {
          final text? => _gradientImage(style, text, area),
          null => null,
        },
      };
      if (borderImage case (final image, final scale)) {
        final drawn = _borderImages.paint(
          canvas,
          style,
          area,
          widths,
          image,
          scale: scale,
          px: px,
        );
        if (drawn) return;
      }
    }
    _decoration.paintBorders(
      canvas,
      style,
      box,
      scale: _engine.deviceScale,
      nativeLine: nativeLine,
      themed: themed,
      sheetColors: sheetColors,
    );
  }

  ui.Image? _lookupImage(String url) => _engine.replaced.imageForUrl(url);

  /// [gradient] drawn as a border image as large as [box], the border box
  /// whose border image it is, as a gradient has no size of its own, at
  /// the screen's pixels, with how many of them there are to a CSS pixel;
  /// `null` for an empty box or one too large to draw as an image.
  (ui.Image, double)? _gradientImage(
    ComputedStyle style,
    String gradient,
    ui.Rect box,
  ) {
    final size = ui.Rect.fromLTWH(0, 0, box.width, box.height);
    final shader = _backgrounds.gradientShader(style, gradient, size);
    if (shader == null) return null;
    return _drawnImage(
      (gradient, style.color),
      box.width,
      box.height,
      (canvas) => canvas.drawRect(size, ui.Paint()..shader = shader),
    );
  }

  /// The SVG [vector] at [source] drawn as a border image at its own size,
  /// or as large as the border box [box] when it has none, at the screen's
  /// pixels, with how many of them there are to a CSS pixel.
  (ui.Image, double)? _svgImage(String source, SvgImage vector, ui.Rect box) {
    final width = switch (vector.width > 0) {
      true => vector.width,
      false => box.width,
    };
    final height = switch (vector.height > 0) {
      true => vector.height,
      false => box.height,
    };
    return _drawnImage(
      (source, 0),
      width,
      height,
      (canvas) => vector.paint(canvas, ui.Rect.fromLTWH(0, 0, width, height)),
    );
  }

  /// What [draw] draws in [width] by [height] CSS pixels, as an image at
  /// the screen's pixels kept under [key], with how many of them there are
  /// to a CSS pixel; `null` when it is empty or too large to keep.
  (ui.Image, double)? _drawnImage(
    (String, int) key,
    double width,
    double height,
    void Function(ui.Canvas canvas) draw,
  ) {
    final scale = _engine.deviceScale;
    final pixelWidth = (width * scale).ceil();
    final pixelHeight = (height * scale).ceil();
    if (pixelWidth <= 0 || pixelHeight <= 0) return null;
    if (pixelWidth > 4096 || pixelHeight > 4096) return null;
    final (source, color) = key;
    final kept = (source, pixelWidth, pixelHeight, color);
    if (_borderImageCache[kept] case final image?) return (image, scale);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..scale(scale);
    draw(canvas);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(pixelWidth, pixelHeight);
    picture.dispose();
    if (_borderImageCache.length >= 32) {
      for (final old in _borderImageCache.values) {
        old.dispose();
      }
      _borderImageCache.clear();
    }
    _borderImageCache[kept] = image;
    return (image, scale);
  }

  final Map<(String, int, int, int), ui.Image> _borderImageCache = {};

  SvgImage? _lookupSvg(String url) => _engine.replaced.svgForUrl(url);

  bool _backgroundPropagated(int node) => node == _backgroundSource;

  /// How much of the inline box [node], laid out [height] tall as a box of
  /// its own to be raised or aligned on its line, stands above and below
  /// what its background and border fill: the content area of its font
  /// around its baseline, with its padding and border, as for any inline
  /// box (a negative room reaches past a line height smaller than the
  /// text). Nothing for any other box.
  (double, double) _roomAroundText(
    int node,
    ComputedStyle style,
    double width,
    double height,
  ) {
    if (style.display != Kw.inline) return (0.0, 0.0);
    final engine = _engine;
    final store = engine.store;
    final baseline = store.baseline[node];
    if (store.runs[node] == null || baseline.isNaN) return (0.0, 0.0);
    if (engine.writing.inUse && engine.writing.laysOutTurned(node)) {
      return (0.0, 0.0);
    }
    final area = engine.text.freshBoxes.contentArea(style);
    final metrics = BoxMetrics(style, width, engine.units);
    final above =
        baseline - area.ascent - metrics.paddingTop - metrics.borderTop;
    final below =
        height -
        baseline -
        area.descent -
        metrics.paddingBottom -
        metrics.borderBottom;
    return (above, below);
  }

  void _paintBox(
    ui.Canvas canvas,
    int node,
    double parentX,
    double parentY,
    ui.Rect visible,
    _Context context, {
    bool inFlow = false,
  }) {
    final engine = _engine;
    final style = engine.style(node);
    if (style.isDisplayNone) return;
    final stacks = engine.paintOrder.isStackingContext(node, style);
    // Met in the flow of its parent, a positioned box or a stacking context
    // waits for its stacking context's positioned layer.
    if (inFlow && (stacks || style.position != Kw.staticPosition)) {
      _defer(context, node, parentX, parentY);
      return;
    }
    // Not laid out yet: below what layout reached.
    if (engine.deferral.isDeferred(node)) return;
    if (engine.anchorHidden(node)) return;
    final store = engine.store;
    final nominalX = parentX + engine.x(node) + store.offsetX[node];
    final width = engine.width(node);
    final height = engine.height(node);
    final nominalY = parentY + engine.y(node) + store.offsetY[node];
    final sticky = style.position == Kw.sticky;
    final x = switch (sticky) {
      true => nominalX + _stickyShiftX(node, nominalX, width, parentX),
      false => nominalX,
    };
    // One that sticks in a box of its own stays put as the page scrolls.
    if (sticky && _splitsMoving && _engine.stickyPort(node) == null) {
      if (_wrapDepth == 0) {
        _moving.add(_Moving(node, parentX, parentY, false));
        return;
      }
      _scrollBound = true;
    }
    final y = switch (sticky) {
      true => nominalY + _stickyShift(node, nominalY, height, parentY),
      false => nominalY,
    };
    final extentRight = math.max(width, store.overflowRight[node]);
    final extentBottom = math.max(height, store.overflowBottom[node]);
    final animated = engine.animated.of(node);
    final flat = node == _flattening;
    // A box that 3D reaches is drawn whole each frame: how it looks follows
    // its ancestors' turns, which a recording of it alone would not.
    final threeD = _space.inUse && _space.touches(node, style);
    if (animated != null && !flat) {
      final layers = _layers;
      final segments = _segments;
      final splits =
          layers != null &&
          segments != null &&
          identical(canvas, segments) &&
          !segments.insideLayer &&
          !sticky &&
          !threeD;
      if (splits) {
        _composite(
          segments,
          layers,
          node,
          parentX,
          parentY,
          ui.Rect.fromLTWH(x, y, extentRight, extentBottom),
          context,
        );
        return;
      }
      // Frozen in a segment, so a replay would not move it.
      layers?.replayable = false;
    }
    var transform = switch ((flat, threeD)) {
      (true, _) => null,
      (false, false) => _transformOf(style, animated, x, y, width, height),
      (false, true) => _space.boxMatrix(
        node,
        style,
        left: x,
        top: y,
        width: width,
        height: height,
        parentLeft: parentX,
        parentTop: parentY,
        animated: animated?.transform,
      ),
    };
    if (threeD) {
      final shared = _space.sharesParentSpace(node);
      final placed = transform ?? _identity;
      final accumulated = switch (shared) {
        true => switch (_accumulated[engine.arena.flatParent(node)]) {
          final TransformMatrix parent => parent.multiply(placed),
          null => placed,
        },
        false => placed,
      };
      if (style.hidesBackface && accumulated.showsBack) return;
      final keeps = style.keeps3D;
      if (keeps) _accumulated[node] = accumulated;
      // Outside a shared 3D space the box is drawn flat into its parent's
      // plane; inside one, or starting one, depth carries on to its
      // children and is dropped where the picture meets the page.
      final flattens = !shared && !keeps;
      if (flattens && transform != null) transform = transform.flattened();
    }
    // Inside a transformed box the visible rectangle no longer applies, nor
    // inside one an animation moves.
    final area = switch (transform == null && !sticky && !flat) {
      true => visible,
      false => _everywhere,
    };
    final culled =
        transform == null &&
        animated == null &&
        !sticky &&
        store.escapes[node] & LayoutStore.escapesCull == 0 &&
        (x > visible.right ||
            y > visible.bottom ||
            x + extentRight < visible.left ||
            y + extentBottom < visible.top);
    if (culled) return;
    boxesPainted++;

    final clipPath = _clipOf(style, x, y, width, height);
    // A box clipped away entirely paints nothing, nor does what it holds.
    if (clipPath != null && clipPath.getBounds().isEmpty) return;
    if (transform != null) {
      canvas.save();
      canvas.transform(transform.storage);
    }
    if (clipPath != null) {
      canvas.save();
      canvas.clipPath(clipPath);
    }
    final opacity = switch (flat) {
      true => 1.0,
      false => (animated?.opacity ?? style.opacity) * _inlineFade(node),
    };
    final layered = opacity < 1;
    // A box that blends is drawn apart and laid over what is behind it as
    // its mode says, and a stacking context holding one is drawn apart too,
    // so the blend reaches only what that context holds.
    final blend = switch (flat) {
      true => null,
      false => _blends.modeOf(style),
    };
    final isolated =
        blend == null &&
        !flat &&
        stacks &&
        _blends.blendsInside(node) &&
        node != engine.rootElement();
    final blended = blend != null || isolated;
    // Layers take their bounds from what they draw: shadows, outlines and
    // boxes moved out of the box reach past its layout extent.
    if (blended) {
      canvas.saveLayer(
        null,
        _blendPaint
          ..color = const ui.Color(0xFF000000)
          ..blendMode = blend ?? ui.BlendMode.srcOver,
      );
    }
    if (layered) {
      _layerPaint.color = ui.Color.fromRGBO(0, 0, 0, opacity);
      canvas.saveLayer(null, _layerPaint);
    }
    // An `<svg>` applies its own filter to what it draws.
    final filter = switch (engine.arena.tagAtom[node] == Atoms.svg) {
      true => null,
      false => _filterOf(style),
    };
    // A `filter: url()` naming an SVG `<filter>` of the page draws the box
    // through it.
    final svgFilter = switch (filter == null &&
        engine.arena.tagAtom[node] != Atoms.svg) {
      true => _svgFilterOf(style),
      false => DocumentArena.noNode,
    };
    // A drop shadow needs what the box draws twice, so the box is recorded
    // and drawn through the filter's functions in order.
    final filterCanvas = canvas;
    final recordsForFilter =
        (filter?.hasShadow ?? false) || svgFilter != DocumentArena.noNode;
    final filterRecorder = switch (recordsForFilter) {
      true => ui.PictureRecorder(),
      false => null,
    };
    // Recorded at the scale the box is shown at, so what rasterizes inside
    // the recording (an SVG filter in it) has the device's pixels.
    final recordScale = switch (filterRecorder) {
      null => 1.0,
      _ => _recordingScale(filterCanvas),
    };
    if (filterRecorder != null) {
      canvas = ui.Canvas(filterRecorder);
      if (recordScale != 1) canvas.scale(recordScale);
    } else if (filter != null) {
      canvas.saveLayer(null, filter.paint());
    }
    final masked = _backgrounds.hasMask(style);
    if (masked) {
      canvas.saveLayer(
        ui.Rect.fromLTWH(x, y, extentRight, extentBottom),
        _layerPaint..color = const ui.Color(0xFF000000),
      );
    }
    final stackingContext = animated != null || clipPath != null || stacks;
    final clips = style.clipsContent && !_clipsOnlyItsPicture(node, style);
    final scrollsOwn = clips && !_propagatesOverflow(node);
    final wraps =
        transform != null ||
        clipPath != null ||
        layered ||
        blended ||
        filter != null ||
        masked ||
        scrollsOwn;
    if (wraps) _wrapDepth++;
    final positioned = style.position != Kw.staticPosition;
    // What an orthogonal flow holds is laid out turned, and drawn turned
    // back into the box.
    final turns = engine.writing.inUse && engine.writing.isRoot(node);
    // A clipping box paints the positioned boxes inside it under its clip
    // and scroll; one that is no stacking context sends those with a
    // negative `z-index` on to its stacking context, cut to its clip.
    final flushesHere = stackingContext || clips || turns;
    final inner = switch (flushesHere) {
      true => _openContext(switch (stackingContext) {
        true => null,
        false => context,
      }, node),
      false => null,
    };
    if (inner != null && clips && !stackingContext) {
      final metrics = BoxMetrics(style, width, engine.units);
      inner.clip = ui.Rect.fromLTRB(
        x + metrics.borderLeft,
        y + metrics.borderTop,
        x + width - metrics.borderRight,
        y + height - metrics.borderBottom,
      );
    }
    final active = inner ?? context;
    final savedAbsolute = _absoluteTarget;
    final savedFixed = _fixedTarget;
    if (stackingContext) {
      _absoluteTarget = active;
      _fixedTarget = active;
    } else if (positioned) {
      _absoluteTarget = active;
    }

    final visibleBox = style.isVisible;
    // A table's captions stand in its box, outside the border box its
    // background and border fill; an inline box set apart on its line holds
    // its line height, of which its background and border fill its text.
    // A fieldset's border runs through the middle of its legend.
    final legendBand = switch (store.legendBands.isEmpty) {
      true => null,
      false => store.legendBands[node],
    };
    final (roomAbove, roomBelow) = switch (legendBand) {
      (final shift, _, _, _)? => (shift, 0.0),
      null =>
        store.captionRoom[node] ?? _roomAroundText(node, style, width, height),
    };
    final boxY = y + roomAbove;
    final boxHeight = height - roomAbove - roomBelow;
    final (rounded, nativeButton, decorated) = _controlBox(
      node,
      style,
      _decoration.roundedBox(style, x, boxY, width, boxHeight),
    );
    final themed = _buttonTheme(node, nativeButton: nativeButton);
    final propagated = _backgroundPropagated(node);
    // `background-clip: text` shows the background only where the text is:
    // the background goes into a layer, and the text cuts it out.
    // Inside the mask such a box cuts its background out with, only text is
    // drawn, and it is drawn opaque.
    final masking = _maskDepth > 0;
    final textClip =
        visibleBox && !propagated && !masking && _clipsToText(style);
    // The text clips the background alone: the shadows and the border are
    // drawn round the layer it cuts, as Chrome draws them.
    if (textClip) _shadows.paintOuter(canvas, style, rounded);
    if (textClip) {
      canvas.saveLayer(
        ui.Rect.fromLTWH(x, y, extentRight, extentBottom),
        ui.Paint(),
      );
    }
    final nativeField =
        visibleBox &&
        !masking &&
        _controls.drawsNativeField(node, style, decorated: decorated);
    if (nativeField) {
      _shadows.paintOuter(canvas, style, rounded);
      _controls.paintNativeField(canvas, node, style, rounded.outerRect);
    }
    final fragments = switch (store.fragments.isEmpty) {
      true => null,
      false => store.fragments[node],
    };
    if (fragments != null && visibleBox && !masking) {
      _paintFragments(
        canvas,
        node,
        style,
        x,
        y,
        fragments,
        propagated: propagated,
      );
    } else if (visibleBox && !nativeField && !masking) {
      if (!propagated) {
        if (!textClip) _shadows.paintOuter(canvas, style, rounded);
        // The layers blend with each other and the colour, not with what is
        // behind the box.
        final blendsLayers = _backgrounds.blendsLayers(style);
        if (blendsLayers) canvas.saveLayer(rounded.outerRect, ui.Paint());
        // A background clipped to the padding or the content box keeps off
        // the border, or the border and the padding; one may be placed
        // against the border or the content box.
        final scrollArea = _localScrollArea(node, style, x, boxY, width);
        final clipsBoxes =
            scrollArea != null ||
            style.rawAtom(Prop.backgroundClip) >= 0 ||
            style.rawAtom(Prop.backgroundOrigin) >= 0;
        late final box = BoxMetrics(style, width, engine.units);
        final paddingBox = switch (clipsBoxes) {
          true => _decoration.paddingBox(style, rounded),
          false => null,
        };
        final contentBox = switch (paddingBox) {
          final padding? => _decoration.contentBox(
            padding,
            box.paddingLeft,
            box.paddingTop,
            box.paddingRight,
            box.paddingBottom,
          ),
          null => null,
        };
        final colorBox = switch ((paddingBox, contentBox)) {
          (final padding?, final content?) => _backgrounds.colorBox(
            style,
            rounded,
            padding,
            content,
          ),
          _ => rounded,
        };
        // A row's or row group's background shows under its cells only,
        // which draw it, not in the spacing between them.
        if (style.display == Kw.tableCell) {
          _paintRowParts(canvas, node, rounded.outerRect, parentX, parentY);
        }
        final rowPart = _isRowPart(style.display);
        if (!rowPart) {
          _decoration.paintBackground(
            canvas,
            style,
            colorBox,
            themed: themed,
          );
        }
        if (!rowPart && _backgrounds.hasImages(style)) {
          _backgrounds.paintImages(
            canvas,
            style,
            rounded,
            ui.Rect.fromLTRB(
              x + box.borderLeft,
              boxY + box.borderTop,
              x + width - box.borderRight,
              boxY + boxHeight - box.borderBottom,
            ),
            _lookupImage,
            _lookupSvg,
            fixedScrolls: _fixedScrolls(node, style),
            paddingBox: paddingBox,
            contentBox: contentBox,
            scrollArea: scrollArea,
            node: node,
          );
        }
        if (blendsLayers) canvas.restore();
        if (!textClip) {
          _shadows.paintInset(
            canvas,
            style,
            _decoration.paddingBox(style, rounded),
          );
        }
      }
      if (!textClip && !_tablePaintsBorder(node)) {
        // The legend leaves a gap in the top border as wide as it is.
        if (legendBand case (_, final left, final right, _)) {
          canvas
            ..save()
            ..clipRect(
              ui.Rect.fromLTRB(
                x + left,
                boxY - 1,
                x + right,
                boxY + style.pxOf(Prop.borderTopWidth) + 1,
              ),
              clipOp: ui.ClipOp.difference,
            );
        }
        _paintBorders(
          canvas,
          style,
          rounded,
          nativeLine:
              nativeButton ||
              _controls.drawsNativeInputLine(node, style, decorated: decorated),
          themed: themed,
          sheetColors: switch (nativeButton) {
            true => null,
            false => _controls.sheetButtonBorder(node, style),
          },
        );
        if (legendBand != null) canvas.restore();
      }
      // A marker outside the box is cut away by the box's own clip, as in
      // a browser, where a list item that hides its overflow shows none.
      final markerClipped =
          clips && style.keywordOf(Prop.listStylePosition) != Kw.inside;
      if (style.display == Kw.listItem && !markerClipped) {
        _controls.paintMarker(canvas, node, style, x, y, width);
      }
    }
    final rules = switch (store.columnRules.isEmpty) {
      true => null,
      false => store.columnRules[node],
    };
    if (rules != null && visibleBox && !masking) {
      _paintColumnRules(canvas, style, x, y, width, height, rules);
    }
    if (clips) {
      canvas.save();
      final metrics = BoxMetrics(style, width, engine.units);
      final padding = ui.Rect.fromLTRB(
        x + metrics.borderLeft,
        y + metrics.borderTop,
        x + width - metrics.borderRight,
        y + height - metrics.borderBottom,
      );
      final hasRadius =
          rounded.tlRadius != ui.Radius.zero ||
          rounded.trRadius != ui.Radius.zero ||
          rounded.brRadius != ui.Radius.zero ||
          rounded.blRadius != ui.Radius.zero;
      switch (hasRadius) {
        case true:
          canvas.clipRRect(
            _decoration.paddingBox(style, rounded),
            doAntiAlias: true,
          );
        case false:
          _clipToPixels(canvas, padding);
      }
    }
    if (visibleBox && !masking) {
      _paintReplaced(canvas, node, style, x, y, width, height);
    }
    // A scroll container moves its content under its own clip.
    final scroll = switch (clips && !_propagatesOverflow(node)) {
      true => engine.scrollOf(node),
      false => ui.Offset.zero,
    };
    final scrolled = scroll != ui.Offset.zero;
    if (scrolled && inner != null) inner.scroll = scroll;
    if (scrolled) {
      canvas.save();
      canvas.translate(-scroll.dx, -scroll.dy);
    }
    final contentArea = switch (scrolled) {
      true => area.shift(scroll),
      false => area,
    };
    if (textClip) {
      canvas.saveLayer(
        ui.Rect.fromLTWH(x, y, extentRight, extentBottom),
        ui.Paint()..blendMode = ui.BlendMode.dstIn,
      );
      _maskDepth++;
    }
    // Only a stacking context or a positioned clipping box keeps boxes with
    // a negative `z-index`, which go under its content.
    final reorders =
        inner != null &&
        inner.up == null &&
        !textClip &&
        _engine.styles.usesNegativeZIndex;
    final recorder = switch (reorders) {
      true => ui.PictureRecorder(),
      false => null,
    };
    final target = switch (recorder) {
      final recording? => ui.Canvas(recording),
      null => canvas,
    };
    if (turns) {
      target
        ..save()
        ..translate(x, y);
      engine.writing.turnCanvas(target, node, width, height);
      _paintChildren(target, node, 0, 0, _everywhere, active);
      if (visibleBox && !masking) _paintCollapsedBorders(target, node, 0, 0);
      _deferOutOfFlow(node, 0, 0, active);
      if (inner != null && recorder == null) {
        _flush(target, inner, _everywhere);
      }
      target.restore();
    } else {
      _paintMirrored(target, node, x, y, contentArea, active);
      if (visibleBox && !masking) _paintCollapsedBorders(target, node, x, y);
    }
    if (textClip) {
      _maskDepth--;
      canvas
        ..restore()
        ..restore();
      // A box in fragments draws its border with them.
      if (fragments == null) {
        _shadows.paintInset(
          canvas,
          style,
          _decoration.paddingBox(style, rounded),
        );
        _paintBorders(canvas, style, rounded, themed: themed);
      }
      // The text cut the background out; then the content is drawn as it
      // is over it, as Chrome draws it: text in its own color, and a child
      // with a clipped background of its own showing it over this one.
      if (!turns) _paintChildBoxes(canvas, node, x, y, contentArea, active);
    }
    if (!turns) _deferOutOfFlow(node, x, y, active);
    _absoluteTarget = savedAbsolute;
    _fixedTarget = savedFixed;
    if (inner != null) {
      if (recorder != null) {
        _flush(target, inner, contentArea, layers: _Layers.nonNegative);
        final content = recorder.endRecording();
        _flush(canvas, inner, contentArea, layers: _Layers.negative);
        canvas.drawPicture(content);
        content.dispose();
      }
      _flush(canvas, inner, contentArea);
      _closeContext(inner);
    }
    if (scrolled) canvas.restore();
    if (clips && !_propagatesOverflow(node)) {
      if (showScrollbars) {
        _paintScrollbars(canvas, node, style, x, y, width, height, scroll);
      }
    }
    if (clips) canvas.restore();
    if (masked) {
      // A mask layer may be clipped to or placed against the padding or
      // the content box.
      final boxes =
          style.rawAtom(Prop.maskClip) >= 0 ||
          style.rawAtom(Prop.maskOrigin) >= 0;
      final paddingBox = switch (boxes) {
        true => _decoration.paddingBox(style, rounded),
        false => null,
      };
      final contentBox = switch (paddingBox) {
        final padding? => _maskContentBox(style, padding, width),
        null => null,
      };
      _backgrounds.paintMask(
        canvas,
        style,
        rounded,
        _lookupImage,
        _lookupSvg,
        paddingBox: paddingBox,
        contentBox: contentBox,
      );
      canvas.restore();
    }
    if (visibleBox) _paintOutline(canvas, node, style, [rounded]);
    if (filterRecorder != null && svgFilter != DocumentArena.noNode) {
      canvas = filterCanvas;
      final content = filterRecorder.endRecording();
      _svg.drawFiltered(
        canvas,
        svgFilter,
        ui.Rect.fromLTWH(x, y, width, height),
        (target) => target
          ..save()
          ..scale(1 / recordScale)
          ..drawPicture(content)
          ..restore(),
      );
      _repaintForShaders();
      content.dispose();
    } else if (filterRecorder != null && filter != null) {
      canvas = filterCanvas;
      final content = filterRecorder.endRecording();
      canvas
        ..save()
        ..scale(1 / recordScale);
      filter.drawThrough(
        canvas,
        content,
        px: (length) => _lengthPx(length, style) * recordScale,
        currentColor: style.color,
        scale: recordScale,
      );
      canvas.restore();
      content.dispose();
    } else if (filter != null) {
      canvas.restore();
    }
    if (layered) canvas.restore();
    if (blended) canvas.restore();
    if (clipPath != null) canvas.restore();
    if (transform != null) canvas.restore();
    if (wraps) _wrapDepth--;
  }

  /// Clips [canvas] to the overflow clip [rect], each edge on the nearest
  /// pixel of the screen and no pixel half in, as Chrome snaps a clip
  /// without rounded corners; turned or skewed, it is clipped as it is.
  static void _clipToPixels(ui.Canvas canvas, ui.Rect rect) {
    final m = canvas.getTransform();
    final upright = m[1].abs() < 1e-9 && m[4].abs() < 1e-9;
    if (!upright || m[0] <= 0 || m[5] <= 0) {
      canvas.clipRect(rect);
      return;
    }
    double snapX(double value) =>
        ((value * m[0] + m[12]).roundToDouble() - m[12]) / m[0];
    double snapY(double value) =>
        ((value * m[5] + m[13]).roundToDouble() - m[13]) / m[5];
    canvas.clipRect(
      ui.Rect.fromLTRB(
        snapX(rect.left),
        snapY(rect.top),
        snapX(rect.right),
        snapY(rect.bottom),
      ),
      doAntiAlias: false,
    );
  }

  /// How many boxes that clip their background to their text have their
  /// mask being drawn: inside one, text is drawn opaque and nothing else.
  var _maskDepth = 0;

  final Map<int, ClipShape?> _clipPathCache = {};
  final Map<int, ClipShape?> _clipRectCache = {};

  /// Paints the outline of [node] around each of [boxes], a focus ring for
  /// `outline-style: auto` that follows the shape of a control the user
  /// agent draws.
  void _paintOutline(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    List<ui.RRect> boxes,
  ) {
    if (style.keywordOf(Prop.outlineStyle) != Kw.auto) {
      for (final box in boxes) {
        _backgrounds.paintOutline(
          canvas,
          style,
          box,
          scale: _engine.deviceScale,
        );
      }
      return;
    }
    final (radius, circular) = _ringShape(node, style);
    FocusRing.paint(
      canvas,
      style,
      boxes,
      _ringPaint,
      dark: _engine.styles.colorSchemes.styleIsDark(style),
      controlRadius: radius,
      circular: circular,
      scale: _engine.deviceScale,
    );
  }

  final ui.Paint _ringPaint = ui.Paint();

  /// The corners of the focus ring around [node]: those of the control the
  /// user agent draws it as, round for a radio button, or `null` for the
  /// box's own.
  (double?, bool) _ringShape(int node, ComputedStyle style) {
    if (style.keywordOf(Prop.appearance) == Kw.none) return (null, false);
    const drawn = (2.0, false);
    final arena = _engine.arena;
    return switch (arena.tagAtom[node]) {
      Atoms.button || Atoms.textarea => drawn,
      Atoms.input => switch ((arena.attribute(node, Atoms.typeAttr) ?? '')
          .toLowerCase()) {
        'radio' => (null, true),
        'range' || 'color' || 'file' || 'image' => (null, false),
        _ => drawn,
      },
      _ => (null, false),
    };
  }

  /// The outline `clip-path`, or `clip` on an absolutely positioned box,
  /// cuts the border box at [x], [y] to, or `null` when nothing does.
  ui.Path? _clipOf(
    ComputedStyle style,
    double x,
    double y,
    double width,
    double height,
  ) {
    final atoms = _engine.arena.atoms;
    final pathAtom = style.rawAtom(Prop.clipPath);
    final shape = switch (pathAtom < 0) {
      true => null,
      false => _clipPathCache.putIfAbsent(
        pathAtom,
        () => ClipShape.parsePath(atoms.resolve(pathAtom)),
      ),
    };
    final rectAtom = style.rawAtom(Prop.clip);
    final positioned =
        style.position == Kw.absolute || style.position == Kw.fixed;
    final rect = switch (rectAtom < 0 || !positioned) {
      true => null,
      false => _clipRectCache.putIfAbsent(
        rectAtom,
        () => ClipShape.parseRect(atoms.resolve(rectAtom)),
      ),
    };
    if (shape == null && rect == null) return null;
    final box = ui.Rect.fromLTWH(x, y, width, height);
    final fonts = (
      fontSize: style.fontSize,
      rootFontSize: _engine.rootFontSize,
    );
    final cut = rect?.pathOn(box, fonts);
    final outline = shape?.pathOn(box, fonts);
    return switch ((cut, outline)) {
      (final first?, final second?) => ui.Path.combine(
        ui.PathOperation.intersect,
        first,
        second,
      ),
      (final first?, null) => first,
      (null, final second?) => second,
      _ => null,
    };
  }

  /// The scale [canvas] shows a box at when it only scales and moves it,
  /// the same across as down, else 1.
  static double _recordingScale(ui.Canvas canvas) {
    final m = canvas.getTransform();
    final upright = m[1].abs() < 1e-9 && m[4].abs() < 1e-9;
    if (!upright || m[0] <= 0 || (m[0] - m[5]).abs() > 1e-9) return 1;
    return m[0].clamp(1.0, 4.0);
  }

  /// The SVG `<filter>` a `filter: url(#id)` of [style] names, or
  /// [DocumentArena.noNode]; looked up each time, as scripts add and take
  /// away filters.
  int _svgFilterOf(ComputedStyle style) {
    final atom = style.rawAtom(Prop.filter);
    if (atom < 0) return DocumentArena.noNode;
    final text = _engine.arena.atoms.resolve(atom);
    if (!text.contains('url(')) return DocumentArena.noNode;
    return _svg.filterNamed(text);
  }

  final Map<int, FilterEffect?> _filterCache = {};

  /// The `filter` of [style], parsed once per distinct value.
  FilterEffect? _filterOf(ComputedStyle style) {
    final atom = style.rawAtom(Prop.filter);
    if (atom < 0) return null;
    if (_filterCache.containsKey(atom)) return _filterCache[atom];
    final parsed = FilterEffect.parse(
      _engine.arena.atoms.resolve(atom),
      style.fontSize,
    );
    return _filterCache[atom] = parsed;
  }

  /// [length] in pixels for an element in [style].
  double _lengthPx(CssValue length, ComputedStyle style) {
    if (!length.isRelative) return length.px;
    return length.resolvePx(
      fontSize: style.fontSize,
      rootFontSize: _engine.rootFontSize,
      viewportWidth: _engine.viewportWidth,
      viewportHeight: _engine.viewportHeight,
    );
  }

  /// Paints the child boxes of [node], not its own lines of text, which
  /// only cut out its background.
  void _paintChildBoxes(
    ui.Canvas canvas,
    int node,
    double x,
    double y,
    ui.Rect area,
    _Context active,
  ) {
    final items = _engine.store.paintItems[node];
    if (items == null) return;
    final runs = _engine.store.runs[node];
    for (final item in items) {
      if (item >= 0) continue;
      if (runs?[-1 - item] case final run?) _paintRunContent(canvas, run, x, y);
    }
    final boxes = [
      for (final item in items)
        if (item >= 0)
          item
        else if (runs?[-1 - item] case final run?)
          ...run.atomics,
    ];
    if (boxes.isEmpty) return;
    final engine = _engine;
    final sums = switch (engine.writing.inUse) {
      true => engine.mirrorSums(node),
      false => (block: null, lines: null),
    };
    final mirrors = sums.block != null || sums.lines != null;
    if (mirrors) _mirror(canvas, sums.block, sums.lines, x, y);
    for (final box in boxes) {
      _paintBox(canvas, box, x, y, area, active, inFlow: true);
    }
    if (mirrors) canvas.restore();
  }

  /// Paints the children of [node], mirrored as its writing mode asks.
  void _paintMirrored(
    ui.Canvas canvas,
    int node,
    double x,
    double y,
    ui.Rect area,
    _Context active,
  ) {
    final engine = _engine;
    final sums = switch (engine.writing.inUse) {
      true => engine.mirrorSums(node),
      false => (block: null, lines: null),
    };
    final mirrors = sums.block != null || sums.lines != null;
    if (mirrors) _mirror(canvas, sums.block, sums.lines, x, y);
    _paintChildren(canvas, node, x, y, area, active);
    if (mirrors) canvas.restore();
  }

  /// The content box inside the padding box [padding] of a box of [style]
  /// [width] wide.
  ui.RRect _maskContentBox(
    ComputedStyle style,
    ui.RRect padding,
    double width,
  ) {
    final box = BoxMetrics(style, width, _engine.units);
    return _decoration.contentBox(
      padding,
      box.paddingLeft,
      box.paddingTop,
      box.paddingRight,
      box.paddingBottom,
    );
  }

  bool _clipsToText(ComputedStyle style) {
    final atom = style.rawAtom(Prop.backgroundClip);
    if (atom < 0) return false;
    return _engine.arena.atoms.resolve(atom).trim().toLowerCase() == 'text';
  }

  /// The transform of a box about its `transform-origin`, in document space,
  /// or `null` when it has none. A 3D one is flattened: where nothing shares
  /// its 3D space, a box is drawn into its parent's plane.
  TransformMatrix? _transformOf(
    ComputedStyle style,
    AnimatedValues? animated,
    double x,
    double y,
    double width,
    double height,
  ) {
    final matrix = style.boxTransform(
      _engine.arena.atoms,
      left: x,
      top: y,
      width: width,
      height: height,
      rootFontSize: _engine.rootFontSize,
      animated: animated?.transform,
    );
    if (matrix == null || matrix.is2D) return matrix;
    return matrix.flattened();
  }

  /// The root and the body hand their `overflow` to the viewport, which the
  /// view scrolls itself.
  bool _propagatesOverflow(int node) {
    final tag = _engine.arena.tagAtom[node];
    return tag == Atoms.html || tag == Atoms.body;
  }

  /// Thin overlay scrollbars on a box whose content overflows.
  void _paintScrollbars(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    double x,
    double y,
    double width,
    double height,
    ui.Offset scroll,
  ) {
    final overflowX = style.overflowX;
    final overflowY = style.overflowY;
    final showX = overflowX == Kw.auto || overflowX == Kw.scroll;
    final showY = overflowY == Kw.auto || overflowY == Kw.scroll;
    if (!showX && !showY) return;
    final range = _engine.maxScroll(node);
    final metrics = BoxMetrics(style, width, _engine.units);
    final left = x + metrics.borderLeft;
    final top = y + metrics.borderTop;
    final clientWidth = width - metrics.borderLeft - metrics.borderRight;
    final clientHeight = height - metrics.borderTop - metrics.borderBottom;
    const thickness = 6.0;
    const margin = 2.0;
    const minimum = 24.0;
    _layerPaint.color = const ui.Color(0x66000000);
    if (showY && range.dy > 0 && clientHeight > 0) {
      final total = clientHeight + range.dy;
      final length = math.max(minimum, clientHeight * clientHeight / total);
      final travel = clientHeight - length - 2 * margin;
      final offset = margin + travel * scroll.dy / range.dy;
      canvas.drawRRect(
        ui.RRect.fromRectAndRadius(
          ui.Rect.fromLTWH(
            left + clientWidth - thickness - margin,
            top + offset,
            thickness,
            length - 2 * margin,
          ),
          const ui.Radius.circular(thickness / 2),
        ),
        _layerPaint,
      );
    }
    if (showX && range.dx > 0 && clientWidth > 0) {
      final total = clientWidth + range.dx;
      final length = math.max(minimum, clientWidth * clientWidth / total);
      final travel = clientWidth - length - 2 * margin;
      final offset = margin + travel * scroll.dx / range.dx;
      canvas.drawRRect(
        ui.RRect.fromRectAndRadius(
          ui.Rect.fromLTWH(
            left + offset,
            top + clientHeight - thickness - margin,
            length - 2 * margin,
            thickness,
          ),
          const ui.Radius.circular(thickness / 2),
        ),
        _layerPaint,
      );
    }
  }

  /// Draws what scripts painted on a `<canvas>`, scaled from its drawing
  /// buffer to the box it occupies.
  void _paintCanvas(ui.Canvas canvas, int node, ui.Rect content) {
    final layer = _engine.replaced.canvasLayer(node);
    if (layer == null) return;
    document.liveContent = true;
    final picture = layer.snapshot();
    if (picture == null) return;
    final bufferWidth = layer.bufferWidth;
    final bufferHeight = layer.bufferHeight;
    if (bufferWidth <= 0 || bufferHeight <= 0) return;
    // The drawing is its own layer, so a `clearRect` or an erasing blend mode
    // cuts into the canvas and not into the page behind it.
    canvas.saveLayer(content, ui.Paint());
    canvas.translate(content.left, content.top);
    canvas.scale(content.width / bufferWidth, content.height / bufferHeight);
    canvas.drawPicture(picture);
    canvas.restore();
  }

  /// Draws the sticky [box] from its recording, made now if there is none,
  /// moved to where it sticks; false when it must be painted.
  bool _replayMoving(ui.Canvas canvas, _Moving box) {
    final node = box.node;
    final engine = _engine;
    final store = engine.store;
    final place = (
      parentX: box.parentX,
      parentY: box.parentY,
      x: engine.x(node),
      y: engine.y(node),
      width: engine.width(node),
      height: engine.height(node),
      offsetX: store.offsetX[node],
      offsetY: store.offsetY[node],
      scrolls: _movingRecordings.scrollsInside(node),
    );
    final picture = _movingRecordings.recordingOf(
      node,
      place,
      settleFrames: framesBeforeRecording,
      record: () => _recordMoving(box),
    );
    if (picture == null) return false;
    final nominalY = box.parentY + place.y + place.offsetY;
    final shift = _stickyShift(node, nominalY, place.height, box.parentY);
    final nominalX = box.parentX + place.x + place.offsetX;
    final across = _stickyShiftX(node, nominalX, place.width, box.parentX);
    canvas
      ..save()
      ..translate(across, shift)
      ..drawPicture(picture)
      ..restore();
    movingReplays++;
    return true;
  }

  ui.Picture? _recordMoving(_Moving box) {
    if (!_standsAlone(box.node)) return null;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final context = _openContext(null, _engine.rootElement());
    final savedAbsolute = _absoluteTarget;
    final savedFixed = _fixedTarget;
    _absoluteTarget = context;
    _fixedTarget = context;
    _unstuck = box.node;
    try {
      _paintBox(
        canvas,
        box.node,
        box.parentX,
        box.parentY,
        _everywhere,
        context,
      );
      _flush(canvas, context, _everywhere);
    } finally {
      _unstuck = DocumentArena.noNode;
      _absoluteTarget = savedAbsolute;
      _fixedTarget = savedFixed;
      _closeContext(context);
    }
    return recorder.endRecording();
  }

  /// Whether nothing under the sticky box [node] moves with the page on its
  /// own: no fixed box, no sticky box that sticks to the page's view and no
  /// animation, so one recording of it holds at every scroll offset.
  bool _standsAlone(int node) {
    final engine = _engine;
    final arena = engine.arena;
    final end = node;
    var cursor = arena.flatFirstChild(node);
    while (cursor != DocumentArena.noNode) {
      // What layout left estimated is not painted, and styling it here
      // would flag it, and so the box, as changed.
      final skipsInside =
          !arena.isElement(cursor) ||
          engine.deferral.isDeferred(cursor) ||
          !engine.styles.hasStyle(cursor);
      if (!skipsInside) {
        final style = engine.style(cursor);
        final position = style.position;
        if (position == Kw.fixed) return false;
        if (position == Kw.sticky && engine.stickyPort(cursor) == null) {
          return false;
        }
        if (engine.animated.of(cursor) != null) return false;
      }
      cursor = switch (skipsInside) {
        true => _nextAfter(cursor, end),
        false => _nextInside(cursor, end),
      };
    }
    return engine.animated.of(node) == null;
  }

  int _nextAfter(int node, int root) {
    final arena = _engine.arena;
    var cursor = node;
    while (cursor != root && cursor != DocumentArena.noNode) {
      final next = arena.flatNextSibling(cursor);
      if (next != DocumentArena.noNode) return next;
      cursor = arena.flatParent(cursor);
    }
    return DocumentArena.noNode;
  }

  int _nextInside(int node, int root) {
    final child = _engine.arena.flatFirstChild(node);
    if (child != DocumentArena.noNode) return child;
    return _nextAfter(node, root);
  }

  double _stickyShiftX(int node, double left, double width, double parentLeft) {
    if (node == _unstuck) return 0;
    final parent = _engine.arena.flatParent(node);
    final parentWidth = switch (parent == DocumentArena.noNode) {
      true => double.infinity,
      false => _engine.width(parent),
    };
    final port = _engine.stickyPort(node);
    return _engine.stickyShiftX(
      node,
      left: left,
      width: width,
      parentLeft: parentLeft,
      parentRight: parentLeft + parentWidth,
      scrollX: switch (port) {
        final view? => view.left + view.scrollX,
        null => 0,
      },
      viewWidth: port?.width,
    );
  }

  double _stickyShift(int node, double top, double height, double parentTop) {
    if (node == _unstuck) return 0;
    final parent = _engine.arena.flatParent(node);
    final parentHeight = switch (parent == DocumentArena.noNode) {
      true => double.infinity,
      false => _engine.height(parent),
    };
    final port = _engine.stickyPort(node);
    return _engine.stickyShift(
      node,
      top: top,
      height: height,
      parentTop: parentTop,
      parentBottom: parentTop + parentHeight,
      scrollY: switch (port) {
        final view? => view.top + view.scroll,
        null => _scrollY,
      },
      viewHeight: port?.height,
    );
  }

  /// Saves [canvas] and mirrors what follows across the lines whose edges
  /// sum to [block] along the blocks and [lines] along the lines, for a box
  /// whose origin is ([x], [y]).
  void _mirror(
    ui.Canvas canvas,
    double? block,
    double? lines,
    double x,
    double y,
  ) {
    canvas
      ..save()
      ..translate(
        switch (lines) {
          final sum? => 2 * x + sum,
          null => 0,
        },
        switch (block) {
          final sum? => 2 * y + sum,
          null => 0,
        },
      )
      ..scale(
        switch (lines) {
          null => 1,
          _ => -1,
        },
        switch (block) {
          null => 1,
          _ => -1,
        },
      );
  }

  /// Leaves the absolutely positioned and fixed children of [node] for the
  /// context of their containing block.
  void _deferOutOfFlow(int node, double x, double y, _Context active) {
    final floating = _engine.store.outOfFlow[node];
    if (floating == null) return;
    final layer = _engine.arena.topLayer;
    for (final child in floating) {
      if (layer.isNotEmpty && layer.contains(child)) {
        _defer(_topContext ?? active, child, x, y);
        continue;
      }
      final target = switch (_engine.style(child).position == Kw.fixed) {
        true => _fixedTarget,
        false => _absoluteTarget,
      };
      _defer(target ?? active, child, x, y);
    }
  }

  void _defer(_Context context, int node, double originX, double originY) {
    final order = _engine.paintOrder;
    final style = _engine.style(node);
    if (style.isDisplayNone) return;
    final z = order.zIndex(node, style);
    var target = context;
    ui.Rect? clip;
    var moved = ui.Offset.zero;
    if (z < 0) {
      // Sent up out of the scrolled content it was laid out in, a box moves
      // with every scroller it passes, and each of them cuts it where that
      // scroller sits in the scrollers outside it.
      var scrolled = ui.Offset.zero;
      for (var up = context; up.up != null; up = up.up ?? up) {
        scrolled += up.scroll;
      }
      var inside = ui.Offset.zero;
      while (true) {
        final outer = target.up;
        if (outer == null) break;
        inside += target.scroll;
        if (target.clip case final cut?) {
          final placed = cut.shift(inside - scrolled);
          clip = clip?.intersect(placed) ?? placed;
        }
        target = outer;
      }
      moved = -scrolled;
    }
    final item = switch (_spareItems.isEmpty) {
      true => _Deferred(),
      false => _spareItems.removeLast(),
    };
    item
      ..node = node
      ..originX = originX + moved.dx
      ..originY = originY + moved.dy
      ..z = z
      ..rank = 0
      ..depth = 0
      ..clip = clip
      ..order = target.deferred.length
      ..mirror = _mirrorOf(node, originX, originY, target.owner, moved);
    target.deferred.add(item);
  }

  /// How the boxes that mirror their content mirror [node], which is moved
  /// by [moved] after, as sent up out of the scrollers it was laid out in.
  Reflection? _mirrorOf(
    int node,
    double originX,
    double originY,
    int owner,
    ui.Offset moved,
  ) {
    if (!_engine.writing.inUse) return null;
    final mirror = _engine.placedMirrors.of(node, originX, originY, owner);
    if (mirror == null || moved == ui.Offset.zero) return mirror;
    return (
      scaleX: mirror.scaleX,
      shiftX: mirror.shiftX + moved.dx * (1 - mirror.scaleX),
      scaleY: mirror.scaleY,
      shiftY: mirror.shiftY + moved.dy * (1 - mirror.scaleY),
    );
  }

  /// Back to front: by `z-index`, then in tree order.
  static int _paintsBefore(_Deferred a, _Deferred b) {
    final byZ = a.z.compareTo(b.z);
    if (byZ != 0) return byZ;
    final byDepth = a.depth.compareTo(b.depth);
    if (byDepth != 0) return byDepth;
    final byRank = a.rank.compareTo(b.rank);
    if (byRank != 0) return byRank;
    return a.order.compareTo(b.order);
  }

  /// Gives the boxes of [list] that share [owner]'s 3D space their depth
  /// in it, so they are drawn far to near, as Chrome sorts planes that do
  /// not cross.
  void _measureDepths(List<_Deferred> list, int owner, TransformMatrix space) {
    final arena = _engine.arena;
    for (final item in list) {
      if (arena.flatParent(item.node) != owner) continue;
      item.depth = _space.depthIn(space, item.node, item.originX, item.originY);
    }
  }

  /// Ranks the items of [list] from [start] on and sorts them into place
  /// among the sorted ones from [sorted] back.
  void _sortFrom(List<_Deferred> list, int sorted, int start) {
    if (list.length - sorted < 2) return;
    final order = _engine.paintOrder;
    for (var index = start; index < list.length; index++) {
      list[index].rank = order.rank(list[index].node);
    }
    for (
      var index = math.max(start, sorted + 1);
      index < list.length;
      index++
    ) {
      final item = list[index];
      var slot = index;
      while (slot > sorted && _paintsBefore(list[slot - 1], item) > 0) {
        list[slot] = list[slot - 1];
        slot--;
      }
      list[slot] = item;
    }
  }

  /// Paints the deferred boxes of [context] by z-index and tree order, those
  /// [layers] names; the others stay for later.
  void _flush(
    ui.Canvas canvas,
    _Context context,
    ui.Rect visible, {
    _Layers layers = _Layers.all,
  }) {
    final list = context.deferred;
    if (list.isEmpty) return;
    if (_accumulated[context.owner] case final space?) {
      _measureDepths(list, context.owner, space);
    }
    _sortFrom(list, 0, 0);
    var kept = 0;
    for (var index = 0; index < list.length; index++) {
      final item = list[index];
      final paints = switch (layers) {
        _Layers.all => true,
        _Layers.negative => item.z < 0,
        _Layers.nonNegative => item.z >= 0,
      };
      if (!paints) {
        list[kept++] = item;
        continue;
      }
      final count = list.length;
      _paintDeferred(canvas, item, visible, context);
      _spareItems.add(item);
      // Boxes inside one with `z-index: auto` that went to this context
      // follow it in tree order, before the boxes after it.
      if (list.length != count) _sortFrom(list, index + 1, count);
    }
    list.length = kept;
  }

  void _paintDeferred(
    ui.Canvas canvas,
    _Deferred item,
    ui.Rect visible,
    _Context context,
  ) {
    if (item.clip case final clip?) {
      canvas.save();
      _clipToPixels(canvas, clip);
    }
    if (item.mirror case final mirror?) {
      canvas
        ..save()
        ..translate(mirror.shiftX, mirror.shiftY)
        ..scale(mirror.scaleX, mirror.scaleY);
    }
    _paintPlaced(canvas, item, visible, context);
    if (item.mirror != null) canvas.restore();
    if (item.clip != null) canvas.restore();
  }

  void _paintPlaced(
    ui.Canvas canvas,
    _Deferred item,
    ui.Rect visible,
    _Context context,
  ) {
    final node = item.node;
    final layer = _engine.arena.topLayer;
    final atTop = layer.isNotEmpty && layer.contains(node);
    final isFixed = _engine.isViewportFixed(node);
    if (!isFixed && !atTop) {
      _paintBox(canvas, node, item.originX, item.originY, visible, context);
      return;
    }
    // A fixed box is laid out against the viewport but stored relative to
    // its parent, so it is painted from the parent's own origin. So is an
    // absolute one of the top layer, which stands in the page.
    final (parentX, parentY) = _engine.layoutOrigin(
      _engine.arena.flatParent(node),
    );
    if (isFixed && _splitsMoving && _wrapDepth == 0) {
      if (atTop) {
        _moving.add(_Moving(node, parentX, parentY, true, backdrop: true));
      }
      _moving.add(_Moving(node, parentX, parentY, true));
      return;
    }
    if (_splitsMoving) _scrollBound = true;
    canvas.save();
    canvas.translate(_acrossSinceLayout, _scrollY);
    if (atTop) _paintBackdrop(canvas, node);
    if (!isFixed) canvas.translate(-_acrossSinceLayout, -_scrollY);
    _paintBox(
      canvas,
      node,
      parentX,
      parentY,
      switch (isFixed) {
        true => visible.shift(ui.Offset(-_acrossSinceLayout, -_scrollY)),
        false => visible,
      },
      context,
    );
    canvas.restore();
  }

  /// Draws the `::backdrop` of the top layer element [node]: the viewport,
  /// from the page's own origin where the canvas has been moved to it.
  void _paintBackdrop(ui.Canvas canvas, int node) {
    final backdrop = _engine.styles.backdropOf(node);
    if (backdrop == null) return;
    final style = backdrop.style;
    if (style.isDisplayNone || !style.isVisible) return;
    final width = _engine.viewportWidth;
    final height = _engine.viewportHeight;
    final opacity = style.opacity;
    final layered = opacity < 1;
    if (layered) {
      _layerPaint.color = ui.Color.fromRGBO(0, 0, 0, opacity);
      canvas.saveLayer(ui.Rect.fromLTWH(0, 0, width, height), _layerPaint);
    }
    final rounded = _decoration.roundedBox(style, 0, 0, width, height);
    _decoration.paintBackground(canvas, style, rounded);
    if (_backgrounds.hasImages(style)) {
      _backgrounds.paintImages(
        canvas,
        style,
        rounded,
        ui.Rect.fromLTWH(0, 0, width, height),
        _lookupImage,
        _lookupSvg,
        node: node,
      );
    }
    if (layered) canvas.restore();
  }

  void _paintChildren(
    ui.Canvas canvas,
    int node,
    double x,
    double y,
    ui.Rect visible,
    _Context context,
  ) {
    // `content-visibility: hidden` draws none of the box's contents.
    if (LayoutEngine.skipsContents(_engine.style(node))) return;
    final store = _engine.store;
    final items = store.paintItems[node];
    if (items == null) return;
    final runs = store.runs[node];
    // Floats come last in the list, out of vertical order, so the early exit
    // below applies to the items before them only.
    var tail = items.length;
    while (tail > 0 &&
        items[tail - 1] >= 0 &&
        _engine.style(items[tail - 1]).isFloat) {
      tail--;
    }
    final skippable =
        store.escapes[node] &
            (LayoutStore.escapesSkip | LayoutStore.escapesUnordered) ==
        0;
    var start = 0;
    if (tail > 48 && skippable) {
      start = _firstVisible(items, tail, runs, y, visible.top);
    }
    for (var index = start; index < items.length; index++) {
      final item = items[index];
      if (item < 0) {
        final run = runs?[-1 - item];
        if (run == null) continue;
        if (skippable && y + run.y + run.extentTop > visible.bottom) {
          if (index < tail) index = tail - 1;
          continue;
        }
        _paintRun(canvas, node, run, x, y, visible, context);
        continue;
      }
      final top = y + _engine.y(item);
      if (skippable &&
          top > visible.bottom &&
          _engine.store.offsetY[item] == 0 &&
          index < tail) {
        index = tail - 1;
        continue;
      }
      _paintBox(canvas, item, x, y, visible, context, inFlow: true);
    }
  }

  int _firstVisible(
    List<int> items,
    int count,
    List<InlineRun>? runs,
    double originY,
    double top,
  ) {
    var low = 0;
    var high = count;
    while (low < high) {
      final middle = (low + high) >> 1;
      final item = items[middle];
      final bottom = switch (item < 0) {
        true => switch (runs?[-1 - item]) {
          final run? => originY + run.y + run.height,
          null => originY,
        },
        false => originY + _engine.y(item) + _engine.height(item),
      };
      if (bottom < top) {
        low = middle + 1;
        continue;
      }
      high = middle;
    }
    return math.max(0, low - 8);
  }

  void _paintRun(
    ui.Canvas canvas,
    int node,
    InlineRun run,
    double x,
    double y,
    ui.Rect visible,
    _Context context,
  ) {
    final top = y + run.y;
    final above = top + run.extentTop > visible.bottom;
    if (above || top + run.height < visible.top) return;
    final writing = _engine.writing;
    if (writing.inUse && writing.flipsLines(node)) {
      _paintFlippedRun(canvas, run, x, y, visible, context);
      return;
    }
    _paintRunContent(canvas, run, x, y);
    for (final atomic in run.atomics) {
      _paintBox(canvas, atomic, x, y, visible, context, inFlow: true);
    }
  }

  /// Paints [run] of a `vertical-lr` flow, which is drawn mirrored across
  /// its diagonal, each line flipped within its band so its glyphs face the
  /// way they do in `vertical-rl`: a line at a time, cut to its band unless
  /// it is the only one, and each inline block once, on its line.
  void _paintFlippedRun(
    ui.Canvas canvas,
    InlineRun run,
    double x,
    double y,
    ui.Rect visible,
    _Context context,
  ) {
    final flipped = _engine.flippedLines;
    final bands = flipped.bandsOf(run);
    void flip(double top, double bottom) {
      canvas
        ..translate(0, 2 * y + top + bottom)
        ..scale(1, -1);
    }

    // Every pass draws all the lines, flipped about one: cut to its band,
    // the others, flipped out of their own, are not seen.
    final alone = bands.length == 1;
    for (final (top, bottom) in bands) {
      canvas.save();
      if (!alone) {
        canvas.clipRect(ui.Rect.fromLTRB(-1e9, y + top, 1e9, y + bottom));
      }
      flip(top, bottom);
      _paintRunContent(canvas, run, x, y);
      canvas.restore();
    }
    for (final atomic in run.atomics) {
      final (top, bottom) = flipped.bandOfAtomic(run, atomic);
      canvas.save();
      flip(top, bottom);
      _paintBox(canvas, atomic, x, y, visible, context, inFlow: true);
      canvas.restore();
    }
  }

  /// Paints the text of [run] with its selection, caret and the inline
  /// boxes and broken pictures on its lines, in its block at [x], [y].
  void _paintRunContent(ui.Canvas canvas, InlineRun run, double x, double y) {
    final left = x + run.x;
    final top = y + run.y;
    if (_maskDepth > 0) {
      final mask = _engine.inline.shadowParagraphFor(run, TextShadows.maskPass);
      paintParagraph(canvas, mask, left, top);
      mask.dispose();
      return;
    }
    // Browsers put a text baseline on a whole pixel; a fractional one blurs
    // every glyph, and line heights like 1.1em make fractions the rule.
    final scale = _engine.deviceScale;
    final textTop = switch (run.baseline.isFinite) {
      true =>
        ((top + run.baseline) * scale).roundToDouble() / scale - run.baseline,
      false => top,
    };
    final selected = switch (_selection.rangeIn(run)) {
      (final start, final end) => _selectedRects(
        run,
        start,
        end,
        left,
        textTop,
      ),
      null => const <ui.Rect>[],
    };
    _paintFirstLineBackgrounds(canvas, run, left, textTop);
    if (selected.isNotEmpty) canvas.save();
    for (final rect in selected) {
      canvas.clipRect(rect, clipOp: ui.ClipOp.difference);
    }
    switch (!recordsText || _boxesNeedParagraph(run)) {
      case true:
        _paintLiveText(canvas, run, left, top, textTop);
      case false:
        _paintRecordedText(canvas, run, left, top);
    }
    if (selected.isNotEmpty) {
      canvas.restore();
      _paintSelected(canvas, run, selected, left, textTop);
    }
    if (_selection.caretIn(run) case final offset?) {
      _paintCaret(canvas, run, offset, left, textTop);
    }
    for (var index = 0; index < run.brokenImages.length; index++) {
      _paintBrokenInLine(canvas, run, index, left, top);
    }
    _paintInlineOutlines(canvas, run, left, textTop);
  }

  /// Paints the backgrounds of the `::first-line` boxes around the first
  /// line of [run], under its text and inline boxes, as Chrome paints the
  /// box of that line: from its first glyph to its last, as tall as the
  /// content area of the line's font around its baseline.
  void _paintFirstLineBackgrounds(
    ui.Canvas canvas,
    InlineRun run,
    double left,
    double top,
  ) {
    if (!_engine.styles.hasFirstLines) return;
    final lines = [
      for (final line in FirstLineStyles.lineStylesOf(
        _engine,
        run.block,
        run.items,
      ))
        if (line.backgroundColor >> 24 != 0 && line.isVisible) line,
    ];
    if (lines.isEmpty) return;
    final paragraph = _engine.inline.paragraphFor(run);
    if (paragraph.numberOfLines == 0) return;
    var end = paragraph.getLineBoundary(const ui.TextPosition(offset: 0)).end;
    // The spaces the line wraps after are outside its box.
    if (paragraph case LaidParagraph(:final text)) {
      while (end > 0 &&
          end <= text.length &&
          (text.codeUnitAt(end - 1) == 0x20 ||
              text.codeUnitAt(end - 1) == 0x200B)) {
        end--;
      }
    }
    final boxes = _withoutHangingSpaces(
      paragraph,
      paragraph.getBoxesForRange(0, end),
    );
    final metrics = paragraph.getLineMetricsAt(0);
    if (boxes.isEmpty || metrics == null) return;
    var from = boxes.first.left;
    var to = boxes.first.right;
    for (final box in boxes) {
      from = math.min(from, box.left);
      to = math.max(to, box.right);
    }
    for (final line in lines) {
      final area = _engine.text.freshBoxes.contentArea(line);
      final rect = _decoration.roundedBox(
        line,
        left + from,
        top + metrics.baseline - area.ascent,
        to - from,
        area.ascent + area.descent,
      );
      _decoration.paintBackground(canvas, line, rect);
    }
  }

  /// Outlines the inline boxes of [run] that have one, each piece of a box
  /// on its own line, over the text, as Chrome rings a focused link.
  void _paintInlineOutlines(
    ui.Canvas canvas,
    InlineRun run,
    double left,
    double top,
  ) {
    ui.Paragraph? paragraph;
    for (final box in run.boxes) {
      final style = _engine.style(box.node);
      final outline = style.keywordOf(Prop.outlineStyle);
      final drawn =
          style.isVisible && outline != Kw.none && outline != Kw.hidden;
      if (!drawn) continue;
      final laid = paragraph ??= _engine.inline.paragraphFor(run);
      final pieces = _withoutHangingSpaces(
        laid,
        laid.getBoxesForRange(box.start, box.end),
      );
      final metrics = BoxMetrics(style, 0, _engine.units);
      final last = pieces.length - 1;
      final rings = <ui.RRect>[];
      for (var index = 0; index <= last; index++) {
        final piece = pieces[index];
        final rect = ui.Rect.fromLTRB(
          left +
              piece.left -
              switch (index == 0) {
                true => metrics.paddingLeft + metrics.borderLeft,
                false => 0.0,
              },
          top + piece.top - metrics.paddingTop - metrics.borderTop,
          left +
              piece.right +
              switch (index == last) {
                true => metrics.paddingRight + metrics.borderRight,
                false => 0.0,
              },
          top + piece.bottom + metrics.paddingBottom + metrics.borderBottom,
        );
        final rounded = _decoration.roundedBox(
          style,
          rect.left,
          rect.top,
          rect.width,
          rect.height,
        );
        rings.add(rounded);
      }
      _paintOutline(canvas, box.node, style, rings);
    }
  }

  /// Where the text of [run] from [start] up to [end] is selected: each
  /// stretch as tall as its line, as Chrome highlights it, and the break
  /// that ends a line inside the selection as a space after the line's
  /// text, as it is when the selection goes on past the run.
  List<ui.Rect> _selectedRects(
    InlineRun run,
    int start,
    int end,
    double left,
    double textTop,
  ) {
    final paragraph = _engine.inline.paragraphFor(run);
    final lines = switch (paragraph) {
      final LaidParagraph laid when laid.lines.count > 0 => laid.lines,
      _ => null,
    };
    final rects = [
      for (final box in paragraph.getBoxesForRange(start, end))
        if (box.right > box.left)
          switch (lines) {
            final laid? => () {
              final line = laid.lineAtPoint(
                (box.left + box.right) / 2,
                (box.top + box.bottom) / 2,
              );
              return ui.Rect.fromLTWH(
                left + box.left,
                textTop + laid.topOf(line),
                box.right - box.left,
                laid.heightOf(line),
              );
            }(),
            null => box.toRect().shift(ui.Offset(left, textTop)),
          },
    ];
    if (rects.isEmpty) return rects;
    final text = switch (paragraph) {
      final LaidParagraph laid => laid.text,
      _ => '',
    };
    ui.Rect broken(ui.Rect line, int at) {
      final owner = run.spans.lastWhere(
        (span) => span.start < at,
        orElse: () => run.spans.first,
      );
      final space = _engine.text.spaceAdvance(_engine.style(owner.node));
      return ui.Rect.fromLTWH(line.right, line.top, space, line.height);
    }

    final breaks = <ui.Rect>[];
    for (var at = math.max(start, 1); at < end && at < text.length; at++) {
      if (text.codeUnitAt(at) != 0x0A) continue;
      final before = rects.lastWhere(
        (rect) => rect.left < rect.right,
        orElse: () => rects.first,
      );
      final ends = paragraph.getBoxesForRange(at - 1, at);
      if (ends.isEmpty) continue;
      final top = textTop + ends.first.top;
      final line = rects.firstWhere(
        (rect) => rect.top <= top && rect.bottom >= top,
        orElse: () => before,
      );
      breaks.add(
        broken(
          ui.Rect.fromLTRB(
            left + ends.first.right,
            line.top,
            left + ends.first.right,
            line.bottom,
          ),
          at,
        ),
      );
    }
    if (_selection.continuesPast(run)) {
      breaks.add(broken(rects.last, end));
    }
    return [...rects, ...breaks];
  }

  /// Draws the highlight of the [selected] stretches of [run] and its text
  /// over it in the highlight's own text color.
  void _paintSelected(
    ui.Canvas canvas,
    InlineRun run,
    List<ui.Rect> selected,
    double left,
    double textTop,
  ) {
    // A `::selection` rule sets the highlight and the text's color; a text
    // color it leaves alone is the element's own.
    final styled = _engine.styles.selectionOf(run.block);
    final highlight = switch (styled?.backgroundColor) {
      final color? when color >> 24 != 0 => color,
      _ => ControlPainter.pageSelectionColorOf(_engine),
    };
    final ink = styled?.color ?? ControlPainter.selectedTextColor;
    _selectionPaint.color = ui.Color(highlight);
    var bounds = selected.first;
    final area = ui.Path();
    for (final rect in selected) {
      canvas.drawRect(rect, _selectionPaint);
      area.addRect(rect);
      bounds = bounds.expandToInclude(rect);
    }
    final paragraph = _engine.inline.paragraphFor(run);
    canvas
      ..save()
      ..clipPath(area);
    // The rule's shadows are drawn under the selected text, the first on
    // top.
    final shadows = switch (styled) {
      final rule? => _engine.text.shadows.of(rule),
      null => const <TextShadow>[],
    };
    for (final shadow in shadows.reversed) {
      if (shadow.color >> 24 == 0) continue;
      final paint = ui.Paint()
        ..colorFilter = ui.ColorFilter.mode(
          ui.Color(shadow.color),
          ui.BlendMode.srcIn,
        );
      if (shadow.blur > 0) {
        paint.imageFilter = ui.ImageFilter.blur(
          sigmaX: shadow.blur / 2,
          sigmaY: shadow.blur / 2,
        );
      }
      canvas.saveLayer(null, paint);
      paintParagraph(
        canvas,
        paragraph,
        left + shadow.dx,
        textTop + shadow.dy,
      );
      canvas.restore();
    }
    canvas.saveLayer(
      bounds,
      ui.Paint()
        ..colorFilter = ui.ColorFilter.mode(ui.Color(ink), ui.BlendMode.srcIn),
    );
    paintParagraph(canvas, paragraph, left, textTop);
    canvas
      ..restore()
      ..restore();
  }

  /// The picture of [run] at [index] that did not load, shown in the line
  /// as its icon and `alt` in an inline block, with its own background and
  /// border around them.
  void _paintBrokenInLine(
    ui.Canvas canvas,
    InlineRun run,
    int index,
    double left,
    double top,
  ) {
    final image = run.brokenImages[index];
    final style = _engine.style(image);
    final metrics = BoxMetrics(style, 0, _engine.units);
    final offsets = run.brokenOffsets;
    final content = ui.Rect.fromLTWH(
      left + offsets[index * 4],
      top +
          offsets[index * 4 + 1] +
          metrics.marginTop +
          metrics.borderTop +
          metrics.paddingTop,
      offsets[index * 4 + 2],
      offsets[index * 4 + 3] - metrics.extraHeight - metrics.marginHeight,
    );
    final rounded = _decoration.roundedBox(
      style,
      content.left - metrics.borderLeft - metrics.paddingLeft,
      content.top - metrics.borderTop - metrics.paddingTop,
      content.width + metrics.extraWidth,
      content.height + metrics.extraHeight,
    );
    if (style.isVisible) {
      _decoration.paintBackground(canvas, style, rounded);
      _paintBorders(canvas, style, rounded);
    }
    // Rounded corners cut the icon and the text, as Chrome clips what it
    // shows for the picture to the picture's rounded box.
    final cut = !rounded.isRect;
    if (cut) {
      canvas
        ..save()
        ..clipRRect(_decoration.paddingBox(style, rounded), doAntiAlias: true);
    }
    _paintAltText(
      canvas,
      image,
      BrokenAlt.shownStyle(_engine, image),
      content,
      shrinks: true,
    );
    if (cut) canvas.restore();
  }

  /// Draws the caret of an element with `contenteditable` in [run], unless
  /// it is between blinks.
  void _paintCaret(
    ui.Canvas canvas,
    InlineRun run,
    int offset,
    double left,
    double top,
  ) {
    if (!FieldGeometry.of(_engine).caretShown) return;
    final caret = PageSelection.caretInParagraph(
      _engine.inline.paragraphFor(run),
      offset,
    );
    _caretPaint.color = ui.Color(_engine.style(run.block).color);
    canvas.drawRect(caret.shift(ui.Offset(left, top)), _caretPaint);
  }

  /// Whether an inline box of [run] draws a background or border of its own,
  /// which needs the live paragraph to find its rectangles.
  bool _boxesNeedParagraph(InlineRun run) {
    for (final box in run.boxes) {
      final style = _engine.style(box.node);
      if (!style.isVisible) continue;
      if (style.backgroundColor >> 24 != 0 || _backgrounds.hasImages(style)) {
        return true;
      }
      if (_shadows.hasShadow(style)) return true;
      final border =
          style.pxOf(Prop.borderTopWidth) +
          style.pxOf(Prop.borderRightWidth) +
          style.pxOf(Prop.borderBottomWidth) +
          style.pxOf(Prop.borderLeftWidth);
      if (border > 0) return true;
    }
    return false;
  }

  /// Plays back the recorded text of [run], recording it first when this is
  /// the first frame it shows or the cache let it go. Lines put their
  /// baselines on whole pixels, which depends on where the run starts within
  /// a pixel, so a picture serves the place within a pixel it was recorded
  /// for.
  void _paintRecordedText(
    ui.Canvas canvas,
    InlineRun run,
    double left,
    double top,
  ) {
    final whole = top.floorToDouble();
    final within = top - whole;
    final (picture, shift) =
        _engine.pictures.at(run.id, within) ?? _recordText(run, within);
    _paintTextShadows(canvas, run, left, top);
    canvas
      ..save()
      ..translate(left, whole + shift)
      ..drawPicture(picture)
      ..restore();
  }

  /// Records the text of [run] starting [within] a pixel, and keeps it.
  (ui.Picture, double) _recordText(InlineRun run, double within) {
    final paragraph = _engine.inline.paragraphFor(run);
    run.textShadowPasses = _shadowPassesOf(paragraph);
    final recorder = ui.PictureRecorder();
    paintParagraph(ui.Canvas(recorder), paragraph, 0, within);
    final picture = recorder.endRecording();
    final phases = switch (paragraph) {
      final LaidParagraph laid => laid.baselinePhases,
      _ => Float64List(0),
    };
    _engine.pictures.put(run.id, picture, within: within, phases: phases);
    return (picture, 0);
  }

  /// The shadow passes of the text of [paragraph].
  List<TextShadowPass> _shadowPassesOf(ui.Paragraph paragraph) =>
      switch (paragraph) {
        final LaidParagraph laid => _engine.text.shadows.passes(
          laid.script.textShadowStyles,
        ),
        _ => const [],
      };

  /// Draws the text shadows of [run] under its text, whose paragraph is
  /// drawn at [left], [top]: each pass a recording of the paragraph in the
  /// shadows' colors, moved by their offset and blurred with a standard
  /// deviation of half their blur radius, as Chrome blurs them.
  void _paintTextShadows(
    ui.Canvas canvas,
    InlineRun run,
    double left,
    double top,
  ) {
    final passes = run.textShadowPasses ??= _shadowPassesOf(
      _engine.inline.paragraphFor(run),
    );
    if (passes.isEmpty) return;
    final whole = top.floorToDouble();
    final within = top - whole;
    for (var index = 0; index < passes.length; index++) {
      final pass = passes[index];
      final key = run.id * TextShadows.maxPasses + index;
      final (picture, shift) =
          _engine.shadowPictures.at(key, within) ??
          _recordShadow(run, pass, key, within);
      canvas
        ..save()
        ..translate(left + pass.dx, whole + shift + pass.dy);
      final blurs = pass.blur > 0;
      if (blurs) {
        canvas.saveLayer(
          null,
          ui.Paint()
            ..imageFilter = ui.ImageFilter.blur(
              sigmaX: pass.blur / 2,
              sigmaY: pass.blur / 2,
              tileMode: ui.TileMode.decal,
            ),
        );
      }
      canvas.drawPicture(picture);
      if (blurs) canvas.restore();
      canvas.restore();
    }
  }

  /// Records the shadow [pass] of [run] starting [within] a pixel, and
  /// keeps it under [key].
  (ui.Picture, double) _recordShadow(
    InlineRun run,
    TextShadowPass pass,
    int key,
    double within,
  ) {
    final paragraph = _engine.inline.shadowParagraphFor(run, pass);
    final recorder = ui.PictureRecorder();
    paintParagraph(ui.Canvas(recorder), paragraph, 0, within);
    final picture = recorder.endRecording();
    final phases = switch (paragraph) {
      final LaidParagraph laid => laid.baselinePhases,
      _ => Float64List(0),
    };
    paragraph.dispose();
    _engine.shadowPictures.put(key, picture, within: within, phases: phases);
    return (picture, 0);
  }

  void _paintLiveText(
    ui.Canvas canvas,
    InlineRun run,
    double left,
    double top,
    double boxTop,
  ) {
    final paragraph = _engine.inline.paragraphFor(run);
    run.textShadowPasses ??= _shadowPassesOf(paragraph);
    // Inline boxes whose background shows through their text are painted
    // separately, so the plain text pass leaves their glyphs out.
    List<ui.Rect>? cutouts;
    ui.Paragraph? mask;
    ui.Paragraph maskOf() =>
        mask ??= _engine.inline.shadowParagraphFor(run, TextShadows.maskPass);
    for (final box in run.boxes) {
      final taken = _paintInlineBox(
        canvas,
        paragraph,
        box,
        left,
        boxTop,
        top,
        edgesWritten: run.clonedBoxes.contains(box.node),
        maskOf: maskOf,
      );
      if (taken.isNotEmpty) (cutouts ??= []).addAll(taken);
    }
    mask?.dispose();
    _paintTextShadows(canvas, run, left, top);
    if (cutouts == null) {
      paintParagraph(canvas, paragraph, left, top);
      return;
    }
    canvas.save();
    for (final rect in cutouts) {
      canvas.clipRect(rect, clipOp: ui.ClipOp.difference);
    }
    paintParagraph(canvas, paragraph, left, top);
    canvas.restore();
  }

  /// Paints the background and border of an inline box. Returns the
  /// rectangles whose glyphs it drew itself, for `background-clip: text`.
  List<ui.Rect> _paintInlineBox(
    ui.Canvas canvas,
    ui.Paragraph paragraph,
    InlineBoxRange box,
    double left,
    double top,
    double textTop, {
    bool edgesWritten = false,
    ui.Paragraph Function()? maskOf,
  }) {
    final style = _engine.style(box.node);
    if (!style.isVisible) return const [];
    final hasBackground = style.backgroundColor >> 24 != 0;
    final hasImages = _backgrounds.hasImages(style);
    final hasBorder =
        style.pxOf(Prop.borderTopWidth) +
            style.pxOf(Prop.borderRightWidth) +
            style.pxOf(Prop.borderBottomWidth) +
            style.pxOf(Prop.borderLeftWidth) >
        0;
    final hasShadow = _shadows.hasShadow(style);
    if (!hasBackground && !hasBorder && !hasImages && !hasShadow) {
      return const [];
    }
    final fade = style.opacity * _inlineFade(box.node);
    if (fade <= 0) return const [];
    final clones = style.keywordOf(Prop.boxDecorationBreak) == Kw.clone;
    final trimmed = _withoutHangingSpaces(
      paragraph,
      paragraph.getBoxesForRange(box.start, box.end),
    );
    // A cloned box is drawn whole once on each of its lines, however many
    // runs of text its piece there holds.
    final boxes = switch (clones) {
      true => _onePerLine(paragraph, trimmed),
      false => trimmed,
    };
    if (boxes.isEmpty) return const [];
    if (fade < 1) {
      canvas.saveLayer(
        null,
        _layerPaint..color = ui.Color.fromRGBO(0, 0, 0, fade),
      );
    }
    final textClip = _clipsToText(style);
    final taken = <ui.Rect>[];
    final metrics = BoxMetrics(style, 0, _engine.units);
    // The first line of a box that reads from the right has its start on
    // the right, the last its end on the left.
    final reads = style.keywordOf(Prop.direction) == Kw.rtl;
    final last = boxes.length - 1;
    final leftmost = switch (reads) {
      true => last,
      false => 0,
    };
    // Each piece of a cloned box is a whole box; the pieces of a sliced one
    // are cut from one box set end to end. The starts of the pieces of a
    // cloned box are written in its lines, where they took room, all but
    // the box's own; their ends took none and are drawn past the text.
    final grows = clones && !edgesWritten;
    for (var index = 0; index < boxes.length; index++) {
      final textBox = boxes[index];
      final isFirst = grows || index == leftmost || (clones && reads);
      final isLast = grows || index == last - leftmost || (clones && !reads);
      final rect = ui.Rect.fromLTRB(
        left +
            textBox.left -
            switch (isFirst) {
              true => metrics.paddingLeft + metrics.borderLeft,
              false => 0.0,
            },
        top + textBox.top - metrics.paddingTop - metrics.borderTop,
        left +
            textBox.right +
            switch (isLast) {
              true => metrics.paddingRight + metrics.borderRight,
              false => 0.0,
            },
        top + textBox.bottom + metrics.paddingBottom + metrics.borderBottom,
      );
      final sliced = switch (clones || boxes.length == 1) {
        true => null,
        false => _brokenShadow(style, boxes, index, rect, leftmost),
      };
      final rounded = switch (sliced) {
        (final whole, _) => whole,
        null => _decoration.roundedBox(
          style,
          rect.left,
          rect.top,
          rect.width,
          rect.height,
        ),
      };
      if (sliced case (_, final stretch)) {
        canvas
          ..save()
          ..clipRect(stretch);
      }
      // The background is placed in the padding box of the box the piece
      // is cut from: the pieces set end to end for a sliced box broken over
      // lines, so each line shows its stretch of one background; the piece
      // itself for a cloned box.
      final border = switch (sliced) {
        (final whole, _) => whole.outerRect,
        null => rect,
      };
      final placedIn = ui.Rect.fromLTRB(
        border.left + metrics.borderLeft,
        border.top + metrics.borderTop,
        border.right - metrics.borderRight,
        border.bottom - metrics.borderBottom,
      );
      // A box broken over lines casts the shadow of the whole box, its
      // pieces set end to end, each line showing its own stretch of it.
      final shadowed = switch (hasShadow) {
        true => sliced ?? (rounded, ui.Rect.largest),
        false => null,
      };
      if (shadowed case (final whole, final stretch)) {
        _shadows.paintOuter(canvas, style, whole, clip: stretch);
      }
      if (textClip) {
        canvas.saveLayer(rect, ui.Paint());
        _decoration.paintBackground(canvas, style, rounded);
        _paintInlineImages(canvas, box.node, style, rounded, placedIn);
        canvas.saveLayer(rect, ui.Paint()..blendMode = ui.BlendMode.dstIn);
        canvas.clipRect(rect);
        paintParagraph(canvas, maskOf?.call() ?? paragraph, left, textTop);
        canvas
          ..restore()
          ..restore();
        taken.add(rect);
      } else {
        _decoration.paintBackground(canvas, style, rounded);
        _paintInlineImages(canvas, box.node, style, rounded, placedIn);
      }
      if (shadowed case (final whole, final stretch)) {
        _shadows.paintInset(
          canvas,
          style,
          _decoration.paddingBox(style, whole),
          clip: stretch,
        );
      }
      _paintBorders(canvas, style, rounded);
      if (sliced != null) canvas.restore();
    }
    if (fade < 1) canvas.restore();
    return taken;
  }

  /// [boxes] of a paragraph without the spaces that hang at the ends of
  /// their lines, which an inline box does not reach over in Chrome.
  static List<ui.TextBox> _withoutHangingSpaces(
    ui.Paragraph paragraph,
    List<ui.TextBox> boxes,
  ) {
    if (boxes.length < 2) return boxes;
    final trimmed = <ui.TextBox>[];
    for (final box in boxes) {
      final line = paragraph.getLineMetricsAt(
        paragraph.getLineNumberAt(
              paragraph
                  .getPositionForOffset(
                    ui.Offset(box.left, (box.top + box.bottom) / 2),
                  )
                  .offset,
            ) ??
            -1,
      );
      final end = switch (line) {
        final metrics? => metrics.left + metrics.width,
        null => double.infinity,
      };
      final hangs = box.direction == ui.TextDirection.ltr && box.right > end;
      if (hangs && end <= box.left) continue;
      trimmed.add(switch (hangs) {
        true => ui.TextBox.fromLTRBD(
          box.left,
          box.top,
          end,
          box.bottom,
          box.direction,
        ),
        false => box,
      });
    }
    return trimmed;
  }

  /// [boxes] merged into one for each line they stand on, as tall as the
  /// widest of them there; a box that only hangs past the end of its line,
  /// as a space does, is left out where the line holds others.
  static List<ui.TextBox> _onePerLine(
    ui.Paragraph paragraph,
    List<ui.TextBox> boxes,
  ) {
    if (boxes.length < 2) return boxes;
    final merged = <ui.TextBox>[];
    final widest = <double>[];
    var line = -2;
    for (final box in boxes) {
      final at =
          paragraph.getLineNumberAt(
            paragraph
                .getPositionForOffset(
                  ui.Offset(box.left, (box.top + box.bottom) / 2),
                )
                .offset,
          ) ??
          -1;
      final width = box.right - box.left;
      if (at != line || merged.isEmpty) {
        line = at;
        merged.add(box);
        widest.add(width);
        continue;
      }
      final last = merged.removeLast();
      final taller = width > widest.last;
      if (taller) widest.last = width;
      final (top, bottom) = switch (taller) {
        true => (box.top, box.bottom),
        false => (last.top, last.bottom),
      };
      merged.add(
        ui.TextBox.fromLTRBD(
          math.min(last.left, box.left),
          top,
          math.max(last.right, box.right),
          bottom,
          last.direction,
        ),
      );
    }
    return merged;
  }

  /// The border box of the whole inline box whose piece on one line is
  /// [rect], the [index]th of [boxes], with the other pieces set beside it
  /// in line order, and the stretch of the page that piece shows: open on
  /// the sides where the box starts and ends.
  (ui.RRect, ui.Rect) _brokenShadow(
    ComputedStyle style,
    List<ui.TextBox> boxes,
    int index,
    ui.Rect rect,
    int leftmost,
  ) {
    var before = 0.0;
    var after = 0.0;
    for (var other = 0; other < boxes.length; other++) {
      final width = boxes[other].right - boxes[other].left;
      final precedes = switch (leftmost == 0) {
        true => other < index,
        false => other > index,
      };
      if (precedes) before += width;
      if (other != index && !precedes) after += width;
    }
    const far = 1e9;
    final startsHere = before == 0;
    final endsHere = after == 0;
    final whole = _decoration.roundedBox(
      style,
      rect.left - before,
      rect.top,
      rect.width + before + after,
      rect.height,
    );
    final stretch = ui.Rect.fromLTRB(
      switch (startsHere) {
        true => -far,
        false => rect.left,
      },
      -far,
      switch (endsHere) {
        true => far,
        false => rect.right,
      },
      far,
    );
    return (whole, stretch);
  }

  /// The opacity the inline boxes around [node] give it. An inline box is
  /// no layer of its own, so what it holds takes its opacity: its text fades
  /// as its paragraph is built, its boxes here.
  double _inlineFade(int node) {
    final arena = _engine.arena;
    var fade = 1.0;
    var parent = arena.flatParent(node);
    while (parent != DocumentArena.noNode) {
      final style = _engine.style(parent);
      if (style.display != Kw.inline) return fade;
      fade *= style.opacity;
      parent = arena.flatParent(parent);
    }
    return fade;
  }

  /// Paints the background images of the inline box [node] inside
  /// [rounded], placed in [paddingBox].
  void _paintInlineImages(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    ui.RRect rounded,
    ui.Rect paddingBox,
  ) {
    if (!_backgrounds.hasImages(style)) return;
    _backgrounds.paintImages(
      canvas,
      style,
      rounded,
      paddingBox,
      _lookupImage,
      _lookupSvg,
      fixedScrolls: _fixedScrolls(node, style),
      node: node,
    );
  }

  /// The padding box of all that the scroller [node], its border box at
  /// [x], [y] and [width] wide, scrolls, moved by its scroll offset as its
  /// content is: where its `background-attachment: local` layers are
  /// placed. `null` for a box that is no scroller of its own or has no such
  /// layer.
  ui.Rect? _localScrollArea(
    int node,
    ComputedStyle style,
    double x,
    double y,
    double width,
  ) {
    if (!style.isScrollContainer || _propagatesOverflow(node)) return null;
    if (!_backgrounds.hasLocalLayer(style)) return null;
    final engine = _engine;
    final store = engine.store;
    final metrics = BoxMetrics(style, width, engine.units);
    final clientWidth = width - metrics.borderLeft - metrics.borderRight;
    final clientHeight =
        engine.height(node) - metrics.borderTop - metrics.borderBottom;
    final scroll = engine.scrollOf(node);
    return ui.Rect.fromLTWH(
      x + metrics.borderLeft - scroll.dx,
      y + metrics.borderTop - scroll.dy,
      math.max(clientWidth, store.contentRight[node] - metrics.borderLeft),
      math.max(clientHeight, store.contentBottom[node] - metrics.borderTop),
    );
  }

  /// Whether a `background-attachment: fixed` layer of [node] is placed
  /// against its box rather than the viewport: when it or a box around it
  /// is transformed, or says it will be, as Chrome places it.
  bool _fixedScrolls(int node, ComputedStyle style) {
    if (!_backgrounds.hasFixedLayer(style)) return false;
    final arena = _engine.arena;
    for (
      var box = node;
      box != DocumentArena.noNode && arena.isElement(box);
      box = arena.flatParent(box)
    ) {
      final own = _engine.style(box);
      if (own.hasTransform) return true;
      final willChange = own.rawAtom(Prop.willChange);
      if (willChange >= 0 &&
          arena.atoms.resolve(willChange).contains('transform')) {
        return true;
      }
    }
    return false;
  }

  late final int _altAtom = _engine.arena.atoms.intern('alt');
  late final int _videoAtom = _engine.arena.atoms.intern('video');
  late final int _canvasAtom = _engine.arena.atoms.intern('canvas');

  /// Whether [node] is a picture, video or canvas that clips its content as
  /// the user-agent sheet has it (`overflow: clip`): what it draws is cut
  /// to its rounded corners where it is drawn, and it holds nothing a box
  /// clip would cut, so it is painted as one that does not clip.
  bool _clipsOnlyItsPicture(int node, ComputedStyle style) {
    if (style.overflowX != Kw.clip || style.overflowY != Kw.clip) return false;
    final tag = _engine.arena.tagAtom[node];
    return tag == Atoms.img || tag == _videoAtom || tag == _canvasAtom;
  }

  /// Where a picture of [naturalWidth] by [naturalHeight] goes for the box
  /// [content]: scaled as `object-fit` says and placed as `object-position`
  /// says, in the middle when it says nothing.
  ui.Rect _fitted(
    ComputedStyle style,
    ui.Rect content,
    double naturalWidth,
    double naturalHeight,
  ) {
    final scaleX = content.width / naturalWidth;
    final scaleY = content.height / naturalHeight;
    final scale = switch (style.keywordOf(Prop.objectFit)) {
      Kw.contain => math.min(scaleX, scaleY),
      Kw.cover => math.max(scaleX, scaleY),
      Kw.scaleDown => math.min(1.0, math.min(scaleX, scaleY)),
      _ => 1.0,
    };
    final drawWidth = naturalWidth * scale;
    final drawHeight = naturalHeight * scale;
    final (dx, dy) = _objectPosition(
      style,
      content.width - drawWidth,
      content.height - drawHeight,
    );
    return ui.Rect.fromLTWH(
      content.left + dx,
      content.top + dy,
      drawWidth,
      drawHeight,
    );
  }

  /// The offset `object-position` gives a picture with [freeX] and [freeY]
  /// of room left in its box, each possibly negative.
  (double, double) _objectPosition(
    ComputedStyle style,
    double freeX,
    double freeY,
  ) {
    final atom = style.rawAtom(Prop.objectPosition);
    if (atom < 0) return (freeX / 2, freeY / 2);
    final words = _engine.arena.atoms
        .resolve(atom)
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    double axis(String word, double free) => switch (word) {
      'left' || 'top' => 0,
      'right' || 'bottom' => free,
      'center' => free / 2,
      _ => switch (ValueParser.length(word)) {
        final value? => value.percent * free / 100 + value.px,
        null => free / 2,
      },
    };
    var horizontal = 'center';
    var vertical = 'center';
    switch (words) {
      case [final only] when only == 'top' || only == 'bottom':
        vertical = only;
      case [final only]:
        horizontal = only;
      case [final first, final second, ...]
          when first == 'top' || first == 'bottom':
        vertical = first;
        horizontal = second;
      case [final first, final second, ...]:
        horizontal = first;
        vertical = second;
    }
    return (axis(horizontal, freeX), axis(vertical, freeY));
  }

  /// The broken-image icon of the picture [image] that did not load and
  /// its `alt` text in [style] after it and below, on the lines layout set
  /// it in at the width of [content], whose top left they start at. Each
  /// line is aligned as the picture aligns its text, in the room beside or
  /// below the icon; in a box that [shrinks] to fit its text, as one in a
  /// line does, the room of text on one line is as wide as that line, as
  /// Chrome sets the text in a box of its own that shrinks to fit it.
  void _paintAltText(
    ui.Canvas canvas,
    int image,
    ComputedStyle style,
    ui.Rect content, {
    bool shrinks = false,
  }) {
    paintBrokenImageIcon(canvas, content.topLeft);
    final text = BrokenAlt.textOf(_engine, image);
    if (text.isEmpty) return;
    final shown = BrokenAlt.shownLines(_engine, text, style, content.width);
    final area = BrokenAlt.firstLine(_engine, style);
    // Each line's baseline where layout put it: the text's ascent below the
    // half of the leading its line height gives over the text.
    final leading = (shown.lineHeight - area.ascent - area.descent) / 2;
    final laid = [
      for (final line in shown.lines) _altLine(line.text, style),
    ];
    final room = switch (shrinks && laid.length == 1) {
      true => [
        for (var index = 0; index < laid.length; index++)
          shown.lines[index].left + laid[index].width,
      ].fold(0.0, math.max),
      false => content.width,
    };
    final rtl = style.keywordOf(Prop.direction) == Kw.rtl;
    for (var index = 0; index < laid.length; index++) {
      final line = shown.lines[index];
      final (:paragraph, :start, :width) = laid[index];
      final free = math.max(0.0, room - line.left - width);
      final shift = switch (style.textAlign) {
        Kw.center || Kw.webkitCenter => free / 2,
        Kw.right || Kw.webkitRight => free,
        Kw.end when !rtl => free,
        Kw.start when rtl => free,
        _ => 0.0,
      };
      paintParagraph(
        canvas,
        paragraph,
        content.left + line.left + shift - start,
        content.top +
            line.top +
            leading +
            area.ascent -
            paragraph.alphabeticBaseline,
      );
      paragraph.dispose();
      _underlineAlt(
        canvas,
        image,
        content.left + line.left + shift,
        width,
        content.top + line.top + leading + area.ascent,
      );
    }
  }

  /// Underlines a line of the alt text of [image], [width] long from
  /// [left] on the [baseline], as the boxes around the picture that
  /// underline their text do, such as the link it stands in, up to and
  /// including the nearest inline block, float or positioned box, past
  /// which no decoration reaches: Chrome decorates the text it shows for
  /// the picture as any text in them.
  void _underlineAlt(
    ui.Canvas canvas,
    int image,
    double left,
    double width,
    double baseline,
  ) {
    if (width <= 0) return;
    final own = _engine.style(image);
    if (own.isFloat || own.isOutOfFlow) return;
    final arena = _engine.arena;
    for (
      var box = arena.flatParent(image);
      box != DocumentArena.noNode && arena.isElement(box);
      box = arena.flatParent(box)
    ) {
      final style = _engine.style(box);
      final solid =
          style.keywordOf(Prop.textDecorationStyle) == Kw.solid ||
          style.kindOf(Prop.textDecorationStyle) != ValueKind.keyword;
      final underlines =
          style.decorationLine & DecorationLine.underline != 0 && solid;
      if (underlines) {
        final metrics = DecorationMetrics.of(_engine.text, style);
        final color = switch (style.kindOf(Prop.textDecorationColor)) {
          ValueKind.color => style.numberOf(Prop.textDecorationColor).toInt(),
          _ => style.color,
        };
        canvas.drawRect(
          ui.Rect.fromLTWH(
            left,
            metrics.underlineTop(baseline),
            width,
            metrics.drawn,
          ),
          ui.Paint()..color = ui.Color(color),
        );
      }
      final atomic = switch (style.display) {
        Kw.inlineBlock ||
        Kw.inlineFlex ||
        Kw.inlineGrid ||
        Kw.inlineTable => true,
        _ => false,
      };
      if (atomic || style.isFloat || style.isOutOfFlow) return;
    }
  }

  /// One line of alt text laid out as wide as it is, where the text's
  /// alignment cannot move it out of reach, with where its characters
  /// start in it and how wide they stand, spaces that start it included.
  ({ui.Paragraph paragraph, double start, double width}) _altLine(
    String text,
    ComputedStyle style,
  ) {
    final paragraph = BrokenAlt.lineParagraph(_engine, text, style)
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
    paragraph.layout(
      ui.ParagraphConstraints(
        width: paragraph.maxIntrinsicWidth.ceilToDouble() + 1,
      ),
    );
    final boxes = paragraph.getBoxesForRange(0, text.length);
    if (boxes.isEmpty) return (paragraph: paragraph, start: 0, width: 0);
    final left = boxes.map((box) => box.left).reduce(math.min);
    final right = boxes.map((box) => box.right).reduce(math.max);
    return (paragraph: paragraph, start: left, width: right - left);
  }

  /// A picture with no text to show that did not load and has a box of
  /// its own: Chrome outlines the box in silver and puts the broken-image
  /// icon in the corner, cut to the box. Under 18px on a side it shows
  /// neither.
  void _paintBrokenBox(ui.Canvas canvas, ui.Rect content) {
    const smallest = 18.0;
    if (content.width < smallest || content.height < smallest) return;
    canvas.drawRect(
      content.deflate(0.5),
      ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const ui.Color(0xFFC0C0C0),
    );
    const inset = 2.0;
    canvas
      ..save()
      ..clipRect(content.deflate(1));
    paintBrokenImageIcon(canvas, content.topLeft.translate(inset, inset));
    canvas.restore();
  }

  /// Draws the track and the thumb of the range input [node] the page
  /// draws with `appearance: none`, each with its shadow, background and
  /// border, where [RangeParts.boxes] puts them in its border box, [width]
  /// by [height] at [x], [y].
  void _paintSliderParts(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    double x,
    double y,
    double width,
    double height,
  ) {
    if (style.keywordOf(Prop.appearance) != Kw.none) return;
    final parts = _engine.styles.sliderPartsOf(node);
    if (parts == null) return;
    final metrics = BoxMetrics(style, width, _engine.units);
    final content = ui.Rect.fromLTWH(
      x + metrics.contentLeft,
      y + metrics.contentTop,
      width - metrics.extraWidth,
      height - metrics.extraHeight,
    );
    final boxes = RangeParts.boxes(
      style,
      parts.track,
      parts.thumb,
      _engine.units,
      content,
      _controls.rangeFraction(node),
    );
    if (boxes == null) return;
    _paintPart(canvas, parts.track, boxes.track);
    if (boxes.thumb case final thumb?) _paintPart(canvas, parts.thumb, thumb);
  }

  /// Draws one part of a control, styled [style], whose border box is
  /// [box]: its outer shadow, background and border.
  void _paintPart(ui.Canvas canvas, ComputedStyle style, ui.Rect box) {
    if (!style.isVisible) return;
    final rounded = _decoration.roundedBox(
      style,
      box.left,
      box.top,
      box.width,
      box.height,
    );
    _shadows.paintOuter(canvas, style, rounded);
    _decoration.paintBackground(canvas, style, rounded);
    if (_backgrounds.hasImages(style)) {
      _backgrounds.paintImages(
        canvas,
        style,
        rounded,
        _decoration.paddingBox(style, rounded).outerRect,
        _lookupImage,
        _lookupSvg,
      );
    }
    _paintBorders(canvas, style, rounded);
  }

  void _paintReplaced(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    double x,
    double y,
    double width,
    double height,
  ) {
    final arena = _engine.arena;
    if (_controls.paints(node)) {
      _paintSliderParts(canvas, node, style, x, y, width, height);
      _controls.paint(canvas, node, x, y, width, height);
      return;
    }
    final metrics = BoxMetrics(style, width, _engine.units);
    final content = ui.Rect.fromLTWH(
      x + metrics.contentLeft,
      y + metrics.contentTop,
      width - metrics.extraWidth,
      height - metrics.extraHeight,
    );
    final name = arena.atoms.resolve(arena.tagAtom[node]);
    if (name == 'svg' || name == 'canvas') {
      final upright = _engine.standsUpright(node);
      if (upright) canvas.save();
      final target = switch (upright) {
        true => _engine.writing.standUp(canvas, content),
        false => content,
      };
      switch (name) {
        case 'svg':
          _svgEmbeds.svg = node;
          _svg.paint(canvas, node, target, opacity: false);
          _repaintForShaders();
        default:
          _paintCanvas(canvas, node, target);
      }
      if (upright) canvas.restore();
      return;
    }
    final contentUrl =
        ContentImage.urlOf(arena, node, style) ?? _objectPicture(node, style);
    if (contentUrl == null && arena.tagAtom[node] != Atoms.img) return;
    final broken = contentUrl == null && _engine.replaced.isBroken(node);
    if (broken && BrokenAlt.textOf(_engine, node).isEmpty) {
      // With both sizes the box is kept, outlined; without, a picture with
      // no `alt` attribute is its icon alone, and one with an empty `alt`
      // is nothing.
      final sized = BrokenAlt.isSized(_engine, node, style);
      if (sized) {
        // Rounded corners cut the outline and the icon, as they cut a
        // picture that loaded, unless it lets its content overflow.
        final box = _decoration.roundedBox(style, x, y, width, height);
        final cut = !box.isRect && style.clipsContent;
        if (cut) {
          canvas
            ..save()
            ..clipRRect(_decoration.paddingBox(style, box), doAntiAlias: true);
        }
        _paintBrokenBox(canvas, content);
        if (cut) canvas.restore();
        return;
      }
      if (!arena.hasAttribute(node, _altAtom)) {
        paintBrokenImageIcon(canvas, content.topLeft);
      }
      return;
    }
    // A block-level or positioned picture keeps its box and shows its icon
    // and `alt` inside it, cut to it.
    if (broken && BrokenAlt.textOf(_engine, node).isNotEmpty) {
      if (content.width < 1 || content.height < 1) return;
      final box = _decoration.roundedBox(style, x, y, width, height);
      canvas
        ..save()
        ..clipRect(content);
      if (!box.isRect && style.clipsContent) {
        canvas.clipRRect(_decoration.paddingBox(style, box), doAntiAlias: true);
      }
      _paintAltText(canvas, node, style, content);
      canvas.restore();
      return;
    }
    // A picture is cut to its rounded corners when it clips its content,
    // as Chrome's user-agent sheet has pictures do (`overflow: clip`).
    final rounded = _decoration.roundedBox(style, x, y, width, height);
    final clipped = !rounded.isRect && style.clipsContent;
    if (clipped) {
      canvas
        ..save()
        ..clipRRect(rounded);
    }
    final upright = _engine.standsUpright(node);
    if (upright) canvas.save();
    final target = switch (upright) {
      true => _engine.writing.standUp(canvas, content),
      false => content,
    };
    _paintImage(canvas, node, style, target, url: contentUrl);
    if (upright) canvas.restore();
    if (clipped) canvas.restore();
  }

  /// The address of the picture the `<object>` [node] shows in place of its
  /// fallback content, or `null`.
  String? _objectPicture(int node, ComputedStyle style) {
    if (!_engine.showsObjectPicture(node)) return null;
    return ReplacedSizes.objectPicture(_engine.arena, node);
  }

  void _paintImage(
    ui.Canvas canvas,
    int node,
    ComputedStyle style,
    ui.Rect content, {
    String? url,
  }) {
    // A box of no size shows nothing, and a fit scaled to it divides by
    // nothing.
    if (content.isEmpty) return;
    final vector = switch (url) {
      final String address => _lookupSvg(address),
      null => _engine.replaced.svgImage(node),
    };
    final fit = style.keywordOf(Prop.objectFit);
    if (vector != null) {
      final fits = fit != Kw.fill && vector.width > 0 && vector.height > 0;
      if (!fits) {
        vector.paint(canvas, content);
        return;
      }
      // The picture is sized and placed as `object-fit` and
      // `object-position` say, and what falls outside the box is cut away.
      final placed = _fitted(style, content, vector.width, vector.height);
      canvas
        ..save()
        ..clipRect(content);
      vector.paint(canvas, placed);
      canvas.restore();
      return;
    }
    final image = switch (url) {
      final String address => _lookupImage(address),
      null => _engine.replaced.image(node),
    };
    if (image == null) return;
    final naturalWidth = image.width.toDouble();
    final naturalHeight = image.height.toDouble();
    var target = content;
    var source = ui.Rect.fromLTWH(0, 0, naturalWidth, naturalHeight);
    if (fit != Kw.fill && naturalWidth > 0 && naturalHeight > 0) {
      final placed = _fitted(style, content, naturalWidth, naturalHeight);
      final scale = placed.width / naturalWidth;
      // Parts of the image outside the box are cut away, not squeezed.
      target = placed.intersect(content);
      source = ui.Rect.fromLTWH(
        (target.left - placed.left) / scale,
        (target.top - placed.top) / scale,
        target.width / scale,
        target.height / scale,
      );
    }
    _imagePaint.filterQuality = ui.FilterQuality.medium;
    canvas.drawImageRect(image, source, target, _imagePaint);
  }
}

/// The pictures the `<image>` elements of an inline `<svg>` show, from the
/// page's own image loading (see [ReplacedSizes.svgEmbed]).
final class _PageSvgEmbeds implements SvgEmbeds {
  _PageSvgEmbeds(this._engine);

  final LayoutEngine _engine;

  /// The outer `<svg>` being painted, which a picture that arrives later
  /// paints again.
  int svg = DocumentArena.noNode;

  @override
  SvgEmbedded? lookup(String href) {
    final url = href.trim();
    if (url.isEmpty || url.startsWith('#')) return null;
    return _engine.replaced.svgEmbed(svg, url);
  }
}
