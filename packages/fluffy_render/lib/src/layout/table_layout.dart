import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

final class _Cell {
  _Cell(this.node, this.column, this.span);

  final int node;
  final int column;
  final int span;
  double minimum = 0;
  double maximum = 0;
}

final class _Row {
  _Row(this.node);

  final int node;
  final List<_Cell> cells = [];
  double height = 0;
}

/// A simplified automatic table layout: columns sized from the cells'
/// min-content and max-content widths, `colspan` honoured, `rowspan` ignored.
final class TableLayouter {
  TableLayouter(this.engine);

  final LayoutEngine engine;

  List<_Row> _rows(int table, List<int> captions, List<int> others) {
    final rows = <_Row>[];
    for (final child in engine.flowChildren(table)) {
      final kind = engine.classify(child);
      if (kind == FlowKind.skip || kind == FlowKind.outOfFlow) continue;
      if (!engine.arena.isElement(child)) continue;
      final display = engine.style(child).display;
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
    return rows;
  }

  _Row _buildRow(int node) {
    final row = _Row(node);
    var column = 0;
    for (final child in engine.flowChildren(node)) {
      final kind = engine.classify(child);
      if (kind == FlowKind.skip || kind == FlowKind.outOfFlow) continue;
      if (!engine.arena.isElement(child)) continue;
      final spanText = engine.arena.attribute(
        child,
        engine.arena.atoms.intern('colspan'),
      );
      final span = (int.tryParse(spanText ?? '') ?? 1).clamp(1, 1000);
      row.cells.add(_Cell(child, column, span));
      column += span;
    }
    return row;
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
      for (final row in rows) row.node,
      ...others,
    ];
    switch (paint.isEmpty) {
      case true:
        engine.store.paintItems.remove(node);
      case false:
        engine.store.paintItems[node] = paint;
    }
    final available = contentWidth - spacing * (columns.length + 1);
    final widths = _distribute(columns, available);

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
    for (final row in rows) {
      _layoutRow(row, widths, spacing, contentWidth, metrics, cursor);
      cursor += row.height + spacing;
    }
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

  List<double> _distribute(List<(double, double)> columns, double available) {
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

  void _layoutRow(
    _Row row,
    List<double> widths,
    double spacing,
    double contentWidth,
    BoxMetrics tableMetrics,
    double top,
  ) {
    var rowHeight = 0.0;
    final cellWidths = <double>[];
    for (final cell in row.cells) {
      var width = spacing * (cell.span - 1);
      for (var index = cell.column; index < cell.column + cell.span; index++) {
        width += widths[index];
      }
      cellWidths.add(width);
      engine.block.layout(cell.node, width, forcedWidth: width, bfcRoot: true);
      rowHeight = math.max(rowHeight, engine.height(cell.node));
    }
    for (var index = 0; index < row.cells.length; index++) {
      final cell = row.cells[index];
      if ((engine.height(cell.node) - rowHeight).abs() > 0.001) {
        engine.block.layout(
          cell.node,
          cellWidths[index],
          forcedWidth: cellWidths[index],
          forcedHeight: rowHeight,
          bfcRoot: true,
        );
      }
      var left = spacing;
      for (var column = 0; column < cell.column; column++) {
        left += widths[column] + spacing;
      }
      engine.setPosition(cell.node, left, 0);
    }
    row.height = rowHeight;
    final rowWidth = contentWidth;
    engine.setSize(row.node, rowWidth, rowHeight);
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
    store.overflowBottom[row.node] = rowHeight;
    store.paintItems[row.node] = [for (final cell in row.cells) cell.node];
    engine.arena.dirtyFlags[row.node] &= ~DirtyFlags.layout;
  }
}
