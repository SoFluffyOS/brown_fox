import 'dart:math' as math;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

/// The columns of a multi-column container: how many and how wide.
typedef ColumnBox = ({int count, double width, double gap});

/// CSS multi-column layout for a block container whose content is laid out
/// at the width of one column and then shared out between the columns,
/// balanced to the shortest height that holds it. Content breaks between
/// the container's children and paragraphs, never inside one, as
/// `break-inside: avoid` asks of every child.
abstract final class MultiColumn {
  /// The columns [style] asks for in a content box [available] wide, or
  /// `null` when it is not a multi-column container or gets one column.
  static ColumnBox? of(ComputedStyle style, double available) {
    final countSet = !style.isAuto(Prop.columnCount);
    final widthSet = !style.isAuto(Prop.columnWidth);
    if (!countSet && !widthSet) return null;
    // `normal`, the initial gap, is 1em in a multi-column container.
    final gap = switch (style.kindOf(Prop.columnGap)) {
      ValueKind.length => style.lengthOf(Prop.columnGap, available),
      _ => style.fontSize,
    };
    final wanted = math.max(1, style.numberOf(Prop.columnCount).toInt());
    final width = math.max(1.0, style.pxOf(Prop.columnWidth));
    final fitting = math.max(1, ((available + gap) / (width + gap)).floor());
    final count = switch ((countSet, widthSet)) {
      (true, true) => math.min(wanted, fitting),
      (true, false) => wanted,
      _ => fitting,
    };
    if (count < 2) return null;
    final columnWidth = math.max(
      0.0,
      (available - gap * (count - 1)) / count,
    );
    return (count: count, width: columnWidth, gap: gap);
  }

  /// Moves the content of [node], laid out in one column from [top] down,
  /// into [columns] balanced columns and returns the content height they
  /// take, from [top].
  static double balance(
    LayoutEngine engine,
    int node,
    double top,
    ColumnBox columns,
  ) {
    final store = engine.store;
    final items = store.paintItems[node];
    if (items == null || items.isEmpty) return 0;
    final runs = store.runs[node];
    final tops = <double>[];
    final bottoms = <double>[];
    for (final item in items) {
      final (start, end) = switch (item < 0) {
        true => switch (runs?[-1 - item]) {
          final run? => (run.y, run.y + run.height),
          null => (top, top),
        },
        false => (engine.y(item), engine.y(item) + engine.height(item)),
      };
      tops.add(start);
      bottoms.add(math.max(start, end));
    }
    var tallest = 0.0;
    for (var index = 0; index < items.length; index++) {
      tallest = math.max(tallest, bottoms[index] - tops[index]);
    }
    final total = bottoms.fold(top, math.max) - top;
    // The shortest column height that fits the content in the columns there
    // are, to a tenth of a pixel.
    var low = math.max(tallest, total / columns.count);
    var high = math.max(low, total);
    if (_columnsFor(tops, bottoms, top, low) > columns.count) {
      while (high - low > 0.1) {
        final middle = (low + high) / 2;
        final fits = _columnsFor(tops, bottoms, top, middle) <= columns.count;
        switch (fits) {
          case true:
            high = middle;
          case false:
            low = middle;
        }
      }
      low = high;
    }
    var column = 0;
    var columnTop = top;
    var height = 0.0;
    for (var index = 0; index < items.length; index++) {
      final opensColumn =
          index > 0 &&
          column < columns.count - 1 &&
          bottoms[index] - columnTop > low + 0.01;
      if (opensColumn) {
        column++;
        columnTop = tops[index];
      }
      final dx = column * (columns.width + columns.gap);
      final dy = top - columnTop;
      height = math.max(height, bottoms[index] - columnTop);
      if (dx == 0 && dy == 0) continue;
      final item = items[index];
      if (item >= 0) {
        engine.setPosition(item, engine.x(item) + dx, engine.y(item) + dy);
        continue;
      }
      final run = runs?[-1 - item];
      if (run == null) continue;
      run
        ..x += dx
        ..y += dy;
      engine.inline.placeRun(run);
    }
    return height;
  }

  /// How many columns of [height] the pieces need, each column starting at
  /// the top of its first piece.
  static int _columnsFor(
    List<double> tops,
    List<double> bottoms,
    double top,
    double height,
  ) {
    var count = 1;
    var columnTop = top;
    for (var index = 0; index < tops.length; index++) {
      if (index > 0 && bottoms[index] - columnTop > height + 0.01) {
        count++;
        columnTop = tops[index];
      }
    }
    return count;
  }
}
