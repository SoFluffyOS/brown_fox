import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/anchor_expression.dart';
import 'package:fluffy_render/src/layout/anchor_try.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/position_area.dart';

/// The containing block an out-of-flow box is placed in: where its padding
/// box starts, from the origin the box's position is measured against, and
/// its size.
typedef PlacementFrame = ({
  double x,
  double y,
  double width,
  double height,
});

/// Where anchor positioning puts one box, for one of the positions it
/// tries: the style it is laid out with, its insets, sizes and margins
/// worked out against the anchor, the frame it is placed in, narrowed by a
/// `position-area`, and how it aligns there.
final class AnchorPlan {
  AnchorPlan({
    required this.style,
    required this.frame,
    required this.inArea,
    this.alignX,
    this.alignY,
    this.anchor,
    this.followsX = false,
    this.followsY = false,
    this.scrollsWithPage = false,
  });

  final ComputedStyle style;
  final PlacementFrame frame;

  /// The default anchor, or `null`.
  final int? anchor;

  /// Whether the box is placed against its default anchor along each
  /// axis, so it follows the anchor when a box between them scrolls.
  final bool followsX;
  final bool followsY;

  /// Whether the box is fixed, yet placed against an anchor in the page,
  /// so it scrolls with the page and is placed in the view as it is now.
  final bool scrollsWithPage;

  /// Which of the positions the box tries this is: 0 for its own, then
  /// the fallbacks in the order they are written.
  var optionIndex = 0;

  /// Whether [frame] is a `position-area`, where auto insets are zero.
  final bool inArea;

  /// Where the box sits in the free room along each axis, when alignment
  /// rather than its insets places it; `null` otherwise.
  final AreaAlignment? alignX;
  final AreaAlignment? alignY;

  /// The inset [prop] in pixels from its side of [frame], or `null` for
  /// `auto`, which is zero in an area.
  double? inset(int prop) {
    if (style.kindOf(prop) != ValueKind.length) {
      return switch (inArea) {
        true => 0,
        false => null,
      };
    }
    final vertical = prop == Prop.top || prop == Prop.bottom;
    return style.lengthOf(prop, switch (vertical) {
      true => frame.height,
      false => frame.width,
    });
  }

  /// The frame shrunk by the insets: the room the box has.
  ({double width, double height}) get room => (
    width: frame.width - (inset(Prop.left) ?? 0) - (inset(Prop.right) ?? 0),
    height: frame.height - (inset(Prop.top) ?? 0) - (inset(Prop.bottom) ?? 0),
  );
}

/// How a box aligns in the room it has: at a fraction of the free room, or
/// centred on a point, the anchor's centre.
sealed class AreaAlignment {
  const AreaAlignment();
}

final class AlignFraction extends AreaAlignment {
  const AlignFraction(this.fraction);

  final double fraction;
}

final class AlignCentreOn extends AreaAlignment {
  const AlignCentreOn(this.position);

  /// The point in the frame the box centres on.
  final double position;
}

/// Anchor positioning: boxes that name an anchor with `anchor-name`, and
/// out-of-flow boxes placed against one with `anchor()` insets,
/// `anchor-size()` sizes and margins, a `position-area`, `anchor-center`
/// and `position-try-fallbacks`. Anchors in the flow are laid out before
/// out-of-flow boxes are, so a box reads where its anchor ended up.
///
/// Each position a box tries becomes a style of its own, its anchor
/// functions turned into lengths, which the layout engine reads for the box
/// while it is laid out and after, in place of the style the cascade gave.
final class AnchorPositioning {
  AnchorPositioning(this.engine);

  final LayoutEngine engine;

  var _pass = -1;

  /// The position each box last took that fit, with the id of the style it
  /// had then: it is tried first the next time, so a box that fits where it
  /// is does not jump back to a position that fits again after a scroll.
  final Map<int, (int, int)> lastFitting = {};
  final Map<String, List<int>> _anchors = {};

  /// Whether [style] places its box against an anchor in any way, or tries
  /// other positions when it overflows.
  static bool isAnchored(ComputedStyle style) {
    for (final prop in _anchorProps) {
      if (style.kindOf(prop) == ValueKind.atom) return true;
    }
    return style.rawAtom(Prop.positionArea) >= 0 ||
        style.rawAtom(Prop.positionTryFallbacks) >= 0 ||
        style.keywordOf(Prop.justifySelf) == Kw.anchorCenter ||
        style.keywordOf(Prop.alignSelf) == Kw.anchorCenter;
  }

  /// Properties that may hold `anchor()` or `anchor-size()`.
  static const List<int> _anchorProps = [
    Prop.top,
    Prop.right,
    Prop.bottom,
    Prop.left,
    Prop.width,
    Prop.height,
    Prop.minWidth,
    Prop.minHeight,
    Prop.maxWidth,
    Prop.maxHeight,
    Prop.marginTop,
    Prop.marginRight,
    Prop.marginBottom,
    Prop.marginLeft,
  ];

  /// Whether [prop] is an inset, the only place `anchor()` may be.
  static bool isInset(int prop) =>
      prop == Prop.top ||
      prop == Prop.right ||
      prop == Prop.bottom ||
      prop == Prop.left;

  String? _text(ComputedStyle style, int prop) {
    final atom = style.rawAtom(prop);
    if (atom < 0) return null;
    final text = engine.arena.atoms.resolve(atom).trim();
    final lower = text.toLowerCase();
    if (lower == 'none' || lower == 'auto' || text.isEmpty) return null;
    return text;
  }

  /// When `position-visibility` hides a box placed by [style].
  ({bool anchorsVisible, bool noOverflow}) visibility(ComputedStyle style) {
    final text = _text(style, Prop.positionVisibility)?.toLowerCase();
    if (text == null) return (anchorsVisible: true, noOverflow: false);
    final words = text.split(RegExp(r'\s+'));
    return (
      anchorsVisible: words.contains('anchors-visible'),
      noOverflow: words.contains('no-overflow'),
    );
  }

  /// The positions [style] tries after its own, in order.
  List<TryOption> _options(int node, ComputedStyle style) {
    final text = _text(style, Prop.positionTryFallbacks);
    if (text == null) return const [];
    return TryOption.parseAll(
      text,
      engine.styles.positionTry,
      (declaration) => engine.styles.resolveDeferred(node, declaration),
    );
  }

  /// The plans [node] tries in [frame], in the order it tries them: its
  /// own position first, then its fallbacks, unless `position-try-order`
  /// sorts them all by the room they leave.
  List<AnchorPlan> plans(
    int node,
    int container,
    ComputedStyle style,
    PlacementFrame frame,
  ) {
    _collectAnchors();
    final rects = <String, ui.Rect?>{};
    final own = _plan(node, container, style, frame, TryOption.own, rects);
    final options = _options(node, style);
    // What the author wrote with `!important` is not changed by the
    // declarations of a rule the box tries.
    final important = switch (options.any(
      (option) => option.declarations.isNotEmpty,
    )) {
      true => engine.styles.importantPropsOf(node),
      false => const <int>{},
    };
    final fallbacks = [
      for (final option in options)
        _plan(node, container, style, frame, option, rects, important),
    ];
    for (final (index, plan) in [own, ...fallbacks].indexed) {
      plan.optionIndex = index;
    }
    final order = _text(style, Prop.positionTryOrder)?.toLowerCase();
    final byWidth = switch (order) {
      'most-width' || 'most-inline-size' => true,
      'most-height' || 'most-block-size' => false,
      _ => null,
    };
    if (byWidth == null || fallbacks.isEmpty) return [own, ...fallbacks];
    double size(AnchorPlan plan) => switch (byWidth) {
      true => plan.room.width,
      false => plan.room.height,
    };
    // A stable sort, most room first.
    final indexed = [own, ...fallbacks].indexed.toList()
      ..sort((a, b) {
        final bySize = size(b.$2).compareTo(size(a.$2));
        if (bySize != 0) return bySize;
        return a.$1.compareTo(b.$1);
      });
    return [for (final (_, plan) in indexed) plan];
  }

  AnchorPlan _plan(
    int node,
    int container,
    ComputedStyle style,
    PlacementFrame viewFrame,
    TryOption option,
    Map<String, ui.Rect?> rects, [
    Set<int> important = const {},
  ]) {
    final transform = TryTransform.of(option.tactics);
    final lanes = _Lanes.of(style);
    for (final MapEntry(key: prop, value: value)
        in option.declarations.entries) {
      if (important.contains(prop)) continue;
      lanes.write(prop, value, style, engine);
    }
    final turned = switch (transform.isIdentity) {
      true => lanes,
      false => lanes.permuted(transform.from),
    };
    if (!transform.isIdentity) _flipAlignment(turned, transform);
    var defaultName = _defaultName(turned);
    bool placesBy(int prop) =>
        turned.kinds[prop] == ValueKind.atom &&
        engine.arena.atoms
            .resolve(turned.first[prop].toInt())
            .toLowerCase()
            .contains('anchor(');
    final insetsFollowX = placesBy(Prop.left) || placesBy(Prop.right);
    final insetsFollowY = placesBy(Prop.top) || placesBy(Prop.bottom);
    bool centresOn(int prop) =>
        turned.kinds[prop] == ValueKind.keyword &&
        turned.first[prop].toInt() == Kw.anchorCenter;
    final placedByArea =
        option.area != null ||
        switch (turned.kinds[Prop.positionArea] == ValueKind.atom) {
          true => _text(turned.toStyle(style), Prop.positionArea) != null,
          false => false,
        };
    // A popover that names no anchor is placed by its area against the
    // element that opened it.
    if (defaultName == null && placedByArea && _invokerOf(node) != null) {
      defaultName = _invokerName;
    }
    final defaultAnchor = switch (defaultName) {
      final name? => anchorOf(node, name),
      null => null,
    };
    final follows =
        insetsFollowX ||
        insetsFollowY ||
        placedByArea ||
        centresOn(Prop.justifySelf) ||
        centresOn(Prop.alignSelf);
    // A fixed box placed against an anchor in the page scrolls with it,
    // as a box placed against the initial containing block does, and is
    // placed in the view as it is now.
    final scrollsWithPage =
        defaultAnchor != null &&
        follows &&
        style.position == Kw.fixed &&
        !_insideFixed(defaultAnchor);
    final frame = switch (scrollsWithPage) {
      true => (
        x: viewFrame.x,
        y: viewFrame.y + engine.pageScrollY,
        width: viewFrame.width,
        height: viewFrame.height,
      ),
      false => viewFrame,
    };
    final scope = _Scope(
      this,
      node,
      container,
      style,
      frame,
      rects,
      transform,
      defaultName,
    );
    for (final prop in _anchorProps) {
      if (turned.kinds[prop] != ValueKind.atom) continue;
      final source = transform.from[prop];
      final text = engine.arena.atoms.resolve(turned.first[prop].toInt());
      final value = scope.evaluate(text, prop, source);
      if (value == null) {
        turned.write(prop, PropertyTable.infos[prop].initial, style, engine);
        continue;
      }
      turned
        ..kinds[prop] = ValueKind.length
        ..first[prop] = 0
        ..second[prop] = value;
    }
    final resolved = turned.toStyle(style);
    final areaText = switch (option.area) {
      final area? => area,
      null => _text(resolved, Prop.positionArea),
    };
    final parsed = switch (areaText) {
      final text? => PositionArea.parse(text),
      null => null,
    };
    final area = switch ((parsed, option.area)) {
      (final area?, null) => _turnArea(area, option.tactics),
      (final area, _) => area,
    };
    final anchor = scope.rect(null);
    final justify = resolved.keywordOf(Prop.justifySelf);
    final align = resolved.keywordOf(Prop.alignSelf);
    AnchorPlan finish(
      PlacementFrame placed, {
      required bool inArea,
      AreaAlignment? alignX,
      AreaAlignment? alignY,
    }) {
      final followsX = insetsFollowX || inArea || alignX is AlignCentreOn;
      final followsY = insetsFollowY || inArea || alignY is AlignCentreOn;
      // The lanes are the style's own, so this is written into it.
      if (scrollsWithPage) turned.first[Prop.position] = Kw.absolute * 1.0;
      return AnchorPlan(
        style: resolved,
        frame: placed,
        inArea: inArea,
        alignX: alignX,
        alignY: alignY,
        anchor: defaultAnchor,
        followsX: followsX,
        followsY: followsY,
        scrollsWithPage: scrollsWithPage,
      );
    }

    if (area == null || anchor == null) {
      return finish(
        frame,
        inArea: false,
        alignX: _anchorCentre(justify, anchor?.center.dx),
        alignY: _anchorCentre(align, anchor?.center.dy),
      );
    }
    final columns = [0.0, anchor.left, anchor.right, frame.width];
    final rows = [0.0, anchor.top, anchor.bottom, frame.height];
    final areaLeft = columns[area.columnStart];
    final areaRight = columns[area.columnEnd + 1];
    final areaTop = rows[area.rowStart];
    final areaBottom = rows[area.rowEnd + 1];
    final areaFrame = (
      x: frame.x + areaLeft,
      y: frame.y + areaTop,
      width: (areaRight - areaLeft).clamp(0.0, double.infinity),
      height: (areaBottom - areaTop).clamp(0.0, double.infinity),
    );
    return finish(
      areaFrame,
      inArea: true,
      alignX:
          _selfAlignment(
            justify,
            horizontal: true,
            anchorCentre: anchor.center.dx - areaLeft,
          ) ??
          _alignment(
            area.columnStart,
            area.columnEnd,
            anchor.center.dx - areaLeft,
          ),
      alignY:
          _selfAlignment(
            align,
            horizontal: false,
            anchorCentre: anchor.center.dy - areaTop,
          ) ??
          _alignment(area.rowStart, area.rowEnd, anchor.center.dy - areaTop),
    );
  }

  /// Whether [node] is a fixed box or inside one.
  bool _insideFixed(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode && engine.arena.isElement(cursor)) {
      if (engine.cascadedStyle(cursor).position == Kw.fixed) return true;
      cursor = engine.arena.flatParent(cursor);
    }
    return false;
  }

  /// The area [area] after the [tactics] in order.
  static PositionArea _turnArea(PositionArea area, List<TryTactic> tactics) {
    var turned = area;
    for (final tactic in tactics) {
      turned = switch (tactic) {
        TryTactic.flipBlock => turned.flipped(block: true, inline: false),
        TryTactic.flipInline => turned.flipped(block: false, inline: true),
        TryTactic.flipStart => turned.transposed,
      };
    }
    return turned;
  }

  /// Mirrors the self-alignment of [lanes] where [transform] mirrors its
  /// axis: start for end.
  static void _flipAlignment(_Lanes lanes, TryTransform transform) {
    for (final (prop, vertical) in const [
      (Prop.justifySelf, false),
      (Prop.alignSelf, true),
    ]) {
      if (lanes.kinds[prop] != ValueKind.keyword) continue;
      // The value came from the other property when the axes trade places.
      final sourceVertical = switch (transform.swapsAxes) {
        true => !vertical,
        false => vertical,
      };
      if (!transform.mirrors(vertical: sourceVertical)) continue;
      final mirrored = switch (lanes.first[prop].toInt()) {
        Kw.start => Kw.end,
        Kw.end => Kw.start,
        Kw.selfStart => Kw.selfEnd,
        Kw.selfEnd => Kw.selfStart,
        Kw.flexStart => Kw.flexEnd,
        Kw.flexEnd => Kw.flexStart,
        Kw.left => Kw.right,
        Kw.right => Kw.left,
        final other => other,
      };
      lanes.first[prop] = mirrored * 1.0;
    }
  }

  String? _defaultName(_Lanes lanes) {
    if (lanes.kinds[Prop.positionAnchor] != ValueKind.atom) return null;
    final text = engine.arena.atoms
        .resolve(lanes.first[Prop.positionAnchor].toInt())
        .trim();
    if (!text.startsWith('--')) return null;
    return text;
  }

  /// Centring on the anchor at [centre] for `anchor-center`, or in the
  /// room the box has when it has no anchor; `null` for other keywords.
  static AreaAlignment? _anchorCentre(int keyword, double? centre) {
    if (keyword != Kw.anchorCenter) return null;
    if (centre == null) return const AlignFraction(0.5);
    return AlignCentreOn(centre);
  }

  /// The alignment [keyword] asks for in an area, or `null` for the one
  /// toward the anchor that `normal` gives; `anchor-center` centres on
  /// [anchorCentre].
  static AreaAlignment? _selfAlignment(
    int keyword, {
    required bool horizontal,
    required double anchorCentre,
  }) => switch (keyword) {
    Kw.start || Kw.selfStart || Kw.flexStart => const AlignFraction(0),
    Kw.end || Kw.selfEnd || Kw.flexEnd => const AlignFraction(1),
    Kw.left when horizontal => const AlignFraction(0),
    Kw.right when horizontal => const AlignFraction(1),
    Kw.center => const AlignFraction(0.5),
    Kw.anchorCenter => AlignCentreOn(anchorCentre),
    _ => null,
  };

  /// How a box aligns in the area from region [start] to [end]: toward the
  /// anchor in a region beside it, centred in the middle region, from the
  /// anchor's far edge when it spans the middle and one side, and centred
  /// on the anchor when it spans all three.
  static AreaAlignment _alignment(int start, int end, double anchorCentre) =>
      switch ((start, end)) {
        (0, 0) => const AlignFraction(1),
        (2, 2) => const AlignFraction(0),
        (1, 1) => const AlignFraction(0.5),
        (0, 1) => const AlignFraction(1),
        (1, 2) => const AlignFraction(0),
        _ => AlignCentreOn(anchorCentre),
      };

  /// Gathers, once per layout pass, the elements that are anchors, by name,
  /// in tree order.
  void _collectAnchors() {
    if (_pass == engine.pass) return;
    _pass = engine.pass;
    _anchors.clear();
    if (!engine.styles.usesAnchors) return;
    final arena = engine.arena;
    void visit(int node) {
      var child = arena.flatFirstChild(node);
      while (child != DocumentArena.noNode) {
        if (arena.isElement(child)) {
          final style = engine.style(child);
          if (style.isDisplayNone) {
            child = arena.flatNextSibling(child);
            continue;
          }
          final atom = style.rawAtom(Prop.anchorName);
          if (atom >= 0) {
            for (final name in arena.atoms.resolve(atom).split(',')) {
              final trimmed = name.trim();
              if (trimmed.startsWith('--')) {
                (_anchors[trimmed] ??= []).add(child);
              }
            }
          }
          visit(child);
        }
        child = arena.flatNextSibling(child);
      }
    }

    visit(0);
  }

  /// The anchor named [name] that [node] is placed against: the last in
  /// tree order that is not [node] or inside it.
  int? anchorOf(int node, String name) {
    if (name == _invokerName) return _invokerOf(node);
    final candidates = _anchors[name];
    if (candidates == null) return null;
    for (var index = candidates.length - 1; index >= 0; index--) {
      final candidate = candidates[index];
      if (!_isInside(candidate, node)) return candidate;
    }
    return null;
  }

  /// The name the invoker of a popover goes by among the anchors: no
  /// author name can be written like it.
  static const String _invokerName = '::invoker';

  /// The element that opened [node], when it is one that can be an anchor.
  int? _invokerOf(int node) {
    final layer = engine.arena.topLayer;
    if (layer.isEmpty) return null;
    final invoker = layer.invokerOf(node);
    if (invoker == DocumentArena.noNode) return null;
    if (!engine.arena.isConnected(invoker) || _isInside(invoker, node)) {
      return null;
    }
    if (engine.style(invoker).isDisplayNone) return null;
    return invoker;
  }

  bool _isInside(int candidate, int node) {
    var cursor = candidate;
    while (cursor != DocumentArena.noNode) {
      if (cursor == node) return true;
      cursor = engine.arena.flatParent(cursor);
    }
    return false;
  }
}

/// The lanes of a style being made: copied from one, written over, and
/// made a style of their own.
final class _Lanes {
  _Lanes(this.kinds, this.first, this.second);

  factory _Lanes.of(ComputedStyle style) {
    final lanes = _Lanes(
      Uint8List(Prop.count),
      Float64List(Prop.count),
      Float64List(Prop.count),
    );
    style.copyLanes(lanes.kinds, lanes.first, lanes.second, _identity);
    return lanes;
  }

  static final List<int> _identity = [
    for (var prop = 0; prop < Prop.count; prop++) prop,
  ];

  final Uint8List kinds;
  final Float64List first;
  final Float64List second;

  /// These lanes, lane `prop` taken from lane `from[prop]`.
  _Lanes permuted(List<int> from) {
    final next = _Lanes(
      Uint8List(Prop.count),
      Float64List(Prop.count),
      Float64List(Prop.count),
    );
    for (var prop = 0; prop < Prop.count; prop++) {
      final source = from[prop];
      next.kinds[prop] = kinds[source];
      next.first[prop] = first[source];
      next.second[prop] = second[source];
    }
    return next;
  }

  /// Writes [value] into lane [prop], its lengths resolved against the font
  /// of [style].
  void write(
    int prop,
    CssValue value,
    ComputedStyle style,
    LayoutEngine engine,
  ) {
    switch (value.kind) {
      case ValueKind.initial:
        write(prop, PropertyTable.infos[prop].initial, style, engine);
      case ValueKind.inherit || ValueKind.unsetKeyword:
        return;
      case ValueKind.length:
        kinds[prop] = ValueKind.length;
        if (value.math case final math?) {
          final resolved = math.resolved(
            style.fontSize,
            engine.rootFontSize,
            engine.viewportWidth,
            engine.viewportHeight,
          );
          if (!resolved.hasPercent) {
            first[prop] = 0;
            second[prop] = resolved.evaluate(style.fontSize);
            return;
          }
          first[prop] = MathRegistry.register(resolved) * 1.0;
          second[prop] = MathRegistry.marker;
          return;
        }
        first[prop] = value.percent;
        second[prop] = value.resolvePx(
          fontSize: style.fontSize,
          rootFontSize: engine.rootFontSize,
          viewportWidth: engine.viewportWidth,
          viewportHeight: engine.viewportHeight,
        );
      default:
        kinds[prop] = value.kind;
        first[prop] = value.number;
        second[prop] = 0;
    }
  }

  /// A style of these lanes, standing in for [base], whose hashes it keeps.
  ComputedStyle toStyle(ComputedStyle base) =>
      ComputedStyle(kinds, first, second, base.hash, base.layoutKey);
}

/// What one box's anchor functions are resolved against, for one of the
/// positions it tries.
final class _Scope implements AnchorScope {
  _Scope(
    this._owner,
    this.node,
    this.container,
    this.style,
    this.frame,
    this._rects,
    this._transform,
    this._defaultAnchor,
  );

  final AnchorPositioning _owner;
  final int node;
  final int container;
  final ComputedStyle style;
  final PlacementFrame frame;
  final Map<String, ui.Rect?> _rects;
  final TryTransform _transform;
  final String? _defaultAnchor;

  /// The name of the default anchor, or `null`.
  String? get defaultAnchor => _defaultAnchor;

  /// The property being resolved.
  var _prop = Prop.top;

  /// Whether the value being resolved was written for the vertical axis.
  var _sourceVertical = true;

  LayoutEngine get _engine => _owner.engine;

  static bool _isVertical(int prop) =>
      prop == Prop.top ||
      prop == Prop.bottom ||
      prop == Prop.height ||
      prop == Prop.minHeight ||
      prop == Prop.maxHeight ||
      prop == Prop.marginTop ||
      prop == Prop.marginBottom;

  bool get _vertical => _isVertical(_prop);

  bool get _fromEnd => _prop == Prop.bottom || _prop == Prop.right;

  bool get _isMargin =>
      _prop == Prop.marginTop ||
      _prop == Prop.marginRight ||
      _prop == Prop.marginBottom ||
      _prop == Prop.marginLeft;

  /// The value of [text] for [prop], written for [source] before the
  /// tactics moved it, or `null` when it is invalid there.
  double? evaluate(String text, int prop, int source) {
    _prop = prop;
    _sourceVertical = _isVertical(source);
    return AnchorExpression.parse(text)?.resolve(this);
  }

  @override
  double length(CssValue value) {
    // Margins count percentages of the containing block's width.
    final basis = switch (_vertical && !_isMargin) {
      true => frame.height,
      false => frame.width,
    };
    return value.resolvePx(
          fontSize: style.fontSize,
          rootFontSize: _engine.rootFontSize,
          viewportWidth: _engine.viewportWidth,
          viewportHeight: _engine.viewportHeight,
        ) +
        value.percent * basis / 100;
  }

  /// The border box of the anchor named [name], or the default anchor, in
  /// the frame's coordinates.
  ui.Rect? rect(String? name) {
    final wanted = name ?? _defaultAnchor;
    if (wanted == null) return null;
    if (_rects.containsKey(wanted)) return _rects[wanted];
    final anchor = _owner.anchorOf(node, wanted);
    final result = switch (anchor) {
      final found? => _relative(found),
      null => null,
    };
    _rects[wanted] = result;
    return result;
  }

  ui.Rect _relative(int anchor) {
    final box = switch (_engine.style(anchor).display == Kw.inline) {
      true => _inlineBox(anchor) ?? _engine.borderBoxInDocument(anchor),
      false => _engine.borderBoxInDocument(anchor),
    };
    final origin = _frameOrigin();
    return box.shift(-origin);
  }

  /// The box around the fragments of the inline element [node] on its
  /// lines, in document coordinates, or `null` when it has none.
  ui.Rect? _inlineBox(int node) {
    final engine = _engine;
    var block = engine.arena.flatParent(node);
    while (block != DocumentArena.noNode) {
      if (engine.store.runs[block] case final runs?) {
        final origin = engine.borderBoxInDocument(block).topLeft;
        ui.Rect? union;
        for (final run in runs) {
          for (final range in run.boxes) {
            if (range.node != node) continue;
            final paragraph = engine.inline.paragraphFor(run);
            for (final box in paragraph.getBoxesForRange(
              range.start,
              range.end,
            )) {
              final rect = box.toRect().shift(origin.translate(run.x, run.y));
              union = union?.expandToInclude(rect) ?? rect;
            }
          }
        }
        if (union != null) return union;
      }
      block = engine.arena.flatParent(block);
    }
    return null;
  }

  /// Where the frame's padding box starts in document coordinates.
  ui.Offset _frameOrigin() {
    final root = _engine.rootElement();
    if (container == root) return ui.Offset(frame.x, frame.y);
    final box = _engine.borderBoxInDocument(container);
    final metrics = BoxMetrics(_engine.style(container), 0, _engine.units);
    return box.topLeft.translate(metrics.borderLeft, metrics.borderTop);
  }

  @override
  double? anchorEdge(String? name, AnchorSide side) {
    // `anchor()` places insets only.
    if (!AnchorPositioning.isInset(_prop)) return null;
    final anchor = rect(name);
    if (anchor == null) return null;
    final vertical = _vertical;
    final fraction = switch (side) {
      AnchorFraction(:final fraction, vertical: final axis?) =>
        switch (_transform.endsVertical(vertical: axis) == vertical) {
          true => _mirror(fraction, axis),
          false => null,
        },
      AnchorFraction(:final fraction) => _mirror(fraction, _sourceVertical),
      AnchorRelative(:final outside) => switch (_fromEnd != outside) {
        true => 1.0,
        false => 0.0,
      },
    };
    if (fraction == null) return null;
    final position = switch (vertical) {
      true => anchor.top + fraction * anchor.height,
      false => anchor.left + fraction * anchor.width,
    };
    final size = switch (vertical) {
      true => frame.height,
      false => frame.width,
    };
    return switch (_fromEnd) {
      true => size - position,
      false => position,
    };
  }

  /// [fraction] along an axis written as [vertical], mirrored when the
  /// tactics mirror that axis.
  double _mirror(double fraction, bool vertical) =>
      switch (_transform.mirrors(vertical: vertical)) {
        true => 1 - fraction,
        false => fraction,
      };

  @override
  double? anchorSize(String? name, AnchorDimension dimension) {
    final anchor = rect(name);
    if (anchor == null) return null;
    final swaps = _transform.swapsAxes;
    return switch (dimension) {
      AnchorDimension.width => switch (swaps) {
        true => anchor.height,
        false => anchor.width,
      },
      AnchorDimension.height => switch (swaps) {
        true => anchor.width,
        false => anchor.height,
      },
      AnchorDimension.sameAxis => switch (_vertical) {
        true => anchor.height,
        false => anchor.width,
      },
    };
  }
}
