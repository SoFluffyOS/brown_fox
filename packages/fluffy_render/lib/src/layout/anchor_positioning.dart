import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/anchor_expression.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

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
/// tries: its insets and sizes in the frame, the frame itself when a
/// `position-area` narrows it, and how the box aligns in that area.
final class AnchorPlan {
  AnchorPlan({
    required this.frame,
    required this.left,
    required this.right,
    required this.top,
    required this.bottom,
    required this.width,
    required this.height,
    required this.marginTop,
    required this.marginRight,
    required this.marginBottom,
    required this.marginLeft,
    this.alignX,
    this.alignY,
  });

  final PlacementFrame frame;
  final double? left;
  final double? right;
  final double? top;
  final double? bottom;

  /// Border-box sizes `anchor-size()` set, or `null`.
  final double? width;
  final double? height;

  /// Margins after a flip, or `null` for the box's own.
  final double? marginTop;
  final double? marginRight;
  final double? marginBottom;
  final double? marginLeft;

  /// Where the box sits in the free room of a `position-area` along each
  /// axis, 0 at the start; `null` outside an area.
  final AreaAlignment? alignX;
  final AreaAlignment? alignY;
}

/// How a box aligns in its `position-area`: at a fraction of the free room,
/// or centred on a point, the anchor's centre.
sealed class AreaAlignment {
  const AreaAlignment();
}

final class AlignFraction extends AreaAlignment {
  const AlignFraction(this.fraction);

  final double fraction;
}

final class AlignCentreOn extends AreaAlignment {
  const AlignCentreOn(this.position);

  /// The point in the area's frame the box centres on.
  final double position;
}

/// One position a box tries: the declarations of an `@position-try` rule,
/// flips of its own insets, margins and area, or another area.
final class _TryOption {
  const _TryOption({
    this.declarations = const {},
    this.flipBlock = false,
    this.flipInline = false,
    this.area,
  });

  final Map<int, CssValue> declarations;
  final bool flipBlock;
  final bool flipInline;
  final String? area;
}

/// Anchor positioning: boxes that name an anchor with `anchor-name`, and
/// out-of-flow boxes placed against one with `anchor()` insets,
/// `anchor-size()` sizes, a `position-area` and `position-try-fallbacks`.
/// Anchors in the flow are laid out before out-of-flow boxes are, so a box
/// reads where its anchor ended up.
final class AnchorPositioning {
  AnchorPositioning(this.engine);

  final LayoutEngine engine;

  var _pass = -1;
  final Map<String, List<int>> _anchors = {};

  /// Whether [style] places its box against an anchor in any way.
  static bool isAnchored(ComputedStyle style) =>
      style.kindOf(Prop.top) == ValueKind.atom ||
      style.kindOf(Prop.right) == ValueKind.atom ||
      style.kindOf(Prop.bottom) == ValueKind.atom ||
      style.kindOf(Prop.left) == ValueKind.atom ||
      style.kindOf(Prop.width) == ValueKind.atom ||
      style.kindOf(Prop.height) == ValueKind.atom ||
      style.rawAtom(Prop.positionArea) >= 0;

  String? _text(ComputedStyle style, int prop) {
    final atom = style.rawAtom(prop);
    if (atom < 0) return null;
    final text = engine.arena.atoms.resolve(atom).trim();
    final lower = text.toLowerCase();
    if (lower == 'none' || lower == 'auto' || text.isEmpty) return null;
    return text;
  }

  /// The positions [style] tries after its own, in order.
  List<_TryOption> _options(ComputedStyle style) {
    final text = _text(style, Prop.positionTryFallbacks);
    if (text == null) return const [];
    final rules = engine.styles.positionTry;
    final options = <_TryOption>[];
    for (final part in text.split(',')) {
      final words = part.trim().split(RegExp(r'\s+'));
      if (words.isEmpty || words.first.isEmpty) continue;
      Map<int, CssValue>? declarations;
      var flipBlock = false;
      var flipInline = false;
      var known = true;
      var area = false;
      for (final word in words) {
        final lower = word.toLowerCase();
        if (word.startsWith('--')) {
          final rule = rules[word];
          if (rule == null) {
            known = false;
            continue;
          }
          declarations = {
            for (final declaration in rule)
              declaration.prop: ?declaration.value,
          };
          continue;
        }
        switch (lower) {
          case 'flip-block':
            flipBlock = !flipBlock;
          case 'flip-inline':
            flipInline = !flipInline;
          default:
            area = true;
        }
      }
      if (!known) continue;
      options.add(
        _TryOption(
          declarations: declarations ?? const {},
          flipBlock: flipBlock,
          flipInline: flipInline,
          area: switch (area) {
            true => part.trim(),
            false => null,
          },
        ),
      );
    }
    return options;
  }

  /// The plans [node] tries in [frame], the first its own position.
  Iterable<AnchorPlan> plans(
    int node,
    int container,
    ComputedStyle style,
    PlacementFrame frame,
  ) sync* {
    _collectAnchors();
    final scope = _Scope(this, node, container, style, frame);
    yield _plan(scope, style, frame, const _TryOption());
    for (final option in _options(style)) {
      yield _plan(scope, style, frame, option);
    }
  }

  AnchorPlan _plan(
    _Scope scope,
    ComputedStyle style,
    PlacementFrame frame,
    _TryOption option,
  ) {
    scope
      ..flipBlock = option.flipBlock
      ..flipInline = option.flipInline;
    double? inset(int prop) => scope.resolve(prop, option.declarations);
    var left = inset(Prop.left);
    var right = inset(Prop.right);
    var top = inset(Prop.top);
    var bottom = inset(Prop.bottom);
    final metrics = BoxMetrics(style, frame.width);
    double margin(int prop) {
      final source = scope.source(prop);
      final declared = option.declarations[source];
      if (declared != null && declared.kind == ValueKind.length) {
        return scope.lengthAlong(declared, prop);
      }
      return switch (source) {
        Prop.marginTop => metrics.marginTop,
        Prop.marginRight => metrics.marginRight,
        Prop.marginBottom => metrics.marginBottom,
        _ => metrics.marginLeft,
      };
    }

    final flips = option.flipBlock || option.flipInline;
    final hasMargins = option.declarations.keys.any(_isMargin);
    final margins = flips || hasMargins;
    final width = _size(scope, style, metrics, Prop.width, option);
    final height = _size(scope, style, metrics, Prop.height, option);
    final areaText = option.area ?? _text(style, Prop.positionArea);
    final area = switch (areaText) {
      final text? => _PositionArea.parse(text),
      null => null,
    };
    if (area == null) {
      return AnchorPlan(
        frame: frame,
        left: left,
        right: right,
        top: top,
        bottom: bottom,
        width: width,
        height: height,
        marginTop: _when(margins, () => margin(Prop.marginTop)),
        marginRight: _when(margins, () => margin(Prop.marginRight)),
        marginBottom: _when(margins, () => margin(Prop.marginBottom)),
        marginLeft: _when(margins, () => margin(Prop.marginLeft)),
      );
    }
    final flipped = area.flipped(
      block: option.flipBlock,
      inline: option.flipInline,
    );
    final anchor = scope.rect(null);
    if (anchor == null) {
      return AnchorPlan(
        frame: frame,
        left: left,
        right: right,
        top: top,
        bottom: bottom,
        width: width,
        height: height,
        marginTop: null,
        marginRight: null,
        marginBottom: null,
        marginLeft: null,
      );
    }
    final columns = [0.0, anchor.left, anchor.right, frame.width];
    final rows = [0.0, anchor.top, anchor.bottom, frame.height];
    final areaLeft = columns[flipped.columnStart];
    final areaRight = columns[flipped.columnEnd + 1];
    final areaTop = rows[flipped.rowStart];
    final areaBottom = rows[flipped.rowEnd + 1];
    final areaFrame = (
      x: frame.x + areaLeft,
      y: frame.y + areaTop,
      width: (areaRight - areaLeft).clamp(0.0, double.infinity),
      height: (areaBottom - areaTop).clamp(0.0, double.infinity),
    );
    // Insets in an area are measured from its edges; auto ones are zero.
    left ??= 0;
    right ??= 0;
    top ??= 0;
    bottom ??= 0;
    return AnchorPlan(
      frame: areaFrame,
      left: left,
      right: right,
      top: top,
      bottom: bottom,
      width: width,
      height: height,
      marginTop: _when(margins, () => margin(Prop.marginTop)),
      marginRight: _when(margins, () => margin(Prop.marginRight)),
      marginBottom: _when(margins, () => margin(Prop.marginBottom)),
      marginLeft: _when(margins, () => margin(Prop.marginLeft)),
      alignX: _alignment(
        flipped.columnStart,
        flipped.columnEnd,
        anchor.center.dx - areaLeft,
      ),
      alignY: _alignment(
        flipped.rowStart,
        flipped.rowEnd,
        anchor.center.dy - areaTop,
      ),
    );
  }

  static double? _when(bool condition, double Function() value) =>
      switch (condition) {
        true => value(),
        false => null,
      };

  static bool _isMargin(int prop) =>
      prop == Prop.marginTop ||
      prop == Prop.marginRight ||
      prop == Prop.marginBottom ||
      prop == Prop.marginLeft;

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

  /// The border-box size `anchor-size()` gives [prop], or `null`.
  double? _size(
    _Scope scope,
    ComputedStyle style,
    BoxMetrics metrics,
    int prop,
    _TryOption option,
  ) {
    final declared = option.declarations[prop];
    final value = switch (declared) {
      final value? when value.kind == ValueKind.atom => scope.expression(
        engine.arena.atoms.resolve(value.number.toInt()),
        prop,
      ),
      final value? when value.kind == ValueKind.length => scope.lengthAlong(
        value,
        prop,
      ),
      _ => switch (style.kindOf(prop) == ValueKind.atom) {
        true => scope.expression(
          engine.arena.atoms.resolve(style.rawAtom(prop)),
          prop,
        ),
        false => null,
      },
    };
    if (value == null) return null;
    final contentBox = style.boxSizing != Kw.borderBox;
    final extra = switch (prop == Prop.width) {
      true => metrics.extraWidth,
      false => metrics.extraHeight,
    };
    return switch (contentBox) {
      true => value + extra,
      false => value,
    };
  }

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
    final candidates = _anchors[name];
    if (candidates == null) return null;
    for (var index = candidates.length - 1; index >= 0; index--) {
      final candidate = candidates[index];
      if (!_isInside(candidate, node)) return candidate;
    }
    return null;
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

/// What one box's anchor functions are resolved against.
final class _Scope implements AnchorScope {
  _Scope(this._owner, this.node, this.container, this.style, this.frame);

  final AnchorPositioning _owner;
  final int node;
  final int container;
  final ComputedStyle style;
  final PlacementFrame frame;

  var flipBlock = false;
  var flipInline = false;

  /// The property being resolved, after any flip.
  var _prop = Prop.top;

  /// Whether the anchor sides read now are mirrored by a flip.
  var _mirrored = false;

  final Map<String?, ui.Rect?> _rects = {};

  LayoutEngine get _engine => _owner.engine;

  bool get _vertical =>
      _prop == Prop.top ||
      _prop == Prop.bottom ||
      _prop == Prop.height ||
      _prop == Prop.marginTop ||
      _prop == Prop.marginBottom;

  bool get _fromEnd => _prop == Prop.bottom || _prop == Prop.right;

  /// The property whose value [prop] takes under the flips.
  int source(int prop) {
    if (flipBlock) {
      switch (prop) {
        case Prop.top:
          return Prop.bottom;
        case Prop.bottom:
          return Prop.top;
        case Prop.marginTop:
          return Prop.marginBottom;
        case Prop.marginBottom:
          return Prop.marginTop;
      }
    }
    if (flipInline) {
      switch (prop) {
        case Prop.left:
          return Prop.right;
        case Prop.right:
          return Prop.left;
        case Prop.marginLeft:
          return Prop.marginRight;
        case Prop.marginRight:
          return Prop.marginLeft;
      }
    }
    return prop;
  }

  /// The inset [prop] in pixels from its side of the frame, or `null` for
  /// `auto` or an anchor that cannot be found without a fallback.
  double? resolve(int prop, Map<int, CssValue> declarations) {
    final from = source(prop);
    _prop = prop;
    _mirrored = from != prop;
    final declared = declarations[from];
    if (declared != null) {
      return switch (declared.kind) {
        ValueKind.length => lengthAlong(declared, prop),
        ValueKind.atom => _expression(
          _engine.arena.atoms.resolve(declared.number.toInt()),
        ),
        _ => null,
      };
    }
    return switch (style.kindOf(from)) {
      ValueKind.length => style.lengthOf(from, switch (_vertical) {
        true => frame.height,
        false => frame.width,
      }),
      ValueKind.atom => _expression(
        _engine.arena.atoms.resolve(style.rawAtom(from)),
      ),
      _ => null,
    };
  }

  /// The value of [text], an expression for [prop].
  double? expression(String text, int prop) {
    _prop = prop;
    _mirrored = false;
    return _expression(text);
  }

  double? _expression(String text) =>
      AnchorExpression.parse(text)?.resolve(this);

  /// [value] in pixels, its percentage of the frame along [prop]'s axis.
  double lengthAlong(CssValue value, int prop) {
    _prop = prop;
    return length(value);
  }

  @override
  double length(CssValue value) {
    final basis = switch (_vertical) {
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
    if (_rects.containsKey(name)) return _rects[name];
    final wanted = name ?? _defaultName();
    final anchor = switch (wanted) {
      final found? => _owner.anchorOf(node, found),
      null => null,
    };
    final result = switch (anchor) {
      final found? => _relative(found),
      null => null,
    };
    _rects[name] = result;
    return result;
  }

  String? _defaultName() {
    final atom = style.rawAtom(Prop.positionAnchor);
    if (atom < 0) return null;
    final text = _engine.arena.atoms.resolve(atom).trim();
    if (!text.startsWith('--')) return null;
    return text;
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
    if (container == root) return ui.Offset.zero;
    final box = _engine.borderBoxInDocument(container);
    final metrics = BoxMetrics(_engine.style(container), 0);
    return box.topLeft.translate(metrics.borderLeft, metrics.borderTop);
  }

  @override
  double? anchorEdge(String? name, AnchorSide side) {
    final anchor = rect(name);
    if (anchor == null) return null;
    final vertical = _vertical;
    var fraction = switch (side) {
      AnchorFraction(:final fraction, vertical: final axis?) => switch (axis ==
          vertical) {
        true => fraction,
        false => null,
      },
      AnchorFraction(:final fraction) => fraction,
      AnchorRelative(:final outside) => switch (_fromEnd != outside) {
        true => 1.0,
        false => 0.0,
      },
    };
    if (fraction == null) return null;
    // A flipped inset reads the opposite side of the one written.
    if (_mirrored && side is AnchorFraction) fraction = 1 - fraction;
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

  @override
  double? anchorSize(String? name, AnchorDimension dimension) {
    final anchor = rect(name);
    if (anchor == null) return null;
    return switch (dimension) {
      AnchorDimension.width => anchor.width,
      AnchorDimension.height => anchor.height,
      AnchorDimension.sameAxis => switch (_vertical) {
        true => anchor.height,
        false => anchor.width,
      },
    };
  }
}

/// The regions of a `position-area`: columns and rows of the three around
/// the anchor, 0 before it, 1 across it, 2 after it.
final class _PositionArea {
  const _PositionArea(
    this.columnStart,
    this.columnEnd,
    this.rowStart,
    this.rowEnd,
  );

  final int columnStart;
  final int columnEnd;
  final int rowStart;
  final int rowEnd;

  _PositionArea flipped({required bool block, required bool inline}) {
    final (columnFrom, columnTo) = switch (inline) {
      true => (2 - columnEnd, 2 - columnStart),
      false => (columnStart, columnEnd),
    };
    final (rowFrom, rowTo) = switch (block) {
      true => (2 - rowEnd, 2 - rowStart),
      false => (rowStart, rowEnd),
    };
    return _PositionArea(columnFrom, columnTo, rowFrom, rowTo);
  }

  static (int, int)? _column(String word) => switch (word) {
    'left' || 'x-start' || 'inline-start' || 'self-x-start' => (0, 0),
    'right' || 'x-end' || 'inline-end' || 'self-x-end' => (2, 2),
    'span-left' || 'span-x-start' || 'span-inline-start' => (0, 1),
    'span-right' || 'span-x-end' || 'span-inline-end' => (1, 2),
    _ => null,
  };

  static (int, int)? _row(String word) => switch (word) {
    'top' || 'y-start' || 'block-start' || 'self-y-start' => (0, 0),
    'bottom' || 'y-end' || 'block-end' || 'self-y-end' => (2, 2),
    'span-top' || 'span-y-start' || 'span-block-start' => (0, 1),
    'span-bottom' || 'span-y-end' || 'span-block-end' => (1, 2),
    _ => null,
  };

  /// Keywords that fit either axis.
  static (int, int)? _either(String word) => switch (word) {
    'center' => (1, 1),
    'span-all' => (0, 2),
    'start' || 'self-start' => (0, 0),
    'end' || 'self-end' => (2, 2),
    'span-start' || 'span-self-start' => (0, 1),
    'span-end' || 'span-self-end' => (1, 2),
    _ => null,
  };

  static _PositionArea? parse(String text) {
    final words = text.trim().toLowerCase().split(RegExp(r'\s+'));
    if (words.isEmpty || words.length > 2) return null;
    (int, int)? column;
    (int, int)? row;
    final pending = <(int, int)>[];
    for (final word in words) {
      if (_column(word) case final found?) {
        if (column != null) return null;
        column = found;
        continue;
      }
      if (_row(word) case final found?) {
        if (row != null) return null;
        row = found;
        continue;
      }
      final either = _either(word);
      if (either == null) return null;
      pending.add(either);
    }
    // Keywords that fit either axis fill the rows first, as the block axis
    // comes first, then the columns; one alone covers both.
    if (words.length == 1 && pending.length == 1) {
      return _PositionArea(
        pending.first.$1,
        pending.first.$2,
        pending.first.$1,
        pending.first.$2,
      );
    }
    for (final either in pending) {
      if (row == null) {
        row = either;
        continue;
      }
      column ??= either;
    }
    final (columnStart, columnEnd) = column ?? (0, 2);
    final (rowStart, rowEnd) = row ?? (0, 2);
    return _PositionArea(columnStart, columnEnd, rowStart, rowEnd);
  }
}
