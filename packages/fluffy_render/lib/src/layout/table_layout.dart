import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

final class _Cell {
  _Cell(this.node, this.span, this.rowSpan);

  final int node;
  final int span;
  final int rowSpan;
  int column = 0;
  double minimum = 0;
  double maximum = 0;
  double natural = 0;
  double width = 0;

  /// Estimated rather than laid out: its row starts below what layout
  /// reaches.
  bool estimated = false;
}

final class _Row {
  _Row(this.node);

  final int node;
  final List<_Cell> cells = [];
  double height = 0;
  bool estimated = false;
}

/// A simplified automatic table layout: columns sized from the cells'
/// min-content and max-content widths, `colspan` honoured, `rowspan` ignored.
final class TableLayouter {
  TableLayouter(this.engine);

  final LayoutEngine engine;

  List<_Row> _rows(int table, List<int> captions, List<int> others) {
    final rows = <_Row>[];
    final pending = <int>[];
    void flushCells() {
      if (pending.isEmpty) return;
      rows.add(_anonymousRow(List<int>.of(pending)));
      pending.clear();
    }

    for (final child in engine.flowChildren(table)) {
      final kind = engine.classify(child);
      if (kind == FlowKind.skip || kind == FlowKind.outOfFlow) continue;
      if (!engine.arena.isElement(child)) continue;
      final display = engine.style(child).display;
      if (display == Kw.tableCell) {
        pending.add(child);
        continue;
      }
      flushCells();
      if (display == Kw.tableRow) {
        rows.add(_buildRow(child));
        continue;
      }
      final isCaption =
          engine.arena.atoms.resolve(engine.arena.tagAtom[child]) == 'caption';
      if (isCaption) {
        captions.add(child);
        continue;
      }
      others.add(child);
    }
    flushCells();
    _assignColumns(rows);
    return rows;
  }

  /// A row made of cells that sit straight in the table with no row element,
  /// as CSS does for them.
  _Row _anonymousRow(List<int> cells) {
    final row = _Row(DocumentArena.noNode);
    for (final child in cells) {
      row.cells.add(_cellOf(child));
    }
    return row;
  }

  /// Gives every cell its first free column, skipping the columns held by
  /// cells that reach down from rows above through `rowspan`.
  void _assignColumns(List<_Row> rows) {
    final held = <int, Set<int>>{};
    for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      final taken = held[rowIndex] ?? <int>{};
      var column = 0;
      for (final cell in rows[rowIndex].cells) {
        while (taken.contains(column)) {
          column++;
        }
        cell.column = column;
        if (cell.rowSpan > 1) {
          for (var below = 1; below < cell.rowSpan; below++) {
            final reach = held.putIfAbsent(rowIndex + below, () => <int>{});
            for (var span = 0; span < cell.span; span++) {
              reach.add(column + span);
            }
          }
        }
        column += cell.span;
      }
    }
  }

  _Row _buildRow(int node) {
    final row = _Row(node);
    for (final child in engine.flowChildren(node)) {
      final kind = engine.classify(child);
      if (kind == FlowKind.skip || kind == FlowKind.outOfFlow) continue;
      if (!engine.arena.isElement(child)) continue;
      row.cells.add(_cellOf(child));
    }
    return row;
  }

  _Cell _cellOf(int child) {
    final spanText = engine.arena.attribute(
      child,
      engine.arena.atoms.intern('colspan'),
    );
    final span = (int.tryParse(spanText ?? '') ?? 1).clamp(1, 1000);
    final rowSpanText = engine.arena.attribute(
      child,
      engine.arena.atoms.intern('rowspan'),
    );
    final rowSpan = (int.tryParse(rowSpanText ?? '') ?? 1).clamp(1, 1000);
    return _Cell(child, span, rowSpan);
  }

  double _spacing(ComputedStyle style) {
    if (style.keywordOf(Prop.borderCollapse) == Kw.collapse) return 0;
    return style.pxOf(Prop.borderSpacing);
  }

  /// Min-content and max-content widths of the table [node].
  (double, double) intrinsic(int node) {
    final captions = <int>[];
    final others = <int>[];
    final rows = _rows(node, captions, others);
    final spacing = _spacing(engine.style(node));
    final columns = _measureColumns(rows);
    var minimum = 0.0;
    var maximum = 0.0;
    for (final column in columns) {
      minimum += column.$1;
      maximum += column.$2;
    }
    final gaps = spacing * (columns.length + 1);
    var captionMin = 0.0;
    var captionMax = 0.0;
    for (final caption in [...captions, ...others]) {
      captionMin = math.max(captionMin, engine.intrinsic.minContent(caption));
      captionMax = math.max(captionMax, engine.intrinsic.maxContent(caption));
    }
    return (
      math.max(minimum + gaps, captionMin),
      math.max(maximum + gaps, captionMax),
    );
  }

  List<(double, double)> _measureColumns(List<_Row> rows) {
    var count = 0;
    for (final row in rows) {
      for (final cell in row.cells) {
        count = math.max(count, cell.column + cell.span);
      }
    }
    final minimum = List<double>.filled(count, 0);
    final maximum = List<double>.filled(count, 0);
    for (final row in rows) {
      for (final cell in row.cells) {
        cell.minimum = engine.intrinsic.minContent(cell.node);
        cell.maximum = engine.intrinsic.maxContent(cell.node);
        if (cell.span != 1) continue;
        minimum[cell.column] = math.max(minimum[cell.column], cell.minimum);
        maximum[cell.column] = math.max(maximum[cell.column], cell.maximum);
      }
    }
    for (final row in rows) {
      for (final cell in row.cells) {
        if (cell.span == 1) continue;
        var haveMin = 0.0;
        var haveMax = 0.0;
        for (
          var index = cell.column;
          index < cell.column + cell.span;
          index++
        ) {
          haveMin += minimum[index];
          haveMax += maximum[index];
        }
        final extraMin = math.max(0.0, cell.minimum - haveMin) / cell.span;
        final extraMax = math.max(0.0, cell.maximum - haveMax) / cell.span;
        for (
          var index = cell.column;
          index < cell.column + cell.span;
          index++
        ) {
          minimum[index] += extraMin;
          maximum[index] += extraMax;
        }
      }
    }
    return [
      for (var i = 0; i < count; i++)
        (minimum[i], math.max(maximum[i], minimum[i])),
    ];
  }

  /// Lays out the table [node] inside [contentWidth] and returns its content
  /// height.
  double layout(
    int node,
    double contentWidth,
    double? definiteHeight,
    BoxMetrics metrics,
  ) {
    final style = engine.style(node);
    final spacing = _spacing(style);
    final captions = <int>[];
    final others = <int>[];
    final rows = _rows(node, captions, others);
    final columns = _measureColumns(rows);
    final paint = <int>[
      ...captions,
      for (final row in rows)
        if (row.node != DocumentArena.noNode)
          row.node
        else
          for (final cell in row.cells) cell.node,
      ...others,
    ];
    switch (paint.isEmpty) {
      case true:
        engine.store.paintItems.remove(node);
      case false:
        engine.store.paintItems[node] = paint;
    }
    final available = contentWidth - spacing * (columns.length + 1);
    final widths = _distribute(
      columns,
      available,
      _percents(rows, columns.length),
    );

    var cursor = 0.0;
    for (final caption in captions) {
      engine.block.layout(caption, contentWidth, bfcRoot: true);
      engine.setPosition(
        caption,
        metrics.contentLeft + engine.store.marginLeft[caption],
        metrics.contentTop + cursor + engine.store.marginTop[caption],
      );
      cursor +=
          engine.store.marginTop[caption] +
          engine.height(caption) +
          engine.store.marginBottom[caption];
    }
    cursor += spacing;
    cursor = _layoutRows(
      node,
      rows,
      widths,
      spacing,
      contentWidth,
      metrics,
      cursor,
    );
    for (final other in others) {
      engine.block.layout(other, contentWidth, bfcRoot: true);
      engine.setPosition(
        other,
        metrics.contentLeft,
        metrics.contentTop + cursor,
      );
      cursor += engine.height(other);
    }
    if (rows.isEmpty) cursor -= spacing;
    return math.max(0.0, cursor);
  }

  /// The percentage width each column asks for through its cells, or 0.
  List<double> _percents(List<_Row> rows, int count) {
    final percents = List<double>.filled(count, 0);
    for (final row in rows) {
      for (final cell in row.cells) {
        if (cell.span != 1) continue;
        final style = engine.style(cell.node);
        if (style.kindOf(Prop.width) != ValueKind.length) continue;
        final percent = style.percentOf(Prop.width);
        if (percent <= 0) continue;
        percents[cell.column] = math.max(percents[cell.column], percent);
      }
    }
    return percents;
  }

  List<double> _distribute(
    List<(double, double)> columns,
    double available,
    List<double> percents,
  ) {
    final asked = percents.fold(0.0, (sum, value) => sum + value);
    if (asked > 0 && columns.isNotEmpty) {
      final scale = switch (asked > 100) {
        true => 100 / asked,
        false => 1.0,
      };
      final fixed = <int, double>{};
      var used = 0.0;
      for (var index = 0; index < columns.length; index++) {
        if (percents[index] <= 0) continue;
        final width = math.max(
          columns[index].$1,
          available * percents[index] * scale / 100,
        );
        fixed[index] = width;
        used += width;
      }
      final rest = <(double, double)>[
        for (var index = 0; index < columns.length; index++)
          if (!fixed.containsKey(index)) columns[index],
      ];
      // Percentages that ask for more than the table holds, once a column
      // has grown to its content, give way down to their own content.
      final restMinimum = rest.fold(0.0, (sum, column) => sum + column.$1);
      final excess = used - math.max(0.0, available - restMinimum);
      var slack = 0.0;
      for (final MapEntry(key: index, value: width) in fixed.entries) {
        slack += width - columns[index].$1;
      }
      if (excess > 0 && slack > 0) {
        final share = math.min(1.0, excess / slack);
        for (final index in fixed.keys.toList()) {
          final width = fixed[index] ?? 0;
          final given = (width - columns[index].$1) * share;
          fixed[index] = width - given;
          used -= given;
        }
      }
      final shared = _distribute(
        rest,
        math.max(0.0, available - used),
        const [],
      );
      var next = 0;
      return [
        for (var index = 0; index < columns.length; index++)
          switch (fixed[index]) {
            final width? => width,
            null => shared[next++],
          },
      ];
    }
    var sumMin = 0.0;
    var sumMax = 0.0;
    for (final column in columns) {
      sumMin += column.$1;
      sumMax += column.$2;
    }
    if (columns.isEmpty) return const [];
    if (available >= sumMax) {
      final extra = switch (sumMax == 0) {
        true => 0.0,
        false => available - sumMax,
      };
      return [
        for (final column in columns)
          column.$2 +
              switch (sumMax == 0) {
                true => available / columns.length,
                false => extra * column.$2 / sumMax,
              },
      ];
    }
    if (available <= sumMin || sumMax == sumMin) {
      return [for (final column in columns) column.$1];
    }
    final ratio = (available - sumMin) / (sumMax - sumMin);
    return [
      for (final column in columns) column.$1 + (column.$2 - column.$1) * ratio,
    ];
  }

  double _cellWidth(_Cell cell, List<double> widths, double spacing) {
    var width = spacing * (cell.span - 1);
    for (var index = cell.column; index < cell.column + cell.span; index++) {
      width += widths[index];
    }
    return width;
  }

  /// Sizes every row, then places the cells. Rows first take the height of
  /// their tallest single-row cell and any `height` of their own; cells that
  /// span rows then grow the last row they cover when they need more room.
  /// Returns where the next content starts.
  double _layoutRows(
    int table,
    List<_Row> rows,
    List<double> widths,
    double spacing,
    double contentWidth,
    BoxMetrics tableMetrics,
    double top,
  ) {
    // Rows stack down the page, so those that start below what layout
    // reaches are estimated. Cells that span rows only ever grow the rows
    // below them, so the tops worked out here are never below the real ones.
    final deferral = engine.deferral;
    deferral.setFlowLike(table, value: true);
    final flowY = deferral.flowY;
    var rowTop = flowY + tableMetrics.contentTop + top;
    for (final row in rows) {
      var height = 0.0;
      final estimates = deferral.mayEstimateAt(rowTop);
      var estimatedAll = row.cells.isNotEmpty;
      for (final cell in row.cells) {
        cell.width = _cellWidth(cell, widths, spacing);
        cell.estimated =
            estimates &&
            deferral.estimate(
              cell.node,
              engine.style(cell.node),
              cell.width,
              cell.width,
            );
        if (!cell.estimated) {
          estimatedAll = false;
          deferral.flowY = rowTop;
          engine.block.layout(
            cell.node,
            cell.width,
            forcedWidth: cell.width,
            bfcRoot: true,
          );
        }
        cell.natural = engine.height(cell.node);
        if (cell.rowSpan == 1) height = math.max(height, cell.natural);
      }
      row.estimated = estimatedAll;
      if (row.node != DocumentArena.noNode) {
        final style = engine.style(row.node);
        if (style.kindOf(Prop.height) == ValueKind.length &&
            style.percentOf(Prop.height) == 0) {
          height = math.max(height, style.pxOf(Prop.height));
        }
      }
      row.height = height;
      rowTop += height + spacing;
    }
    deferral.flowY = flowY;
    for (var index = 0; index < rows.length; index++) {
      for (final cell in rows[index].cells) {
        if (cell.rowSpan == 1) continue;
        final last = math.min(rows.length - 1, index + cell.rowSpan - 1);
        var total = spacing * (last - index);
        for (var row = index; row <= last; row++) {
          total += rows[row].height;
        }
        if (cell.natural <= total) continue;
        _shareSpan(rows, index, last, cell.natural - total);
      }
    }
    var cursor = top;
    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      _placeRow(
        rows,
        index,
        widths,
        spacing,
        contentWidth,
        tableMetrics,
        cursor,
      );
      cursor += row.height + spacing;
    }
    return cursor;
  }

  /// Gives rows [first] to [last] the [extra] height a cell spanning them
  /// needs, as Chrome does: in proportion to their heights, leaving rows of
  /// a set height alone, or to the last row when none has any height yet.
  void _shareSpan(List<_Row> rows, int first, int last, double extra) {
    var weight = 0.0;
    for (var index = first; index <= last; index++) {
      if (_hasSetHeight(rows[index])) continue;
      weight += rows[index].height;
    }
    if (weight <= 0) {
      rows[last].height += extra;
      return;
    }
    for (var index = first; index <= last; index++) {
      final row = rows[index];
      if (_hasSetHeight(row)) continue;
      row.height += extra * row.height / weight;
    }
  }

  bool _hasSetHeight(_Row row) {
    if (row.node == DocumentArena.noNode) return false;
    final style = engine.style(row.node);
    return style.kindOf(Prop.height) == ValueKind.length &&
        style.percentOf(Prop.height) == 0;
  }

  void _placeRow(
    List<_Row> rows,
    int index,
    List<double> widths,
    double spacing,
    double contentWidth,
    BoxMetrics tableMetrics,
    double top,
  ) {
    final row = rows[index];
    var reach = row.height;
    for (final cell in row.cells) {
      final last = math.min(rows.length - 1, index + cell.rowSpan - 1);
      var height = row.height;
      for (var below = index + 1; below <= last; below++) {
        height += spacing + rows[below].height;
      }
      final resizes = (cell.natural - height).abs() > 0.001;
      if (resizes && cell.estimated) {
        engine.deferral.resizeEstimate(cell.node, height);
      }
      if (resizes && !cell.estimated) {
        engine.block.layout(
          cell.node,
          cell.width,
          forcedWidth: cell.width,
          forcedHeight: height,
          bfcRoot: true,
        );
        final free = height - cell.natural;
        final shift = switch (engine
            .style(cell.node)
            .keywordOf(
              Prop.verticalAlign,
            )) {
          Kw.middle => free / 2,
          Kw.bottom => free,
          _ => 0.0,
        };
        if (shift > 0) engine.shiftContent(cell.node, shift);
      }
      var left = spacing;
      for (var column = 0; column < cell.column; column++) {
        left += widths[column] + spacing;
      }
      switch (row.node == DocumentArena.noNode) {
        case true:
          // Cells without a row element sit straight in the table box.
          engine.setPosition(
            cell.node,
            tableMetrics.contentLeft + left,
            tableMetrics.contentTop + top,
          );
        case false:
          engine.setPosition(cell.node, left, 0);
      }
      reach = math.max(reach, height);
    }
    if (row.node == DocumentArena.noNode) return;
    engine.deferral.markRow(row.node, estimated: row.estimated);
    final rowWidth = contentWidth;
    engine.setSize(row.node, rowWidth, row.height);
    engine.setPosition(
      row.node,
      tableMetrics.contentLeft,
      tableMetrics.contentTop + top,
    );
    final store = engine.store;
    store.marginTop[row.node] = 0;
    store.marginBottom[row.node] = 0;
    store.marginLeft[row.node] = 0;
    store.marginRight[row.node] = 0;
    store.offsetX[row.node] = 0;
    store.offsetY[row.node] = 0;
    store.overflowRight[row.node] = rowWidth;
    store.overflowBottom[row.node] = reach;
    store.paintItems[row.node] = [for (final cell in row.cells) cell.node];
    engine.arena.dirtyFlags[row.node] &= ~DirtyFlags.layout;
  }
}
