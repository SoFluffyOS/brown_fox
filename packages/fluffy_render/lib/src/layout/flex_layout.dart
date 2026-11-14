import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';

final class _Item {
  _Item(this.node, this.style, this.metrics);

  final int node;
  final ComputedStyle style;
  final BoxMetrics metrics;

  /// Set for a bare text child, laid out as an anonymous block.
  InlineRun? run;
  List<int> textItems = const [];

  int order = 0;
  double grow = 0;
  double shrink = 1;

  /// Border-box sizes along the main axis.
  double basis = 0;
  double minMain = 0;
  double maxMain = double.infinity;
  double hypothetical = 0;
  double target = 0;
  bool frozen = false;

  /// A column item whose `min-height: auto` keeps it at least as tall as
  /// its content: its overflow is visible.
  bool autoMinimum = false;

  /// The border-box height its content gives it, once measured.
  double content = double.nan;

  /// The border-box height its content takes without its own set height:
  /// a column item's automatic minimum is the smaller of the two.
  double contentSuggestion = double.nan;

  /// The border-box height a column item's own `height` gives it where
  /// that resolves, a percentage of a column of definite height included:
  /// its automatic minimum is no more. Infinity without one.
  double specifiedMain = double.infinity;

  /// A table down a column: its measured height, the least its rows need,
  /// is its least main size, whatever its own height or min size says.
  bool table = false;

  double mainMarginStart = 0;
  double mainMarginEnd = 0;
  double crossMarginStart = 0;
  double crossMarginEnd = 0;
  bool autoMainStart = false;
  bool autoMainEnd = false;
  bool autoCrossStart = false;
  bool autoCrossEnd = false;

  double cross = 0;
  double baseline = double.nan;
  double mainPosition = 0;
  double crossPosition = 0;
  int alignSelf = Kw.auto;

  /// Where an anonymous item that shows no line stands, from the
  /// container's border box.
  double emptyTop = 0;

  /// Estimated rather than laid out: it starts below what layout reaches.
  bool estimated = false;

  /// The cross alignment that applies: its own `align-self`, or the
  /// container's `align-items`.
  int align = Kw.stretch;

  /// Whether [align] is `safe`: an item too big for its line stays at the
  /// line's cross start.
  bool safeAlign = false;

  double get outerHypothetical =>
      hypothetical + mainMarginStart + mainMarginEnd;
  double get outerTarget => target + mainMarginStart + mainMarginEnd;
  double get outerCross => cross + crossMarginStart + crossMarginEnd;

  /// The cross size its content takes, where a row stretched it ahead of
  /// sizing its line.
  double contentCross = double.nan;

  /// The baseline it is aligned by in a row: its own, or, when it has none,
  /// the bottom of its border box, as css-align synthesizes it.
  double get alignedBaseline => switch (baseline.isNaN) {
    true => cross,
    false => baseline,
  };

  /// The baseline of its last line, from its border box top.
  double lastBaseline = double.nan;

  /// The baseline it is aligned by under `last baseline`: that of its last
  /// line, or, when it has none, the bottom of its border box.
  double get alignedLastBaseline => switch (lastBaseline.isNaN) {
    true => cross,
    false => lastBaseline,
  };

  double get outerContentCross => switch (contentCross.isNaN) {
    true => outerCross,
    false => contentCross + crossMarginStart + crossMarginEnd,
  };
}

final class _Line {
  final List<_Item> items = [];
  double cross = 0;
  double crossPosition = 0;
  double maxBaseline = 0;

  /// How far below their last baselines the items aligned by them reach,
  /// margins included: the group stands that far above the line's end.
  double maxLastDescent = 0;
}

/// Flexbox layout: lines, flexible lengths with min and max clamping, cross
/// alignment, `justify-content`, `align-content`, gaps, `order` and
/// reversed directions.
final class FlexLayouter {
  FlexLayouter(this.engine);

  final LayoutEngine engine;

  /// Min-content and max-content widths of the flex container [node].
  (double, double) intrinsic(int node) {
    final style = engine.style(node);
    final isRow = _isRow(style);
    final wraps = style.keywordOf(Prop.flexWrap) != Kw.nowrap;
    var minimum = 0.0;
    var maximum = 0.0;
    var count = 0;
    final gap = switch (isRow) {
      true => style.lengthOf(Prop.columnGap, 0),
      false => 0.0,
    };
    // A row of known height gives a picture of auto width that height
    // through its ratio, a percentage of it too.
    final ownHeight = switch (isRow &&
        style.kindOf(Prop.height) == ValueKind.length &&
        style.percentOf(Prop.height) == 0) {
      true => math.max(
        0.0,
        style.pxOf(Prop.height) -
            switch (style.sizesBorderBox) {
              true => BoxMetrics(style, 0, engine.units).extraHeight,
              false => 0.0,
            },
      ),
      false => null,
    };
    // A column that wraps within a fixed height puts its lines side by
    // side; an item that does not set its own height is laid out at its
    // max-content width to know it.
    final lineLimit = switch (!isRow && wraps) {
      true =>
        _fixedHeight(style, Prop.height) ?? _fixedHeight(style, Prop.maxHeight),
      false => null,
    };
    final columnItems = switch (lineLimit) {
      null => null,
      _ => <(double, double)>[],
    };
    for (final group in engine.anonymousItems(node)) {
      final child = group.first;
      final isText = engine.joinsAnonymousItem(child);
      final (contentMin, contentMax) = switch (isText) {
        true => engine.intrinsic.runIntrinsic(node, group),
        false => _elementIntrinsic(child, ownHeight),
      };
      final (childMin, childMax) = switch (isRow && !isText) {
        true => _clampedByBasis(child, contentMin, contentMax),
        false => (contentMin, contentMax),
      };
      count++;
      if (columnItems != null) {
        final main = switch (isText) {
          true => _runHeight(node, group, childMax),
          false =>
            _fixedOuterHeight(child) ?? _measuredOuterHeight(child, childMax),
        };
        columnItems.add((main, childMax));
      }
      if (isRow) {
        maximum += childMax;
        minimum = switch (wraps) {
          true => math.max(minimum, childMin),
          false => minimum + childMin,
        };
        continue;
      }
      maximum = math.max(maximum, childMax);
      minimum = math.max(minimum, childMin);
    }
    if (isRow && count > 1) {
      maximum += gap * (count - 1);
      if (!wraps) minimum += gap * (count - 1);
    }
    if ((lineLimit, columnItems) case (final limit?, final heights?)) {
      maximum = math.max(
        maximum,
        _columnLinesWidth(style, heights, limit),
      );
    }
    return (minimum, maximum);
  }

  /// The width of the lines a column flex container of [style] that wraps
  /// within [limit] breaks its items into, each item's outer height and
  /// max-content width given, the lines side by side with the column gap
  /// between them, as Chrome measures them.
  double _columnLinesWidth(
    ComputedStyle style,
    List<(double, double)> items,
    double limit,
  ) {
    final rowGap = style.lengthOf(Prop.rowGap, 0);
    final columnGap = style.lengthOf(Prop.columnGap, 0);
    var total = 0.0;
    var lines = 0;
    var lineMain = 0.0;
    var lineCross = 0.0;
    var inLine = 0;
    for (final (main, cross) in items) {
      if (inLine > 0 && lineMain + rowGap + main > limit + 0.01) {
        total += lineCross;
        lines++;
        lineMain = 0;
        lineCross = 0;
        inLine = 0;
      }
      lineMain += switch (inLine) {
        0 => main,
        _ => rowGap + main,
      };
      lineCross = math.max(lineCross, cross);
      inLine++;
    }
    if (inLine > 0) {
      total += lineCross;
      lines++;
    }
    return total + columnGap * math.max(0, lines - 1);
  }

  /// The content height a fixed `height` or `max-height` ([prop]) of
  /// [style] gives, or `null` when it has none or a percentage one.
  double? _fixedHeight(ComputedStyle style, int prop) {
    if (style.kindOf(prop) != ValueKind.length) return null;
    if (style.percentOf(prop) != 0) return null;
    final value = style.pxOf(prop);
    return switch (style.sizesBorderBox) {
      true => math.max(
        0.0,
        value - BoxMetrics(style, 0, engine.units).extraHeight,
      ),
      false => value,
    };
  }

  /// The outer height of the column flex item [child] when its flex basis
  /// or its height is a fixed length, within its fixed min-height and
  /// max-height; `null` when it would have to be laid out to know it.
  double? _fixedOuterHeight(int child) {
    final style = engine.style(child);
    final basis = switch (style.kindOf(Prop.flexBasis)) {
      ValueKind.auto => _fixedHeight(style, Prop.height),
      _ => _fixedHeight(style, Prop.flexBasis),
    };
    if (basis == null) return null;
    var height = basis;
    for (final prop in [Prop.minHeight, Prop.maxHeight]) {
      if (style.kindOf(prop) != ValueKind.length) continue;
      final limit = _fixedHeight(style, prop);
      if (limit == null) return null;
      height = switch (prop == Prop.minHeight) {
        true => math.max(height, limit),
        false => math.min(height, limit),
      };
    }
    final metrics = BoxMetrics(style, 0, engine.units);
    return height +
        metrics.extraHeight +
        metrics.marginTop +
        metrics.marginBottom;
  }

  /// The outer height of the column flex item [child] laid out [width] wide
  /// at most, its outer max-content width: what a column that wraps and is
  /// sized by its content breaks its items into lines by, as Chrome does.
  double _measuredOuterHeight(int child, double width) {
    engine.block.layout(
      child,
      width,
      shrinkToFit: true,
      bfcRoot: true,
      memo: true,
    );
    final store = engine.store;
    return store.marginTop[child] +
        engine.height(child) +
        store.marginBottom[child];
  }

  /// The height of the text run [group] of the flex container [node] laid
  /// out [width] wide, its max-content width.
  double _runHeight(int node, List<int> group, double width) =>
      engine.inline.layoutRun(node, group, width)?.height ?? 0.0;

  (double, double) _elementIntrinsic(int child, double? rowHeight) {
    final style = engine.style(child);
    final metrics = BoxMetrics(style, 0, engine.units);
    final autoWidth =
        style.kindOf(Prop.width) == ValueKind.auto &&
        style.kindOf(Prop.flexBasis) == ValueKind.auto;
    if (rowHeight != null && autoWidth) {
      if (_widthThroughRatio(child, style, metrics, rowHeight)
          case final transferred?) {
        // Kept within its own min-width and max-width.
        double? limit(int prop) {
          final fixed =
              style.kindOf(prop) == ValueKind.length &&
              style.percentOf(prop) == 0;
          if (!fixed) return null;
          return style.pxOf(prop) +
              switch (style.sizesBorderBox) {
                true => 0.0,
                false => metrics.extraWidth,
              };
        }

        var width = transferred;
        if (limit(Prop.maxWidth) case final maximum?) {
          width = math.min(width, maximum);
        }
        if (limit(Prop.minWidth) case final minimum?) {
          width = math.max(width, minimum);
        }
        return (width + metrics.marginWidth, width + metrics.marginWidth);
      }
    }
    return (
      engine.intrinsic.minContent(child) + metrics.marginWidth,
      engine.intrinsic.maxContent(child) + metrics.marginWidth,
    );
  }

  /// The outer min-content and max-content contributions [minimum] and
  /// [maximum] of the row item [child], clamped by its flex base size where
  /// that is a fixed length: no more than it when the item cannot grow, no
  /// less when it cannot shrink, then within its min and max width, an
  /// automatic minimum being its content's (css-flexbox 9.9.3), as Chrome
  /// sums a row's items.
  (double, double) _clampedByBasis(int child, double minimum, double maximum) {
    final style = engine.style(child);
    final fixedBasis =
        style.kindOf(Prop.flexBasis) == ValueKind.length &&
        style.percentOf(Prop.flexBasis) == 0;
    if (!fixedBasis) return (minimum, maximum);
    final growable = style.numberOf(Prop.flexGrow) > 0;
    final shrinkable = style.numberOf(Prop.flexShrink) > 0;
    if (growable && shrinkable) return (minimum, maximum);
    final metrics = BoxMetrics(style, 0, engine.units);
    final extra = metrics.extraWidth;
    double toBorderBox(double value) => switch (style.sizesBorderBox) {
      true => value,
      false => value + extra,
    };
    double? fixed(int prop) {
      if (style.kindOf(prop) != ValueKind.length) return null;
      if (style.percentOf(prop) != 0) return null;
      return toBorderBox(style.pxOf(prop));
    }

    // `min-content`, `max-content` and `fit-content` name the item's own
    // content widths, fit-content its widest in a pass of no set width.
    double? named(int prop) {
      if (style.kindOf(prop) != ValueKind.keyword) return null;
      final keyword = style.keywordOf(prop);
      final known =
          keyword == Kw.minContent ||
          keyword == Kw.maxContent ||
          keyword == Kw.fitContent;
      if (!known) return null;
      final (least, most) = engine.intrinsic.contentWidths(child);
      return switch (keyword) {
        Kw.minContent => least + extra,
        _ => most + extra,
      };
    }

    // A flex base size is never less than the padding and border.
    final base = math.max(extra, toBorderBox(style.pxOf(Prop.flexBasis)));
    final ceiling =
        fixed(Prop.maxWidth) ?? named(Prop.maxWidth) ?? double.infinity;
    final scrolls = style.isScrollContainer || engine.scrollsAsControl(child);
    final floor = switch (style.kindOf(Prop.minWidth)) {
      ValueKind.auto when !scrolls => math.min(
        math.min(
          engine.intrinsic.contentSizeSuggestion(child),
          fixed(Prop.width) ?? double.infinity,
        ),
        ceiling,
      ),
      _ => fixed(Prop.minWidth) ?? named(Prop.minWidth) ?? 0.0,
    };
    final margins = metrics.marginWidth;
    double clamp(double outer) {
      var width = outer - margins;
      if (!growable) width = math.min(width, base);
      if (!shrinkable) width = math.max(width, base);
      width = math.max(math.min(width, ceiling), math.max(floor, extra));
      return width + margins;
    }

    return (clamp(minimum), clamp(maximum));
  }

  bool _isRow(ComputedStyle style) {
    final direction = style.keywordOf(Prop.flexDirection);
    return direction == Kw.row || direction == Kw.rowReverse;
  }

  /// Lays out the children of the flex container [node] and returns the
  /// content height. [definiteHeight] is the container's content height when
  /// it is specified.
  /// The main size of the longest line of the last layout.
  double _longestLine = 0;

  /// [minHeight] and [maxHeight] clamp a content height that is not
  /// specified; the items flex within the clamped height.
  double layout(
    int node,
    double contentWidth,
    double? definiteHeight,
    BoxMetrics metrics, {
    double? minHeight,
    double? maxHeight,
    bool heightIsClamped = false,
  }) {
    final style = engine.style(node);
    final isRow = _isRow(style);
    // A percentage of the height of a column that sets none is no length:
    // a min-height that stretches the column does not make it one.
    final percentHeight = switch (heightIsClamped) {
      true => null,
      false => definiteHeight,
    };
    final direction = style.keywordOf(Prop.flexDirection);
    final reverse = direction == Kw.rowReverse || direction == Kw.columnReverse;
    // A row of a container that reads from the right starts at its right
    // edge, as a reversed row of one that reads from the left does.
    final mirrored =
        reverse != (isRow && style.keywordOf(Prop.direction) == Kw.rtl);
    final wraps = style.keywordOf(Prop.flexWrap) != Kw.nowrap;
    final wrapReverse = style.keywordOf(Prop.flexWrap) == Kw.wrapReverse;
    // A percentage row-gap is of the height, nothing while it is unknown; a
    // column-gap is of the width.
    final rowGap = style.lengthOf(Prop.rowGap, percentHeight ?? 0);
    final columnGap = style.lengthOf(Prop.columnGap, contentWidth);
    final (mainGap, crossGap) = switch (isRow) {
      true => (columnGap, rowGap),
      false => (rowGap, columnGap),
    };
    final containerMain = switch (isRow) {
      true => contentWidth,
      false => definiteHeight ?? double.infinity,
    };
    final containerCross = switch (isRow) {
      true => definiteHeight,
      false => contentWidth,
    };

    // Items placed one after another down the page, each line below the
    // one before, can be estimated where they start below what layout
    // reaches: nothing after them moves them. Told before the items are
    // measured, so a pass held for a box among them knows how far to hold.
    final stacksItems = !isRow && !reverse && containerMain.isInfinite;
    final stacksLines =
        isRow && wraps && !wrapReverse && containerCross == null;
    final deferral = engine.deferral;
    deferral.setFlowLike(node, value: stacksItems || stacksLines);
    final items = _collect(node, style, contentWidth, isRow, percentHeight);
    // Flexing down a column of known height needs each item's content
    // height before any item is placed.
    if (!isRow && containerMain.isFinite) {
      for (final item in items) {
        _measureContent(item, node, contentWidth, style);
      }
    }
    final lines = _breakLines(items, containerMain, mainGap, wraps);
    for (final line in lines) {
      _resolveFlexibleLengths(line, containerMain, mainGap, isRow);
    }
    final flowY = deferral.flowY;
    final top = flowY + metrics.contentTop;
    switch ((stacksItems || stacksLines) && deferral.active) {
      case true when stacksItems:
        _layoutStacked(lines, node, contentWidth, style, top, mainGap);
      case true:
        _layoutLines(lines, node, contentWidth, style, top, crossGap);
      case false:
        for (final line in lines) {
          for (final item in line.items) {
            _layoutItem(
              item,
              node,
              contentWidth,
              isRow,
              containerCross,
              style,
              percentBase: percentHeight,
            );
          }
        }
    }
    deferral.flowY = flowY;
    final naturalCross = _lineCrossSizes(lines, containerCross, wraps);
    _alignContent(lines, containerCross, crossGap, style, wrapReverse);
    for (final line in lines) {
      _stretch(line, contentWidth, isRow);
      _positionLine(
        line,
        node,
        style,
        metrics,
        isRow,
        mirrored,
        containerMain,
        mainGap,
      );
    }
    _assignRuns(node, lines);

    var crossTotal = 0.0;
    for (var index = 0; index < lines.length; index++) {
      crossTotal += lines[index].cross;
      if (index > 0) crossTotal += crossGap;
    }
    var mainTotal = 0.0;
    for (final line in lines) {
      var lineMain = 0.0;
      for (var index = 0; index < line.items.length; index++) {
        lineMain += line.items[index].outerTarget;
        if (index > 0) lineMain += mainGap;
      }
      mainTotal = math.max(mainTotal, lineMain);
    }
    _longestLine = mainTotal;
    _recordBaseline(node, lines, metrics, isRow, style);
    if (definiteHeight == null) {
      final natural = switch (isRow) {
        true => crossTotal,
        false => mainTotal,
      };
      var clamped = natural;
      if (maxHeight case final maximum? when !isRow) {
        clamped = math.min(clamped, maximum);
      }
      if (minHeight case final minimum?) clamped = math.max(clamped, minimum);
      // A container held to a min-height or max-height flexes its items
      // within that height, as if it were set.
      final resized = (clamped - natural).abs() > 0.01;
      if (resized) {
        final height = layout(
          node,
          contentWidth,
          clamped,
          metrics,
          heightIsClamped: true,
        );
        // A column that wraps at its max-height is as tall as its longest
        // line, as Chrome sizes it, not the height it wrapped at.
        final longest = math.max(_longestLine, minHeight ?? 0.0);
        final shrinks =
            !isRow && wraps && clamped < natural && longest < clamped - 0.01;
        if (!shrinks) return height;
        return layout(
          node,
          contentWidth,
          longest,
          metrics,
          heightIsClamped: true,
        );
      }
    }
    // A taller column of items that keep their size at its start places
    // them as before; anything else moves with the container's height.
    final keepsItems =
        !isRow &&
        !reverse &&
        lines.length == 1 &&
        _startsItems(style.keywordOf(Prop.justifyContent)) &&
        items.every(
          (item) => item.grow == 0 && !item.autoMainStart && !item.autoMainEnd,
        );
    readsOwnHeight = !keepsItems;
    naturalHeight = switch (isRow) {
      true when !naturalCross.isNaN => naturalCross,
      true => crossTotal,
      false => mainTotal,
    };
    return switch (isRow) {
      true => definiteHeight ?? crossTotal,
      false => definiteHeight ?? mainTotal,
    };
  }

  /// Whether the container last laid out places its items by its own
  /// height beyond holding them: set as the last thing [layout] does, so the
  /// caller reads its own container's answer right after the call.
  bool readsOwnHeight = true;

  /// The height the items of the container last laid out take, whatever
  /// height it is set to: read right after [layout], as [readsOwnHeight].
  double naturalHeight = 0;

  /// [keyword] as the flex line reads it: `start` and `end` name the sides
  /// of the writing mode, so a line [reversed] against it has `end` at its
  /// flex start and `start` at its flex end.
  static int _alongLine(int keyword, {required bool reversed}) {
    if (!reversed) return keyword;
    return switch (keyword) {
      Kw.end => Kw.flexStart,
      Kw.start => Kw.flexEnd,
      _ => keyword,
    };
  }

  static bool _startsItems(int justify) =>
      justify != Kw.flexEnd &&
      justify != Kw.end &&
      justify != Kw.right &&
      justify != Kw.center &&
      justify != Kw.spaceBetween &&
      justify != Kw.spaceAround &&
      justify != Kw.spaceEvenly;

  List<_Item> _collect(
    int node,
    ComputedStyle containerStyle,
    double contentWidth,
    bool isRow,
    double? percentHeight,
  ) {
    final items = <_Item>[];
    final floating = <int>[];
    _Item? open;
    // A fieldset's legend stands in its border, no item.
    final legend = engine.borderLegend(node);
    for (final child in engine.flowChildren(node)) {
      final kind = engine.classify(child);
      if (kind == FlowKind.skip || child == legend) continue;
      if (kind == FlowKind.outOfFlow) {
        engine.store.staticX[child] = 0;
        engine.store.staticLine[child] = 0;
        engine.store.staticY[child] = 0;
        engine.deferral.placedStatic(child);
        floating.add(child);
        continue;
      }
      final isText = engine.joinsAnonymousItem(child);
      // Text and the <br>s between it run on in one anonymous item.
      if (isText && open != null) {
        open.textItems = [...open.textItems, child];
        continue;
      }
      if (isText && engine.isBlankItemText(child)) continue;
      final style = switch (isText) {
        true => containerStyle,
        false => engine.style(child),
      };
      final metrics = switch (isText) {
        true => BoxMetrics(_blank, contentWidth, engine.units),
        false => BoxMetrics(style, contentWidth, engine.units),
      };
      final item = _Item(child, style, metrics);
      open = switch (isText) {
        true => item,
        false => null,
      };
      if (isText) item.textItems = [child];
      if (!isText) {
        item.order = style.numberOf(Prop.order).toInt();
        item.grow = style.numberOf(Prop.flexGrow);
        item.shrink = style.numberOf(Prop.flexShrink);
        item.alignSelf = style.keywordOf(Prop.alignSelf);
      }
      item.mainMarginStart = switch (isRow) {
        true => metrics.marginLeft,
        false => metrics.marginTop,
      };
      item.mainMarginEnd = switch (isRow) {
        true => metrics.marginRight,
        false => metrics.marginBottom,
      };
      item.crossMarginStart = switch (isRow) {
        true => metrics.marginTop,
        false => metrics.marginLeft,
      };
      item.crossMarginEnd = switch (isRow) {
        true => metrics.marginBottom,
        false => metrics.marginRight,
      };
      item.autoMainStart = switch (isRow) {
        true => metrics.autoMarginLeft,
        false => metrics.autoMarginTop,
      };
      item.autoMainEnd = switch (isRow) {
        true => metrics.autoMarginRight,
        false => metrics.autoMarginBottom,
      };
      item.autoCrossStart = switch (isRow) {
        true => metrics.autoMarginTop,
        false => metrics.autoMarginLeft,
      };
      item.autoCrossEnd = switch (isRow) {
        true => metrics.autoMarginBottom,
        false => metrics.autoMarginRight,
      };
      items.add(item);
    }
    for (final item in items) {
      _sizeMain(item, contentWidth, isRow, containerStyle, percentHeight);
    }
    switch (floating.isEmpty) {
      case true:
        engine.store.outOfFlow.remove(node);
      case false:
        engine.store.outOfFlow[node] = floating;
    }
    final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
    indexed.sort((a, b) {
      final byOrder = a.$2.order.compareTo(b.$2.order);
      if (byOrder != 0) return byOrder;
      return a.$1.compareTo(b.$1);
    });
    return [for (final entry in indexed) entry.$2];
  }

  static final ComputedStyle _blank = _makeBlank();

  static ComputedStyle _makeBlank() {
    final pool = StylePool();
    return pool[pool.initialId];
  }

  void _sizeMain(
    _Item item,
    double contentWidth,
    bool isRow,
    ComputedStyle containerStyle,
    double? percentHeight,
  ) {
    final style = item.style;
    final metrics = item.metrics;
    final borderBox = style.boxSizing == Kw.borderBox;
    final extra = switch (isRow) {
      true => metrics.extraWidth,
      false => metrics.extraHeight,
    };
    final sizeProp = switch (isRow) {
      true => Prop.width,
      false => Prop.height,
    };
    final minProp = switch (isRow) {
      true => Prop.minWidth,
      false => Prop.minHeight,
    };
    final maxProp = switch (isRow) {
      true => Prop.maxWidth,
      false => Prop.maxHeight,
    };
    final basisBasis = switch (isRow) {
      true => contentWidth,
      false => percentHeight ?? 0.0,
    };
    // A basis that is a percentage of a column's unset height is the item's
    // content, which its own height does not change either.
    final basisIsPercent =
        style.kindOf(Prop.flexBasis) == ValueKind.length &&
        style.percentOf(Prop.flexBasis) != 0;
    final percentIsContent = !isRow && percentHeight == null && basisIsPercent;

    double toBorderBox(double value) => switch (borderBox) {
      true => value,
      false => value + extra,
    };

    var basis = double.nan;
    final isText = item.textItems.isNotEmpty;
    final hasBasisLength =
        !isText &&
        !percentIsContent &&
        style.kindOf(Prop.flexBasis) == ValueKind.length;
    final hasSize =
        !isText &&
        !hasBasisLength &&
        !percentIsContent &&
        !(isRow && style.kindOf(Prop.flexBasis) == ValueKind.keyword) &&
        style.kindOf(sizeProp) == ValueKind.length &&
        // A percentage height of a column whose height is definite is a
        // length; of one whose height is not, it is the item's content.
        (isRow || style.percentOf(sizeProp) == 0 || percentHeight != null);
    if (hasBasisLength) {
      basis = toBorderBox(style.lengthOf(Prop.flexBasis, basisBasis));
    }
    final basisIsContent =
        !isText && isRow && style.kindOf(Prop.flexBasis) == ValueKind.keyword;
    if (basisIsContent) {
      final (content, widest) = engine.intrinsic.contentWidths(item.node);
      final minimum = content + extra;
      final maximum = widest + extra;
      final available = math.max(0.0, contentWidth - metrics.marginWidth);
      basis = switch (style.keywordOf(Prop.flexBasis)) {
        Kw.minContent => minimum,
        Kw.maxContent => maximum,
        _ => math.min(math.max(minimum, available), maximum),
      };
    }
    if (hasSize) basis = toBorderBox(style.lengthOf(sizeProp, basisBasis));
    // A flex base size is a content-box size, never less than nothing: a
    // border-box length below the padding and border starts from them.
    if (hasBasisLength || hasSize) basis = math.max(basis, extra);
    final autoBasis =
        isRow &&
        !isText &&
        !hasBasisLength &&
        !hasSize &&
        style.kindOf(Prop.flexBasis) == ValueKind.auto &&
        style.kindOf(Prop.width) == ValueKind.auto;
    if (autoBasis) {
      final transferred =
          _widthFromHeight(item, percentHeight) ??
          _widthFromStretch(item, percentHeight, containerStyle) ??
          _widthOfTurned(item, percentHeight, contentWidth, containerStyle);
      if (transferred != null) basis = transferred;
    }
    if (basis.isNaN) {
      basis = switch (isRow) {
        true => _contentMain(item, contentWidth),
        false => double.nan,
      };
    }
    item.basis = basis;

    var minimum = 0.0;
    final hasMin = !isText && style.kindOf(minProp) == ValueKind.length;
    // A scroll container's automatic minimum is nothing, a textarea's too;
    // a box that only clips, as an <img> does, keeps its content's.
    final scrolls =
        style.isScrollContainer || engine.scrollsAsControl(item.node);
    final contentMin = !hasMin && isRow && !isText && !scrolls;
    if (hasMin) minimum = toBorderBox(style.lengthOf(minProp, basisBasis));
    if (contentMin) {
      // A picture's content size comes through its ratio from a height it
      // is given or stretched to, as the spec's transferred size suggestion
      // has it; a box with `aspect-ratio` is no narrower than its content.
      final transferred =
          _widthFromHeight(item, percentHeight) ??
          _widthFromStretch(item, percentHeight, containerStyle);
      final suggestion = switch (transferred) {
        null => engine.intrinsic.contentSizeSuggestion(item.node),
        final double width
            when engine.measureReplaced(item.node, style) == null =>
          math.max(width, engine.intrinsic.contentMinContent(item.node)),
        final double width => width,
      };
      final content = _ratioBounded(item, suggestion, percentHeight);
      final specified = switch (style.kindOf(sizeProp) == ValueKind.length) {
        true => toBorderBox(style.lengthOf(sizeProp, basisBasis)),
        false => double.infinity,
      };
      minimum = math.min(content, specified);
    }
    // However far it shrinks, its border box holds its padding and border.
    item.minMain = math.max(minimum, extra);
    item.autoMinimum = !hasMin && !isRow && !isText && !scrolls;
    // Its own height, which layout for its content leaves aside when it is
    // a percentage, bounds a column item's automatic minimum.
    final ownSize =
        item.autoMinimum &&
        style.kindOf(sizeProp) == ValueKind.length &&
        (style.percentOf(sizeProp) == 0 || percentHeight != null);
    if (ownSize) {
      item.specifiedMain = toBorderBox(style.lengthOf(sizeProp, basisBasis));
    }
    if (!isText && style.kindOf(maxProp) == ValueKind.length) {
      item.maxMain = toBorderBox(style.lengthOf(maxProp, basisBasis));
    }
    // `max-content` and the like name the item's own content widths.
    if (!isText && isRow) {
      if (_contentLimit(item, maxProp, contentWidth) case final limit?) {
        item.maxMain = limit;
      }
      if (_contentLimit(item, minProp, contentWidth) case final limit?) {
        item.minMain = limit;
      }
    }
    // A table is never narrower than its columns need nor shorter than its
    // rows: that is the least its main size can be, whatever its own size
    // or min size says, as in Chrome. Down a column it is measured for it.
    final isTable = !isText && _isTable(style);
    if (isTable && isRow) {
      final least =
          engine.table.fixedLeast(item.node) ??
          engine.intrinsic.contentMinContent(item.node);
      item.minMain = math.max(item.minMain, least);
      item.maxMain = math.max(item.maxMain, least);
    }
    if (isTable && !isRow) {
      item.table = true;
      item.autoMinimum = true;
    }
    if (!basis.isNaN) {
      item.hypothetical = math.min(math.max(basis, item.minMain), item.maxMain);
    }
  }

  /// The border-box width a `min-content`, `max-content` or `fit-content`
  /// value of [prop] gives the row item [item], or `null` for another value.
  double? _contentLimit(_Item item, int prop, double contentWidth) {
    final style = item.style;
    if (style.kindOf(prop) != ValueKind.keyword) return null;
    final keyword = style.keywordOf(prop);
    final named =
        keyword == Kw.minContent ||
        keyword == Kw.maxContent ||
        keyword == Kw.fitContent;
    if (!named) return null;
    final metrics = item.metrics;
    final (content, widest) = engine.intrinsic.contentWidths(item.node);
    final minimum = content + metrics.extraWidth;
    final maximum = widest + metrics.extraWidth;
    final available = math.max(0.0, contentWidth - metrics.marginWidth);
    return switch (keyword) {
      Kw.minContent => minimum,
      Kw.maxContent => maximum,
      _ => math.min(math.max(minimum, available), maximum),
    };
  }

  /// The border-box width a picture in a row takes from a height it is
  /// given through its ratio, or `null` when it has no ratio or no height
  /// that resolves, a percentage needing the row's [percentHeight].
  double? _widthFromHeight(_Item item, double? percentHeight) =>
      _widthThroughRatio(item.node, item.style, item.metrics, percentHeight);

  double? _widthThroughRatio(
    int node,
    ComputedStyle style,
    BoxMetrics metrics,
    double? percentHeight,
  ) {
    if (style.kindOf(Prop.height) != ValueKind.length) return null;
    final percent = style.percentOf(Prop.height) != 0;
    if (percent && percentHeight == null) return null;
    // A width attribute is a width of its own, as a presentational hint,
    // which a height does not reach through the ratio.
    if (engine.block.hintsSize(node, Atoms.width, style)) return null;
    final ratio = _ratioOf(node, style);
    if (ratio == null) return null;
    final borderBox = style.boxSizing == Kw.borderBox;
    var height = style.lengthOf(Prop.height, percentHeight ?? 0);
    if (borderBox) height -= metrics.extraHeight;
    // The height it stands at is kept within its min-height and max-height.
    final maximum = _heightLimit(style, metrics, Prop.maxHeight, percentHeight);
    if (maximum != null) height = math.min(height, maximum);
    final minimum = _heightLimit(style, metrics, Prop.minHeight, percentHeight);
    if (minimum != null) height = math.max(height, minimum);
    return _widthAt(ratio, math.max(0.0, height), metrics);
  }

  /// The content height the min-height or max-height [prop] of [style]
  /// gives, or `null` when it is no length, or a percentage of no definite
  /// [percentHeight].
  static double? _heightLimit(
    ComputedStyle style,
    BoxMetrics metrics,
    int prop,
    double? percentHeight,
  ) {
    if (style.kindOf(prop) != ValueKind.length) return null;
    if (style.percentOf(prop) != 0 && percentHeight == null) return null;
    final value = style.lengthOf(prop, percentHeight ?? 0);
    return switch (style.boxSizing == Kw.borderBox) {
      true => value - metrics.extraHeight,
      false => value,
    };
  }

  /// [width], the content size suggestion of the row [item], kept within
  /// the widths its min-height and max-height give through its
  /// `aspect-ratio` (css-flexbox 4.5), as Chrome bounds it; a picture keeps
  /// its own, and a box without a ratio has none to bound it.
  double _ratioBounded(_Item item, double width, double? percentHeight) {
    final style = item.style;
    if (engine.block.aspectRatio(style) == null) return width;
    if (engine.measureReplaced(item.node, style) != null) return width;
    final ratio = _ratioOf(item.node, style);
    if (ratio == null) return width;
    final metrics = item.metrics;
    var result = width;
    final maximum = _heightLimit(style, metrics, Prop.maxHeight, percentHeight);
    if (maximum != null) {
      result = math.min(
        result,
        _widthAt(ratio, math.max(0.0, maximum), metrics),
      );
    }
    final minimum = _heightLimit(style, metrics, Prop.minHeight, percentHeight);
    if (minimum != null) {
      result = math.max(
        result,
        _widthAt(ratio, math.max(0.0, minimum), metrics),
      );
    }
    return result;
  }

  /// The width over height [style] gives the box [node]: a picture's own
  /// proportions, or the `aspect-ratio` of another box, with whether that
  /// ratio is of its border box rather than its content box. `null` when it
  /// has none.
  (double, bool)? _ratioOf(int node, ComputedStyle style) {
    final replaced = engine.measureReplaced(node, style);
    if (replaced != null) {
      final usable =
          replaced.ratio && replaced.width > 0 && replaced.height > 0;
      if (!usable) return null;
      return (replaced.width / replaced.height, false);
    }
    final ratio = engine.block.aspectRatio(style);
    if (ratio == null) return null;
    return (ratio, engine.block.ratioSizesBorderBox(style));
  }

  /// The border-box width [ratio] gives a box [contentHeight] tall inside.
  static double _widthAt(
    (double, bool) ratio,
    double contentHeight,
    BoxMetrics metrics,
  ) => switch (ratio) {
    (final value, true) => (contentHeight + metrics.extraHeight) * value,
    (final value, false) => contentHeight * value + metrics.extraWidth,
  };

  /// The border-box width a picture of auto height in a row of one line
  /// takes through its ratio from the height it is stretched to, the row's
  /// definite [percentHeight], as Chrome sizes an svg stretched in an
  /// inline-flex link of set height.
  double? _widthFromStretch(
    _Item item,
    double? percentHeight,
    ComputedStyle containerStyle,
  ) {
    final style = item.style;
    if (percentHeight == null || !_autoHeight(item)) return null;
    // A width attribute keeps its width, as a presentational hint does.
    if (!_autoWidth(item)) return null;
    if (containerStyle.keywordOf(Prop.flexWrap) != Kw.nowrap) return null;
    if (_align(item, containerStyle) != Kw.stretch) return null;
    if (item.autoCrossStart || item.autoCrossEnd) return null;
    final ratio = _ratioOf(item.node, style);
    if (ratio == null) return null;
    final metrics = item.metrics;
    final stretched = BoxMetrics.clampHeight(
      style,
      math.max(
        0.0,
        percentHeight - item.crossMarginStart - item.crossMarginEnd,
      ),
      percentHeight,
      engine.units,
    );
    return _widthAt(
      ratio,
      math.max(0.0, stretched - metrics.extraHeight),
      metrics,
    );
  }

  /// The width of an item whose lines run down, laid out with them as long
  /// as the container's definite height lets them run, stretched to it when
  /// the item stretches: its lines wrap at that height, and the columns
  /// they make are its width.
  double? _widthOfTurned(
    _Item item,
    double? percentHeight,
    double contentWidth,
    ComputedStyle containerStyle,
  ) {
    if (percentHeight == null) return null;
    final writing = engine.writing;
    if (!writing.inUse || !writing.isRoot(item.node)) return null;
    final style = item.style;
    final stretches =
        _autoHeight(item) &&
        containerStyle.keywordOf(Prop.flexWrap) == Kw.nowrap &&
        _align(item, containerStyle) == Kw.stretch &&
        !item.autoCrossStart &&
        !item.autoCrossEnd;
    final forcedHeight = switch (stretches) {
      true => BoxMetrics.clampHeight(
        style,
        math.max(
          0.0,
          percentHeight - item.crossMarginStart - item.crossMarginEnd,
        ),
        percentHeight,
        engine.units,
      ),
      false => null,
    };
    engine.block.layout(
      item.node,
      contentWidth,
      shrinkToFit: true,
      forcedHeight: forcedHeight,
      containingHeight: percentHeight,
      bfcRoot: true,
      memo: true,
    );
    return engine.width(item.node);
  }

  double _contentMain(_Item item, double contentWidth) {
    // A picture with no natural width takes the width of the row, as its
    // content size, before the row shares it out.
    if (item.textItems.isEmpty) {
      final style = engine.style(item.node);
      final fills =
          engine.measureReplaced(item.node, style) != null &&
          engine.intrinsic.fillsContainer(item.node, style);
      if (fills) {
        final margins = BoxMetrics(style, contentWidth, engine.units);
        return math.max(0.0, contentWidth - margins.marginWidth);
      }
    }
    if (item.textItems.isNotEmpty) {
      final (_, maximum) = engine.intrinsic.runIntrinsic(
        engine.arena.flatParent(item.node),
        item.textItems,
      );
      return math.min(maximum, contentWidth);
    }
    return engine.intrinsic.maxContent(item.node);
  }

  List<_Line> _breakLines(
    List<_Item> items,
    double containerMain,
    double mainGap,
    bool wraps,
  ) {
    final lines = <_Line>[];
    var line = _Line();
    var used = 0.0;
    for (final item in items) {
      final size = switch (item.hypothetical.isNaN) {
        true => 0.0,
        false => item.outerHypothetical,
      };
      final gap = switch (line.items.isEmpty) {
        true => 0.0,
        false => mainGap,
      };
      final overflows = used + gap + size > containerMain + 0.001;
      if (wraps && overflows && line.items.isNotEmpty) {
        lines.add(line);
        line = _Line();
        used = 0;
      }
      used += switch (line.items.isEmpty) {
        true => size,
        false => mainGap + size,
      };
      line.items.add(item);
    }
    if (line.items.isNotEmpty || lines.isEmpty) lines.add(line);
    return lines;
  }

  void _resolveFlexibleLengths(
    _Line line,
    double containerMain,
    double mainGap,
    bool isRow,
  ) {
    // Shrinking is shared out by the flex base sizes inside padding and
    // border, as Chrome and the spec share it.
    double inner(_Item item) => math.max(
      0.0,
      item.basis -
          switch (isRow) {
            true => item.metrics.extraWidth,
            false => item.metrics.extraHeight,
          },
    );
    final items = line.items;
    final gaps = mainGap * math.max(0, items.length - 1);
    if (containerMain.isInfinite) {
      for (final item in items) {
        item.target = switch (item.hypothetical.isNaN) {
          true => 0.0,
          false => item.hypothetical,
        };
        item.frozen = true;
      }
      return;
    }
    var hypotheticalSum = gaps;
    for (final item in items) {
      hypotheticalSum += item.outerHypothetical;
    }
    final growing = containerMain - hypotheticalSum > 0;
    for (final item in items) {
      final factor = switch (growing) {
        true => item.grow,
        false => item.shrink,
      };
      final basisBeyond = switch (growing) {
        true => item.basis > item.hypothetical,
        false => item.basis < item.hypothetical,
      };
      item.frozen = factor == 0 || basisBeyond;
      item.target = switch (item.frozen) {
        true => item.hypothetical,
        false => item.basis,
      };
    }
    final initialFree = containerMain - gaps - _frozenAndBasisSum(items);
    for (var guard = 0; guard < 64; guard++) {
      if (items.every((item) => item.frozen)) break;
      var free = containerMain - gaps;
      for (final item in items) {
        free -= switch (item.frozen) {
          true => item.outerTarget,
          false => item.basis + item.mainMarginStart + item.mainMarginEnd,
        };
      }
      var factorSum = 0.0;
      var scaledSum = 0.0;
      for (final item in items) {
        if (item.frozen) continue;
        factorSum += switch (growing) {
          true => item.grow,
          false => item.shrink,
        };
        scaledSum += item.shrink * inner(item);
      }
      // Factors adding up to less than 1 take only that share of the free
      // space, or of the overflow when they shrink.
      if (factorSum < 1) {
        final scaled = initialFree * factorSum;
        if (scaled.abs() < free.abs()) free = scaled;
      }
      for (final item in items) {
        if (item.frozen) continue;
        if (growing) {
          item.target = item.basis + free * (item.grow / factorSum);
          continue;
        }
        final share = switch (scaledSum == 0) {
          true => 0.0,
          false => item.shrink * inner(item) / scaledSum,
        };
        item.target = item.basis + free * share;
      }
      var violation = 0.0;
      final clamped = <_Item, double>{};
      for (final item in items) {
        if (item.frozen) continue;
        final value = math.min(
          math.max(item.target, item.minMain),
          item.maxMain,
        );
        violation += value - item.target;
        clamped[item] = value;
      }
      for (final entry in clamped.entries) {
        final item = entry.key;
        final wasMin = entry.value > item.target;
        final wasMax = entry.value < item.target;
        item.target = entry.value;
        final freeze =
            violation == 0 ||
            (violation > 0 && wasMin) ||
            (violation < 0 && wasMax);
        if (freeze) item.frozen = true;
      }
    }
  }

  double _frozenAndBasisSum(List<_Item> items) {
    var sum = 0.0;
    for (final item in items) {
      sum += switch (item.frozen) {
        true => item.outerTarget,
        false => item.basis + item.mainMarginStart + item.mainMarginEnd,
      };
    }
    return sum;
  }

  /// Lays out the items of a column that grows with them, estimating those
  /// that start below what layout reaches. [top] is the document y of the
  /// container's content, never below where it is.
  void _layoutStacked(
    List<_Line> lines,
    int container,
    double contentWidth,
    ComputedStyle containerStyle,
    double top,
    double mainGap,
  ) {
    final deferral = engine.deferral;
    var cursor = 0.0;
    var first = true;
    for (final line in lines) {
      for (final item in line.items) {
        if (!first) cursor += mainGap;
        first = false;
        final itemTop = top + cursor + item.mainMarginStart;
        final estimated =
            item.textItems.isEmpty &&
            deferral.mayEstimateAt(itemTop) &&
            _estimateStacked(item, contentWidth, containerStyle);
        if (!estimated) {
          deferral.flowY = itemTop;
          _layoutItem(
            item,
            container,
            contentWidth,
            false,
            null,
            containerStyle,
          );
        }
        cursor += item.outerTarget;
      }
    }
  }

  bool _estimateStacked(
    _Item item,
    double contentWidth,
    ComputedStyle containerStyle,
  ) {
    final style = item.style;
    final stretch =
        _align(item, containerStyle) == Kw.stretch &&
        _autoWidth(item) &&
        !item.autoCrossStart &&
        !item.autoCrossEnd;
    final crossWidth = math.max(
      0.0,
      contentWidth - item.crossMarginStart - item.crossMarginEnd,
    );
    final deferral = engine.deferral;
    final node = item.node;
    final estimated = deferral.estimate(
      node,
      style,
      contentWidth,
      switch (stretch) {
        true => crossWidth,
        false => null,
      },
    );
    if (!estimated) return false;
    if (item.content.isNaN && (item.basis.isNaN || item.autoMinimum)) {
      item.content = engine.height(node);
      _applyContent(item);
    }
    item.target = item.hypothetical;
    deferral.resizeEstimate(node, item.target);
    item
      ..estimated = true
      ..cross = engine.width(node)
      ..baseline = double.nan;
    return true;
  }

  /// Lays out wrapped lines of a row that grows with them, estimating the
  /// lines that start below what layout reaches. [top] is the document y
  /// of the container's content, never below where it is.
  void _layoutLines(
    List<_Line> lines,
    int container,
    double contentWidth,
    ComputedStyle containerStyle,
    double top,
    double crossGap,
  ) {
    final deferral = engine.deferral;
    var lineTop = top;
    for (final line in lines) {
      var rise = 0.0;
      for (final item in line.items) {
        rise = math.min(rise, item.crossMarginStart);
      }
      final estimates = deferral.mayEstimateAt(lineTop + rise);
      var cross = 0.0;
      for (final item in line.items) {
        final estimated =
            estimates &&
            item.textItems.isEmpty &&
            _estimateInLine(item, contentWidth);
        if (!estimated) {
          deferral.flowY = lineTop + math.min(0.0, item.crossMarginStart);
          _layoutItem(
            item,
            container,
            contentWidth,
            true,
            null,
            containerStyle,
          );
        }
        cross = math.max(cross, item.outerCross);
      }
      lineTop += cross + crossGap;
    }
  }

  bool _estimateInLine(_Item item, double contentWidth) {
    final node = item.node;
    final estimated = engine.deferral.estimate(
      node,
      item.style,
      contentWidth,
      item.target,
    );
    if (!estimated) return false;
    item
      ..estimated = true
      ..cross = engine.height(node)
      ..baseline = double.nan;
    return true;
  }

  /// Lays [item] out. A row's items stretch to [containerCross]; their
  /// percentage heights resolve against [percentBase], the container's
  /// height only where it is definite: a min-height that makes the row
  /// taller gives them none, as in Chrome.
  void _layoutItem(
    _Item item,
    int container,
    double contentWidth,
    bool isRow,
    double? containerCross,
    ComputedStyle containerStyle, {
    double? percentBase,
  }) {
    // Down a column, baselines do not run across the line: baseline
    // alignment falls back to flex-start, last baseline to flex-end. An
    // item with an auto margin across takes no part in it either: its
    // margins place it.
    final autoAcross = item.autoCrossStart || item.autoCrossEnd;
    item.align = switch ((_align(item, containerStyle), isRow)) {
      (Kw.baseline, false) => Kw.flexStart,
      (Kw.lastBaseline, false) => Kw.flexEnd,
      (Kw.baseline || Kw.lastBaseline, true) when autoAcross => Kw.flexStart,
      (final alignment, _) => alignment,
    };
    item.safeAlign = _safeAlign(item, containerStyle);
    if (item.textItems.isNotEmpty) {
      // Down a column, the anonymous item is as wide as its text unless
      // align-items stretches it, so the container can move it across; in
      // a column that wraps, its text sizes its line.
      final wraps = containerStyle.keywordOf(Prop.flexWrap) != Kw.nowrap;
      final width = switch ((isRow, _stretchesText(containerStyle) && !wraps)) {
        (true, _) => item.target,
        (false, true) => contentWidth,
        (false, false) => _fitContent(container, item.textItems, contentWidth),
      };
      final run = engine.inline.layoutRun(container, item.textItems, width);
      item.run = run;
      item.cross = switch (isRow) {
        true => run?.height ?? 0,
        false => width,
      };
      if (!isRow) item.target = run?.height ?? 0;
      item.baseline = switch (run) {
        final value? => value.baseline,
        null => double.nan,
      };
      item.lastBaseline = switch (run) {
        final value? => value.lastBaseline,
        null => double.nan,
      };
      return;
    }
    final node = item.node;
    final style = item.style;
    final alignment = item.align;
    if (isRow) {
      // A row that wraps sizes its lines from their items first: an item is
      // stretched to its own line once the lines are sized, not to the
      // container ahead of them.
      final stretches =
          containerStyle.keywordOf(Prop.flexWrap) == Kw.nowrap &&
          alignment == Kw.stretch &&
          _autoHeight(item) &&
          !item.autoCrossStart &&
          !item.autoCrossEnd;
      final forcedHeight = switch ((stretches, containerCross)) {
        (true, final cross?) => BoxMetrics.clampHeight(
          style,
          math.max(0.0, cross - item.crossMarginStart - item.crossMarginEnd),
          cross,
          engine.units,
        ),
        _ => null,
      };
      // A percentage height in a row resolves against the container's
      // height when it is definite, a stretched container's included.
      engine.block.layout(
        node,
        contentWidth,
        forcedWidth: item.target,
        forcedHeight: forcedHeight,
        containingHeight: percentBase,
        bfcRoot: true,
        memo: true,
      );
      item.cross = engine.height(node);
      item.contentCross = switch (forcedHeight) {
        null => double.nan,
        _ => engine.store.flowHeight[node] + item.metrics.extraHeight,
      };
      item.baseline = engine.store.baseline[node];
      item.lastBaseline = engine.store.lastBaseline[node];
      return;
    }
    // In a column that wraps, each line is as wide as its widest item, so
    // an item first takes the width of its content and is stretched to its
    // line once the lines are sized.
    final multiLine = containerStyle.keywordOf(Prop.flexWrap) != Kw.nowrap;
    final stretch = _stretchesAcross(item, containerStyle) && !multiLine;
    final crossWidth =
        contentWidth - item.crossMarginStart - item.crossMarginEnd;
    // Down a column that grows with its items, an item is measured only
    // when it is placed, and its content sets or holds open its height.
    final measured =
        (item.basis.isNaN || item.autoMinimum) && item.content.isNaN;
    if (measured) {
      _layoutForContent(item, contentWidth, containerStyle);
      _applyContent(item);
      item.target = math.max(item.target, item.hypothetical);
    }
    final finalWidth = switch (stretch) {
      true => BoxMetrics.clampWidth(
        item.style,
        math.max(0.0, crossWidth),
        contentWidth,
        engine.units,
      ),
      false => null,
    };
    // A box measured a moment ago that keeps the height it measured has
    // nothing left to lay out, unless a percentage inside waits for it.
    final keepsMeasure =
        measured &&
        (item.target - engine.height(node)).abs() < 0.001 &&
        engine.store.heightFlags[node] & LayoutStore.heightPercentBelow == 0;
    if (keepsMeasure) {
      item.cross = engine.width(node);
      item.baseline = engine.store.baseline[node];
      return;
    }
    // Down a column whose height is indefinite, the height flexing gives an
    // item without one of its own is no basis for a percentage inside it,
    // which counts as auto (css-flexbox 9.8), as in Chrome.
    final indefinite = percentBase == null && !_ownHeight(style);
    final withoutPercents = engine.block.heightWithoutPercents;
    final added = indefinite && withoutPercents.add(node);
    final resized = engine.block.resizeHeight(
      node,
      contentWidth,
      forcedWidth: finalWidth,
      shrinkToFit: !stretch,
      forcedHeight: item.target,
    );
    if (!resized) {
      engine.block.layout(
        node,
        contentWidth,
        forcedWidth: finalWidth,
        forcedHeight: item.target,
        shrinkToFit: !stretch,
        bfcRoot: true,
        memo: true,
      );
    }
    if (added) withoutPercents.remove(node);
    item.cross = engine.width(node);
    item.baseline = engine.store.baseline[node];
  }

  /// Whether [style] makes a box a table.
  static bool _isTable(ComputedStyle style) =>
      style.display == Kw.table || style.display == Kw.inlineTable;

  /// Whether [style] gives a box a height of its own that needs no
  /// containing block.
  static bool _ownHeight(ComputedStyle style) =>
      style.kindOf(Prop.height) == ValueKind.length &&
      style.percentOf(Prop.height) == 0;

  /// Whether [item] has no height of its own: none from CSS and none its
  /// height attribute gives as a presentational hint, which keeps a picture
  /// from stretching across a row, as in Chrome.
  bool _autoHeight(_Item item) =>
      item.style.isAuto(Prop.height) &&
      !engine.block.hintsSize(item.node, Atoms.height, item.style);

  /// Whether [item] has no width of its own, as [_autoHeight] reads it.
  bool _autoWidth(_Item item) =>
      item.style.isAuto(Prop.width) &&
      !engine.block.hintsSize(item.node, Atoms.width, item.style);

  bool _stretchesAcross(_Item item, ComputedStyle containerStyle) =>
      _align(item, containerStyle) == Kw.stretch &&
      _autoWidth(item) &&
      !item.autoCrossStart &&
      !item.autoCrossEnd;

  /// Measures the height a column [item]'s content gives it, where flexing
  /// needs it: an item sized by its content, or one its content holds open.
  void _measureContent(
    _Item item,
    int container,
    double contentWidth,
    ComputedStyle containerStyle,
  ) {
    final needed = item.basis.isNaN || item.autoMinimum;
    if (!needed || !item.content.isNaN) return;
    if (item.textItems.isNotEmpty) {
      final run = engine.inline.layoutRun(
        container,
        item.textItems,
        contentWidth,
      );
      item.content = run?.height ?? 0;
      _applyContent(item);
      return;
    }
    _layoutForContent(item, contentWidth, containerStyle);
    _applyContent(item);
  }

  void _layoutForContent(
    _Item item,
    double contentWidth,
    ComputedStyle containerStyle,
  ) {
    final stretch = _stretchesAcross(item, containerStyle);
    engine.block.layout(
      item.node,
      contentWidth,
      forcedWidth: switch (stretch) {
        true => BoxMetrics.clampWidth(
          item.style,
          contentWidth - item.crossMarginStart - item.crossMarginEnd,
          contentWidth,
          engine.units,
        ),
        false => null,
      },
      shrinkToFit: !stretch,
      bfcRoot: true,
      memo: true,
    );
    item.content = engine.height(item.node);
    item.contentSuggestion =
        engine.store.flowHeight[item.node] + item.metrics.extraHeight;
  }

  void _applyContent(_Item item) {
    // A table's own height or flex-basis sizes its box below its captions,
    // which the item, its wrapper, holds as well.
    final captions = switch (item.basis.isNaN || !_isTable(item.style)) {
      true => null,
      false => engine.store.captionRoom[item.node],
    };
    if (captions case (final above, final below)) item.basis += above + below;
    if (item.basis.isNaN) item.basis = item.content;
    if (item.table) {
      item.minMain = math.max(item.minMain, item.content);
      item.maxMain = math.max(item.maxMain, item.content);
    } else if (item.autoMinimum) {
      final suggestion = math.min(
        switch (item.contentSuggestion.isNaN) {
          true => item.content,
          false => math.min(item.content, item.contentSuggestion),
        },
        item.specifiedMain,
      );
      item.minMain = math.max(
        item.minMain,
        math.min(suggestion, item.maxMain),
      );
    }
    item.hypothetical = math.min(
      math.max(item.basis, item.minMain),
      item.maxMain,
    );
  }

  /// Whether the alignment [_align] gives [item] is `safe`: its own
  /// `align-self`, or the container's `align-items` that `auto` takes.
  static bool _safeAlign(_Item item, ComputedStyle containerStyle) {
    final own = switch (item.textItems.isEmpty) {
      true => item.alignSelf,
      false => Kw.auto,
    };
    return switch (own) {
      Kw.auto => containerStyle.isSafe(Prop.alignItems),
      _ => item.style.isSafe(Prop.alignSelf),
    };
  }

  /// Whether the container's `align-items` stretches an anonymous item of
  /// text across it.
  static bool _stretchesText(ComputedStyle containerStyle) =>
      switch (containerStyle.keywordOf(Prop.alignItems)) {
        Kw.stretch || Kw.normal || Kw.auto => true,
        _ => false,
      };

  /// The fit-content width of the text [items] of [container] in [room]:
  /// their widest line unbroken when that fits, else [room], but never
  /// narrower than their longest word.
  double _fitContent(int container, List<int> items, double room) {
    final (minimum, maximum) = engine.intrinsic.runIntrinsic(container, items);
    return math.max(minimum, math.min(maximum, room));
  }

  int _align(_Item item, ComputedStyle containerStyle) {
    // Text sits in an anonymous item, aligned by the container; stretching
    // it leaves the text at the start.
    if (item.textItems.isNotEmpty) {
      return switch (containerStyle.keywordOf(Prop.alignItems)) {
        Kw.stretch || Kw.normal || Kw.auto => Kw.flexStart,
        Kw.anchorCenter => Kw.center,
        final alignment => alignment,
      };
    }
    final own = item.alignSelf;
    final alignment = switch (own) {
      Kw.auto => containerStyle.keywordOf(Prop.alignItems),
      _ => own,
    };
    // Away from an anchor, `anchor-center` centres.
    if (alignment == Kw.anchorCenter) return Kw.center;
    if (alignment == Kw.normal) return Kw.stretch;
    return alignment;
  }

  /// Sizes each line across and returns the lines' natural cross size, what
  /// they take before a single line takes the container's own.
  double _lineCrossSizes(
    List<_Line> lines,
    double? containerCross,
    bool wraps,
  ) {
    for (final line in lines) {
      var cross = 0.0;
      var ascent = 0.0;
      var descent = 0.0;
      var hasBaseline = false;
      var lastAscent = 0.0;
      var lastDescent = 0.0;
      for (final item in line.items) {
        if (item.align == Kw.lastBaseline) {
          final baseline = item.alignedLastBaseline;
          lastAscent = math.max(lastAscent, item.crossMarginStart + baseline);
          lastDescent = math.max(
            lastDescent,
            item.cross - baseline + item.crossMarginEnd,
          );
        }
        cross = math.max(cross, item.outerCross);
        final alignment = item.align;
        if (alignment == Kw.baseline) {
          final baseline = item.alignedBaseline;
          hasBaseline = true;
          ascent = math.max(ascent, item.crossMarginStart + baseline);
          descent = math.max(
            descent,
            item.cross - baseline + item.crossMarginEnd,
          );
        }
      }
      if (hasBaseline) cross = math.max(cross, ascent + descent);
      cross = math.max(cross, lastAscent + lastDescent);
      line.maxBaseline = ascent;
      line.maxLastDescent = lastDescent;
      line.cross = cross;
    }
    if (!wraps && lines.length == 1 && containerCross != null) {
      final line = lines.first;
      var natural = 0.0;
      for (final item in line.items) {
        natural = math.max(natural, item.outerContentCross);
      }
      natural = math.min(natural, line.cross);
      line.cross = containerCross;
      return natural;
    }
    return double.nan;
  }

  void _alignContent(
    List<_Line> lines,
    double? containerCross,
    double crossGap,
    ComputedStyle style,
    bool wrapReverse,
  ) {
    var used = 0.0;
    for (var index = 0; index < lines.length; index++) {
      used += lines[index].cross;
      if (index > 0) used += crossGap;
    }
    var offset = 0.0;
    var spacing = 0.0;
    if (containerCross != null && lines.isNotEmpty) {
      final free = containerCross - used;
      final content = _alongLine(
        style.keywordOf(Prop.alignContent),
        reversed: wrapReverse,
      );
      final multi = lines.length > 1;
      if (multi || style.keywordOf(Prop.flexWrap) != Kw.nowrap) {
        switch (content) {
          case Kw.stretch || Kw.normal:
            if (free > 0) {
              final extra = free / lines.length;
              for (final line in lines) {
                line.cross += extra;
              }
            }
          case Kw.flexEnd || Kw.end:
            offset = free;
          case Kw.center:
            offset = free / 2;
          case Kw.spaceBetween:
            if (free > 0 && lines.length > 1) {
              spacing = free / (lines.length - 1);
            }
          case Kw.spaceAround:
            if (free > 0) {
              spacing = free / lines.length;
              offset = spacing / 2;
            }
          case Kw.spaceEvenly:
            if (free > 0) {
              spacing = free / (lines.length + 1);
              offset = spacing;
            }
        }
      }
      // Lines too big for the container start at its start when safe.
      if (free < 0 && style.isSafe(Prop.alignContent)) {
        offset = switch (_alongLine(Kw.start, reversed: wrapReverse)) {
          Kw.flexEnd => free,
          _ => 0.0,
        };
      }
    }
    var cursor = offset;
    for (final line in lines) {
      line.crossPosition = cursor;
      cursor += line.cross + crossGap + spacing;
    }
    if (wrapReverse) {
      final total = switch (containerCross) {
        final value? => value,
        null => used,
      };
      for (final line in lines) {
        line.crossPosition = total - line.crossPosition - line.cross;
      }
    }
  }

  void _stretch(_Line line, double contentWidth, bool isRow) {
    for (final item in line.items) {
      if (item.textItems.isNotEmpty || item.estimated) continue;
      if (item.align != Kw.stretch) continue;
      if (item.autoCrossStart || item.autoCrossEnd) continue;
      final available =
          line.cross - item.crossMarginStart - item.crossMarginEnd;
      if (isRow) {
        if (!_autoHeight(item)) continue;
        if ((item.cross - available).abs() < 0.001) continue;
        final stretched = BoxMetrics.clampHeight(
          item.style,
          math.max(0.0, available),
          line.cross,
          engine.units,
        );
        final resized = engine.block.resizeHeight(
          item.node,
          contentWidth,
          forcedWidth: item.target,
          forcedHeight: stretched,
        );
        if (!resized) {
          engine.block.layout(
            item.node,
            contentWidth,
            forcedWidth: item.target,
            forcedHeight: stretched,
            bfcRoot: true,
            memo: true,
          );
        }
        item.cross = engine.height(item.node);
        continue;
      }
      if (!_autoWidth(item)) continue;
      if ((item.cross - available).abs() < 0.001) continue;
      engine.block.layout(
        item.node,
        contentWidth,
        forcedWidth: BoxMetrics.clampWidth(
          item.style,
          math.max(0.0, available),
          contentWidth,
          engine.units,
        ),
        forcedHeight: item.target,
        bfcRoot: true,
        memo: true,
      );
      item.cross = engine.width(item.node);
    }
  }

  void _positionLine(
    _Line line,
    int node,
    ComputedStyle style,
    BoxMetrics metrics,
    bool isRow,
    bool reverse,
    double containerMain,
    double mainGap,
  ) {
    final items = line.items;
    var used = mainGap * math.max(0, items.length - 1);
    var autoMargins = 0;
    for (final item in items) {
      used += item.outerTarget;
      if (item.autoMainStart) autoMargins++;
      if (item.autoMainEnd) autoMargins++;
    }
    final free = switch (containerMain.isInfinite) {
      true => 0.0,
      false => containerMain - used,
    };
    var offset = 0.0;
    var spacing = 0.0;
    var autoShare = 0.0;
    if (autoMargins > 0 && free > 0) autoShare = free / autoMargins;
    final distributes = autoMargins == 0 && free > 0;
    // Items too wide for the line overflow the side their alignment puts
    // them away from: an end-justified line spills out at its start, a
    // centred one on both sides.
    final overflows = autoMargins == 0 && free < 0;
    // `start` and `end` are the sides of the writing mode, which a reversed
    // line runs against.
    final direction = style.keywordOf(Prop.flexDirection);
    final reversed =
        direction == Kw.rowReverse || direction == Kw.columnReverse;
    final justify = _alongLine(
      style.keywordOf(Prop.justifyContent),
      reversed: reversed,
    );
    // A safe alignment puts an overflowing line at the start instead, as
    // space-around and space-evenly do, whose fallback is safe center
    // (css-align-3, 5.3), as in Chrome.
    final safe =
        style.isSafe(Prop.justifyContent) ||
        justify == Kw.spaceAround ||
        justify == Kw.spaceEvenly;
    final overflowing = switch (safe) {
      true => _alongLine(Kw.start, reversed: reversed),
      false => justify,
    };
    if (overflows) {
      offset = switch (overflowing) {
        Kw.flexEnd || Kw.end => free,
        Kw.right => switch (reverse) {
          true => 0.0,
          false => free,
        },
        Kw.left => switch (reverse) {
          true => free,
          false => 0.0,
        },
        Kw.center => free / 2,
        _ => 0.0,
      };
    }
    if (distributes) {
      switch (justify) {
        case Kw.flexEnd || Kw.end:
          offset = free;
        case Kw.right:
          offset = switch (reverse) {
            true => 0.0,
            false => free,
          };
        case Kw.left:
          offset = switch (reverse) {
            true => free,
            false => 0.0,
          };
        case Kw.center:
          offset = free / 2;
        case Kw.spaceBetween:
          if (items.length > 1) spacing = free / (items.length - 1);
        case Kw.spaceAround:
          spacing = free / items.length;
          offset = spacing / 2;
        case Kw.spaceEvenly:
          spacing = free / (items.length + 1);
          offset = spacing;
      }
    }
    var cursor = offset;
    for (final item in items) {
      // A mirrored line starts at its end edge, the right of a row or the
      // bottom of a column, so its items meet their end margins first.
      final (autoBefore, autoAfter, before) = switch (reverse) {
        true => (item.autoMainEnd, item.autoMainStart, item.mainMarginEnd),
        false => (item.autoMainStart, item.autoMainEnd, item.mainMarginStart),
      };
      if (autoBefore) cursor += autoShare;
      item.mainPosition = cursor + before;
      cursor += item.outerTarget + mainGap + spacing;
      if (autoAfter) cursor += autoShare;
    }
    final mainEnd = switch (containerMain.isInfinite) {
      true => used,
      false => containerMain,
    };
    // Lines that wrap in reverse start across at their far side: flex-start
    // is there, flex-end at the near side. `start` and `end` stay the
    // writing mode's.
    final farStart = style.keywordOf(Prop.flexWrap) == Kw.wrapReverse;
    for (final item in items) {
      final start = switch (reverse) {
        true => mainEnd - item.mainPosition - item.target,
        false => item.mainPosition,
      };
      final alignment = switch ((item.align, farStart)) {
        (Kw.flexStart || Kw.stretch, true) => Kw.flexEnd,
        (Kw.flexEnd, true) => Kw.flexStart,
        (final keyword, _) => keyword,
      };
      final slack = line.cross - item.outerCross;
      var crossOffset = item.crossMarginStart;
      final autoCentered =
          item.autoCrossStart && item.autoCrossEnd && slack > 0;
      final autoStart = !autoCentered && item.autoCrossStart && slack > 0;
      // An auto end margin alone takes the room below: the item stays at
      // the start whatever align-self says.
      final autoEnd = !autoCentered && item.autoCrossEnd && slack > 0;
      if (autoCentered) crossOffset += slack / 2;
      if (autoStart) crossOffset += slack;
      final safeStart = item.safeAlign && slack < 0;
      if (!autoCentered && !autoStart && !autoEnd && !safeStart) {
        switch (alignment) {
          case Kw.flexEnd || Kw.end || Kw.selfEnd:
            crossOffset += slack;
          case Kw.center:
            crossOffset += slack / 2;
          case Kw.baseline:
            crossOffset = line.maxBaseline - item.alignedBaseline;
          case Kw.lastBaseline:
            crossOffset =
                line.cross - line.maxLastDescent - item.alignedLastBaseline;
        }
      }
      item.crossPosition = line.crossPosition + crossOffset;
      _recordAutoMargins(item, isRow, autoShare, slack);
      _place(item, node, metrics, isRow, start);
    }
  }

  /// Keeps what the automatic margins of [item] came to, for
  /// `getComputedStyle`: the main axis shares its room among them, the cross
  /// axis gives them what the item leaves in its line.
  void _recordAutoMargins(
    _Item item,
    bool isRow,
    double mainShare,
    double lineSlack,
  ) {
    final store = engine.store;
    final hasAuto =
        item.autoMainStart ||
        item.autoMainEnd ||
        item.autoCrossStart ||
        item.autoCrossEnd;
    if (!hasAuto) {
      if (store.autoMargins.isNotEmpty) store.autoMargins.remove(item.node);
      return;
    }
    final slack = math.max(0.0, lineSlack);
    final crossStart = switch ((item.autoCrossStart, item.autoCrossEnd)) {
      (true, true) => slack / 2,
      (true, false) => slack,
      _ => 0.0,
    };
    final crossEnd = switch ((item.autoCrossStart, item.autoCrossEnd)) {
      (true, true) => slack / 2,
      (false, true) => slack,
      _ => 0.0,
    };
    final mainStart = switch (item.autoMainStart) {
      true => mainShare,
      false => 0.0,
    };
    final mainEnd = switch (item.autoMainEnd) {
      true => mainShare,
      false => 0.0,
    };
    store.autoMargins[item.node] = switch (isRow) {
      true => [crossStart, mainEnd, crossEnd, mainStart],
      false => [mainStart, crossEnd, mainEnd, crossStart],
    };
  }

  void _place(
    _Item item,
    int container,
    BoxMetrics metrics,
    bool isRow,
    double mainStart,
  ) {
    final x = switch (isRow) {
      true => metrics.contentLeft + mainStart,
      false => metrics.contentLeft + item.crossPosition,
    };
    final y = switch (isRow) {
      true => metrics.contentTop + item.crossPosition,
      false => metrics.contentTop + mainStart,
    };
    final run = item.run;
    if (run != null) {
      run.x = x - run.glyphShift;
      run.y = y;
      engine.inline.placeRun(run);
      return;
    }
    if (item.textItems.isNotEmpty) {
      item.emptyTop = y;
      return;
    }
    engine.setPosition(item.node, x, y);
  }

  void _assignRuns(int node, List<_Line> lines) {
    final runs = <InlineRun>[];
    final paint = <int>[];
    for (final line in lines) {
      for (final item in line.items) {
        final run = item.run;
        if (run == null && item.textItems.isEmpty) paint.add(item.node);
        if (run == null) continue;
        paint.add(-1 - runs.length);
        runs.add(run);
      }
    }
    final store = engine.store;
    if (runs.isNotEmpty) store.runs[node] = runs;
    switch (paint.isEmpty) {
      case true:
        store.paintItems.remove(node);
      case false:
        store.paintItems[node] = paint;
    }
  }

  void _recordBaseline(
    int node,
    List<_Line> lines,
    BoxMetrics metrics,
    bool isRow,
    ComputedStyle style,
  ) {
    engine.store.baseline[node] = double.nan;
    if (lines.isEmpty || lines.first.items.isEmpty) return;
    final item = lines.first.items.first;
    // An anonymous item with no line, as the empty text a `::before`
    // generates, synthesizes its baseline from its bottom edge: that of its
    // line when it stretches across a row, else its top.
    if (item.textItems.isNotEmpty && item.run == null) {
      final stretched =
          isRow &&
          switch (style.keywordOf(Prop.alignItems)) {
            Kw.stretch || Kw.normal || Kw.auto => true,
            _ => false,
          };
      final bottom = switch (stretched) {
        true => lines.first.cross,
        false => 0.0,
      };
      engine.store.baseline[node] = item.emptyTop - metrics.contentTop + bottom;
      return;
    }
    final top = switch (item.run) {
      final run? => run.y,
      null => engine.y(item.node),
    };
    // An item with no baseline of its own gives its bottom edge, as the
    // flexbox spec synthesizes it.
    final inItem = switch (item.baseline.isNaN) {
      true => switch (item.run) {
        final run? => run.height,
        null => engine.height(item.node),
      },
      false => item.baseline,
    };
    engine.store.baseline[node] = top - metrics.contentTop + inItem;
  }
}
