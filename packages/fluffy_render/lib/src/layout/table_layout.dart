import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/collapsed_borders.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';

final class _Cell {
  _Cell(this.node, this.span, this.rowSpan) : run = const [];

  /// The anonymous cell CSS wraps around [run], boxes in a row with cells
  /// that are no cells themselves.
  _Cell.anonymous(this.run) : node = run.first, span = 1, rowSpan = 1;

  final int node;

  /// The boxes of an anonymous cell, empty for a cell of its own.
  final List<int> run;

  /// Where each box of [run] stands in the anonymous cell.
  final List<(double, double)> offsets = [];

  /// The baseline of an anonymous cell, from its top.
  double runBaseline = 0;
  final int span;
  final int rowSpan;
  int column = 0;
  double minimum = 0;
  double maximum = 0;
  double natural = 0;
  double width = 0;

  /// The width the cell is laid out at: [width], or wider when it spans a
  /// collapsed column, as wide as it would be with nothing collapsed.
  double layoutWidth = 0;

  /// Whether every column the cell spans is collapsed: Chrome does not
  /// paint it.
  bool hidden = false;

  /// Estimated rather than laid out: its row starts below what layout
  /// reaches.
  bool estimated = false;
}

final class _Row {
  _Row(this.node);

  final int node;
  final List<_Cell> cells = [];
  double height = 0;

  /// Where the cells aligned on the baseline line up, from the row's top.
  double baseline = 0;
  bool estimated = false;

  /// Whether the row stands in its table's header or footer group, which a
  /// set table height does not stretch while the table has a body row.
  bool inEdgeGroup = false;

  /// Whether the row is set to `visibility: collapse`: 0 tall, with no
  /// spacing of its own, as Chrome lays it out.
  bool collapsed = false;
}

enum _ColumnKind { percent, fixed, auto }

/// What the cells of one column ask of it.
final class _Column {
  double minimum = 0;
  double maximum = 0;
  double percent = 0;

  /// What a fixed table adds to the column's percentage: the padding and
  /// border of the cell that gives it, whose width is its content box.
  double percentExtra = 0;

  /// Whether a cell of the column has a fixed `width`: the column's maximum
  /// is then that width, whatever the content of its other cells.
  bool fixed = false;

  /// Whether a `col` or `colgroup` sets the column to `visibility:
  /// collapse`: it asks for nothing and stands 0 wide with no spacing.
  bool collapsed = false;

  /// The max-content width a collapsed column asked for before it was
  /// dropped, which its cells are laid out at.
  double hidden = 0;

  _ColumnKind get kind => switch ((percent > 0, fixed)) {
    (true, _) => _ColumnKind.percent,
    (false, true) => _ColumnKind.fixed,
    (false, false) => _ColumnKind.auto,
  };

  /// Takes in a cell of [minimum] and [maximum] width.
  void encompass(
    double minimum,
    double maximum, {
    required bool fixed,
    required double percent,
  }) {
    this.minimum = math.max(this.minimum, minimum);
    switch ((this.fixed, fixed)) {
      case (true, false):
        break;
      case (false, true):
        this.maximum = maximum;
        this.fixed = true;
      case _:
        this.maximum = math.max(this.maximum, maximum);
    }
    this.maximum = math.max(this.maximum, this.minimum);
    this.percent = math.max(this.percent, percent);
  }
}

/// A simplified automatic table layout: columns sized from the cells'
/// min-content and max-content widths, `colspan` honoured, `rowspan` ignored.
final class TableLayouter {
  TableLayouter(this.engine);

  final LayoutEngine engine;

  List<_Row> _rows(int table, List<int> captions, List<int> others) {
    final children = [
      for (final child in engine.flowChildren(table))
        if (engine.arena.isElement(child) &&
            switch (engine.classify(child)) {
              FlowKind.skip || FlowKind.outOfFlow => false,
              _ => true,
            })
          child,
    ];
    final (header, footer) = _edgeGroups(table, children);
    final rows = _rowsOf(
      _inGroupOrder(children, header, footer),
      captions,
      others,
    );
    if (header == DocumentArena.noNode && footer == DocumentArena.noNode) {
      return rows;
    }
    final parents = engine.arena.parentIdx;
    for (final row in rows) {
      if (row.node == DocumentArena.noNode) continue;
      final group = parents[row.node];
      row.inEdgeGroup = group == header || group == footer;
    }
    return rows;
  }

  /// The first header group and the first footer group of [table], whose
  /// boxes are [children], each [DocumentArena.noNode] when it has none: a
  /// later header or footer group is a body, as in Chrome. Row groups lay
  /// out as `contents`, so their rows stand among [children] and their
  /// group is their parent.
  (int, int) _edgeGroups(int table, List<int> children) {
    final arena = engine.arena;
    var header = DocumentArena.noNode;
    var footer = DocumentArena.noNode;
    for (final child in children) {
      final group = arena.parentIdx[child];
      if (group == table || group < 0) continue;
      switch (engine.style(group).specifiedDisplay) {
        case Kw.tableHeaderGroup when header == DocumentArena.noNode:
          header = group;
        case Kw.tableFooterGroup when footer == DocumentArena.noNode:
          footer = group;
        case _:
          break;
      }
    }
    return (header, footer);
  }

  /// [children], the boxes of a table, with those of its [header] group
  /// first and those of its [footer] group last, as Chrome orders the rows.
  List<int> _inGroupOrder(List<int> children, int header, int footer) {
    final arena = engine.arena;
    if (header == DocumentArena.noNode && footer == DocumentArena.noNode) {
      return children;
    }
    return [
      for (final child in children)
        if (arena.parentIdx[child] == header) child,
      for (final child in children)
        if (arena.parentIdx[child] != header &&
            arena.parentIdx[child] != footer)
          child,
      for (final child in children)
        if (arena.parentIdx[child] == footer) child,
    ];
  }

  /// The rows [children], the boxes of a table, make: rows, and cells
  /// straight in the table in anonymous rows.
  List<_Row> _rowsOf(
    List<int> children,
    List<int> captions,
    List<int> others,
  ) {
    final rows = <_Row>[];
    final pending = <int>[];
    void flushCells() {
      if (pending.isEmpty) return;
      rows.add(_anonymousRow(List<int>.of(pending)));
      pending.clear();
    }

    final mixesCells = children.any(_isTablePart);
    for (var index = 0; index < children.length; index++) {
      final child = children[index];
      final display = engine.style(child).display;
      if (display == Kw.tableCell) {
        pending.add(child);
        continue;
      }
      // A box between cells is wrapped in a cell of its own, as CSS does;
      // several in a row stay blocks under the rows, which looks the same
      // as the one cell CSS would wrap them in.
      final wrapsAsCell =
          mixesCells &&
          _mayWrapAsCell(child) &&
          (index == 0 || !_mayWrapAsCell(children[index - 1])) &&
          (index == children.length - 1 ||
              !_mayWrapAsCell(children[index + 1]));
      if (wrapsAsCell) {
        pending.add(child);
        continue;
      }
      flushCells();
      if (display == Kw.tableRow) {
        rows.add(_buildRow(child));
        continue;
      }
      if (_isCaption(child)) {
        captions.add(child);
        continue;
      }
      others.add(child);
    }
    flushCells();
    _assignColumns(rows);
    return rows;
  }

  /// Whether the table [table] holds a row, a cell or a caption: one that
  /// holds none is a single anonymous cell around what it holds, laid out
  /// as a block of its own, its text included.
  bool holdsParts(int table) {
    final arena = engine.arena;
    for (final child in engine.flowChildren(table)) {
      if (!arena.isElement(child)) continue;
      if (_isTablePart(child) || _isCaption(child)) {
        return true;
      }
    }
    return false;
  }

  /// Whether [node] is a caption of the table it stands in: a `<caption>`,
  /// or a box whose `display` is `table-caption`.
  bool _isCaption(int node) =>
      engine.arena.tagAtom[node] == Atoms.caption ||
      engine.style(node).numberOf(Prop.tableCaption) == 1;

  bool _isTablePart(int node) {
    final style = engine.style(node);
    return switch (style.display) {
      Kw.tableCell ||
      Kw.tableRow => engine.measureReplaced(node, style) == null,
      _ => false,
    };
  }

  /// Whether [node], a box straight in a table, takes the place of a cell
  /// when it stands between cells: not a row, cell, caption, column or a
  /// form the parser left in the table.
  bool _mayWrapAsCell(int node) {
    if (_isTablePart(node) || _isCaption(node)) return false;
    return switch (engine.arena.tagAtom[node]) {
      Atoms.caption || Atoms.form || Atoms.col || Atoms.colgroup => false,
      _ => true,
    };
  }

  /// A row made of cells that sit straight in the table with no row element,
  /// as CSS does for them.
  _Row _anonymousRow(List<int> cells) {
    final row = _Row(DocumentArena.noNode);
    for (final child in cells) {
      final isCell = engine.style(child).display == Kw.tableCell;
      row.cells.add(switch (isCell) {
        true => _cellOf(child),
        false => _Cell.anonymous([child]),
      });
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
    final row = _Row(
      node,
    )..collapsed = engine.style(node).keywordOf(Prop.visibility) == Kw.collapse;
    final children = [
      for (final child in engine.flowChildren(node))
        if (engine.arena.isElement(child) &&
            switch (engine.classify(child)) {
              FlowKind.skip || FlowKind.outOfFlow => false,
              _ => true,
            })
          child,
    ];
    final holdsCell = children.any(
      (child) =>
          _isTablePart(child) && engine.style(child).display == Kw.tableCell,
    );
    // What a row holds that is not a cell stands in an anonymous cell, as
    // CSS wraps it: a row of no cell is that one cell, which takes the
    // row's box, so the row lays out what it holds as a cell would.
    if (!holdsCell) {
      if (_holdsContent(node)) row.cells.add(_Cell(node, 1, 1));
      return row;
    }
    // Boxes in a row that are no cells stand in one anonymous cell for each
    // run of them, as CSS 2 wraps them.
    final run = <int>[];
    void flushRun() {
      if (run.isEmpty) return;
      row.cells.add(_Cell.anonymous(List<int>.of(run)));
      run.clear();
    }

    for (final child in children) {
      final isCell =
          _isTablePart(child) && engine.style(child).display == Kw.tableCell;
      if (!isCell) {
        run.add(child);
        continue;
      }
      flushRun();
      row.cells.add(_cellOf(child));
    }
    flushRun();
    return row;
  }

  /// Lays out the boxes of the anonymous cell [cell] down its width: blocks
  /// one under the other, their margins collapsed between them, and inline
  /// boxes side by side in lines. Returns its height.
  double _layoutRun(_Cell cell) {
    final store = engine.store;
    cell.offsets.clear();
    var cursor = 0.0;
    var margin = 0.0;
    var lineLeft = 0.0;
    var lineHeight = 0.0;
    double? baseline;
    void endLine() {
      if (lineLeft == 0 && lineHeight == 0) return;
      cursor += lineHeight;
      lineLeft = 0;
      lineHeight = 0;
    }

    for (final member in cell.run) {
      final isInline = engine.classify(member) == FlowKind.inline;
      if (isInline) {
        engine.block.layout(member, cell.width, shrinkToFit: true);
        if (lineLeft == 0 && lineHeight == 0) {
          cursor += margin;
          margin = 0;
        }
        final left = lineLeft + store.marginLeft[member];
        final top = cursor + store.marginTop[member];
        cell.offsets.add((left, top));
        final memberBaseline = store.baseline[member];
        if (baseline == null && !memberBaseline.isNaN) {
          baseline = top + memberBaseline;
        }
        lineLeft = left + engine.width(member) + store.marginRight[member];
        lineHeight = math.max(
          lineHeight,
          store.marginTop[member] +
              engine.height(member) +
              store.marginBottom[member],
        );
        continue;
      }
      endLine();
      engine.block.layout(member, cell.width, bfcRoot: true);
      cursor += math.max(margin, store.marginTop[member]);
      cell.offsets.add((store.marginLeft[member], cursor));
      final memberBaseline = store.baseline[member];
      if (baseline == null && !memberBaseline.isNaN) {
        baseline = cursor + memberBaseline;
      }
      cursor += engine.height(member);
      margin = store.marginBottom[member];
    }
    endLine();
    // The cell holds the margin below its last block.
    cursor += margin;
    // A cell with no line has its baseline at the bottom of its content.
    cell.runBaseline = baseline ?? cursor;
    return cursor;
  }

  /// Whether the row [node] holds a box or text to lay out.
  bool _holdsContent(int node) {
    for (final child in engine.flowChildren(node)) {
      if (engine.classify(child) == FlowKind.skip) continue;
      if (engine.isCollapsibleBlank(child)) continue;
      return true;
    }
    return false;
  }

  /// Whether [node], a box in block flow, is a row or a cell with no table
  /// around it, which CSS wraps in an anonymous table.
  bool isLoosePart(int node) =>
      engine.arena.isElement(node) &&
      engine.classify(node) == FlowKind.block &&
      _isTablePart(node);

  /// The border spacing of the anonymous table around [rows] in [parent],
  /// which it inherits.
  double _looseSpacing(int parent, List<_Row> rows) {
    final hasCells = rows.any((row) => row.cells.isNotEmpty);
    if (!hasCells) return 0;
    return _spacing(engine.style(parent));
  }

  /// The columns of the anonymous table around [parts] in [parent], with
  /// its rows and border spacing.
  (List<_Row>, List<_Column>, double) _looseTable(int parent, List<int> parts) {
    final rows = _rowsOf(parts, <int>[], <int>[]);
    final spacing = _looseSpacing(parent, rows);
    final columns = _measureColumns(
      rows,
      spacing,
      fixedLayout: false,
      table: parent,
    );
    return (rows, columns, spacing);
  }

  static (double, double) _columnSums(List<_Column> columns, double spacing) {
    final gaps = spacing * _gapsAcross(columns);
    var minimum = gaps;
    var maximum = gaps;
    for (final column in columns) {
      minimum += column.minimum;
      maximum += column.maximum;
    }
    return (minimum, maximum);
  }

  /// Min-content and max-content widths of the anonymous table CSS wraps
  /// around [parts], rows and cells in the block flow of [parent].
  (double, double) looseIntrinsic(int parent, List<int> parts) {
    final (_, columns, spacing) = _looseTable(parent, parts);
    return _columnSums(columns, spacing);
  }

  /// Lays out [parts], rows and cells in the block flow of [parent] with no
  /// table around them, as the anonymous table CSS wraps them in: as wide
  /// as its columns ask within [available], its boxes placed from [left]
  /// and [top] in [parent]. Returns its height.
  /// The least width the anonymous table around the loose [parts] of
  /// [parent] needs.
  double looseMinWidth(int parent, List<int> parts) {
    final (_, columns, spacing) = _looseTable(parent, parts);
    return _columnSums(columns, spacing).$1;
  }

  double layoutLoose(
    int parent,
    List<int> parts,
    double available,
    double left,
    double top,
  ) {
    final (rows, columns, spacing) = _looseTable(parent, parts);
    final (minimum, maximum) = _columnSums(columns, spacing);
    final width = math.max(minimum, math.min(maximum, available));
    final widths = _distribute(
      columns,
      width - spacing * _gapsAcross(columns),
    );
    if (rows.isEmpty) return 0;
    final down = _verticalSpacingOf(engine.style(parent), rows);
    return _layoutRows(
      parent,
      rows,
      columns,
      widths,
      spacing,
      width,
      left,
      top,
      down,
      null,
      down: down,
      anonymous: true,
    );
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

  /// The border spacing between the rows of a table with [rows]: the
  /// second length of `border-spacing`, or its only one, and none when no
  /// row has a cell.
  double _verticalSpacingOf(ComputedStyle style, List<_Row> rows) {
    final hasCells = rows.any((row) => row.cells.isNotEmpty);
    if (!hasCells) return 0;
    if (style.keywordOf(Prop.borderCollapse) == Kw.collapse) return 0;
    if (style.kindOf(Prop.borderSpacingY) == ValueKind.auto) {
      return style.pxOf(Prop.borderSpacing);
    }
    return style.pxOf(Prop.borderSpacingY);
  }

  /// Gives the boxes of the table [table] the borders they draw if its
  /// borders collapse, and takes them back if they do not.
  void prepareCollapse(int table) {
    final written = engine.styles.styleOf(table);
    final collapses = written.keywordOf(Prop.borderCollapse) == Kw.collapse;
    if (!collapses) {
      engine.collapsed.apply(
        table,
        const [],
        const [],
        const [],
        const [],
        0,
        collapses: false,
        rightToLeft: false,
      );
      return;
    }
    final rows = _rows(table, <int>[], <int>[]);
    final cells = <CollapseCell>[];
    var columns = 0;
    for (var index = 0; index < rows.length; index++) {
      for (final cell in rows[index].cells) {
        // An anonymous cell draws no border.
        if (cell.run.isNotEmpty) continue;
        cells.add(
          CollapseCell(cell.node, index, cell.column, cell.span, cell.rowSpan),
        );
        columns = math.max(columns, cell.column + cell.span);
      }
    }
    engine.collapsed.apply(
      table,
      [for (final row in rows) row.node],
      [for (final row in rows) _groupOf(table, row.node)],
      cells,
      _columnBoxes(table),
      columns,
      collapses: true,
      rightToLeft: written.keywordOf(Prop.direction) == Kw.rtl,
    );
  }

  /// The row group [row] stands in, or its table when it has none.
  int _groupOf(int table, int row) {
    if (row == DocumentArena.noNode) return table;
    final parent = engine.arena.parentIdx[row];
    return switch (engine.arena.tagAtom[parent]) {
      Atoms.thead || Atoms.tbody || Atoms.tfoot => parent,
      _ => table,
    };
  }

  /// The `col` and `colgroup` elements of [table] with the columns each
  /// covers: a `colgroup` with `col` children covers theirs, one without
  /// covers its `span`.
  List<CollapseColumn> _columnBoxes(int table) {
    final boxes = <CollapseColumn>[];
    var column = 0;
    int spanOf(int node) {
      final text = engine.arena.attribute(
        node,
        engine.arena.atoms.intern('span'),
      );
      return (int.tryParse(text ?? '') ?? 1).clamp(1, 1000);
    }

    // A `col` that spans several columns is one box for each, as Chrome has
    // it, so its borders stand between them too.
    int addColumns(int node, int first) {
      final span = spanOf(node);
      for (var index = 0; index < span; index++) {
        boxes.add(CollapseColumn(node, first + index, 1, group: false));
      }
      return first + span;
    }

    for (final child in engine.flowChildren(table)) {
      final tag = engine.arena.tagAtom[child];
      if (tag == Atoms.col) {
        column = addColumns(child, column);
        continue;
      }
      if (tag != Atoms.colgroup) continue;
      final start = column;
      for (final inner in engine.flowChildren(child)) {
        if (engine.arena.tagAtom[inner] != Atoms.col) continue;
        column = addColumns(inner, column);
      }
      if (column == start) column += spanOf(child);
      boxes.add(CollapseColumn(child, start, column - start, group: true));
    }
    return boxes;
  }

  /// The style that sets the width of each of the first [count] columns of
  /// [table] that a `col` or `colgroup` gives one: the `col`'s, else the
  /// `colgroup`'s around it, as Chrome takes them; a `colgroup` with no
  /// `col` gives its width to each column it spans.
  List<(int, ComputedStyle)> _columnStyles(int table, int count) {
    bool sized(ComputedStyle style) =>
        style.kindOf(Prop.width) == ValueKind.length;
    final out = <(int, ComputedStyle)>[];
    final boxes = _columnBoxes(table);
    final groups = [
      for (final box in boxes)
        if (box.group) box,
    ];
    for (final box in boxes) {
      if (box.column >= count) continue;
      final style = engine.style(box.node);
      if (!box.group) {
        if (sized(style)) {
          out.add((box.column, style));
          continue;
        }
        for (final group in groups) {
          final inside =
              box.column >= group.column &&
              box.column < group.column + group.span &&
              engine.arena.parentIdx[box.node] == group.node;
          final groupStyle = engine.style(group.node);
          if (inside && sized(groupStyle)) out.add((box.column, groupStyle));
        }
        continue;
      }
      // A colgroup with cols of its own gives its width through them.
      final hasCols = boxes.any(
        (other) =>
            !other.group && engine.arena.parentIdx[other.node] == box.node,
      );
      if (hasCols || !sized(style)) continue;
      for (var column = box.column; column < box.column + box.span; column++) {
        if (column < count) out.add((column, style));
      }
    }
    return out;
  }

  /// Min-content and max-content widths of the table [node].
  (double, double) intrinsic(int node) {
    if (!engine.collapsed.isCurrent(node)) prepareCollapse(node);
    final captions = <int>[];
    final others = <int>[];
    final rows = _rows(node, captions, others);
    final spacing = _spacingOf(engine.style(node), rows);
    // A fixed table whose width is a percentage of a block sized by its
    // content has no width of its own to give: its content sets its least
    // width, and it asks for all the room there is, as in Chrome.
    final fixedPercent =
        _isFixedLayout(node) && engine.style(node).percentOf(Prop.width) > 0;
    final fixedLength = _isFixedLayout(node) && !fixedPercent;
    final columns = _measureColumns(
      rows,
      spacing,
      fixedLayout: fixedLength,
      table: node,
    );
    var minimum = 0.0;
    var maximum = 0.0;
    for (final column in columns) {
      minimum += column.minimum;
      maximum += column.maximum;
    }
    if (!fixedLength && !fixedPercent) {
      maximum = _percentMaximum(columns, maximum);
    }
    final gaps = spacing * _gapsAcross(columns);
    var captionMin = 0.0;
    // A caption stands outside the table's border and padding, and only
    // its min-content width widens the table, as in Chrome: a long caption
    // wraps to the width of the grid.
    final outside = BoxMetrics(engine.style(node), 0, engine.units).extraWidth;
    for (final caption in captions) {
      final margins = BoxMetrics(
        engine.style(caption),
        0,
        engine.units,
      ).marginWidth;
      captionMin = math.max(
        captionMin,
        engine.intrinsic.minContent(caption) + margins - outside,
      );
    }
    var captionMax = captionMin;
    for (final other in others) {
      captionMin = math.max(captionMin, engine.intrinsic.minContent(other));
      captionMax = math.max(captionMax, engine.intrinsic.maxContent(other));
    }
    final least = math.max(minimum + gaps, captionMin);
    if (fixedPercent) return (least, math.max(least, _fixedPercentMax));
    return (least, math.max(maximum + gaps, captionMax));
  }

  /// The max-content width of [columns], [maximum] side by side, wide
  /// enough for each column that asks for a percentage to get that share
  /// of it and the others what is left, as Chrome sizes a table by its
  /// content: percentages that take it all beside other columns ask for
  /// all the room there is.
  static double _percentMaximum(List<_Column> columns, double maximum) {
    var percent = 0.0;
    var others = 0.0;
    var widest = maximum;
    for (final column in columns) {
      if (column.percent <= 0) {
        others += column.maximum;
        continue;
      }
      percent += column.percent;
      widest = math.max(widest, column.maximum * 100 / column.percent);
    }
    if (percent <= 0) return maximum;
    if (percent >= 100) {
      return switch (others > 0) {
        true => _fixedPercentMax,
        false => widest,
      };
    }
    return math.max(widest, others * 100 / (100 - percent));
  }

  /// The least border-box width of the table [node] laid out with
  /// `table-layout: fixed` in a block that gives it its width: what its
  /// fixed columns, the spacing and its own border and padding take,
  /// whatever its cells hold, which overflows the columns as in Chrome;
  /// `null` for a table laid out by its content.
  double? fixedLeast(int node) {
    if (!_isFixedLayout(node)) return null;
    if (!engine.collapsed.isCurrent(node)) prepareCollapse(node);
    final rows = _rows(node, <int>[], <int>[]);
    final spacing = _spacingOf(engine.style(node), rows);
    final columns = _measureColumns(
      rows,
      spacing,
      fixedLayout: true,
      table: node,
    );
    var least = spacing * _gapsAcross(columns);
    for (final column in columns) {
      least += column.minimum;
    }
    return least + BoxMetrics(engine.style(node), 0, engine.units).extraWidth;
  }

  /// The max-content width of a fixed table with a percentage width,
  /// Chrome's largest table width.
  static const double _fixedPercentMax = 1000000;

  List<_Column> _measureColumns(
    List<_Row> rows,
    double spacing, {
    required bool fixedLayout,
    required int table,
  }) {
    var count = 0;
    for (final row in rows) {
      for (final cell in row.cells) {
        count = math.max(count, cell.column + cell.span);
      }
    }
    final columns = [for (var index = 0; index < count; index++) _Column()];
    if (fixedLayout) {
      _fixedColumns(table, rows, columns, spacing);
      _dropCollapsed(table, columns);
      return columns;
    }
    for (final (column, style) in _columnStyles(table, count)) {
      final percent = style.percentOf(Prop.width);
      if (percent > 0) {
        columns[column].percent = percent;
        continue;
      }
      final width = style.pxOf(Prop.width);
      columns[column].encompass(width, width, fixed: true, percent: 0);
    }
    for (final row in rows) {
      for (final cell in row.cells) {
        final fixed = _measureCell(cell);
        if (cell.span != 1) continue;
        columns[cell.column].encompass(
          cell.minimum,
          cell.maximum,
          fixed: fixed,
          percent: _percentOf(cell),
        );
      }
    }
    _limitPercents(columns);
    for (final row in rows) {
      for (final cell in row.cells) {
        if (cell.span == 1) continue;
        _spread(
          columns.sublist(cell.column, cell.column + cell.span),
          cell,
          spacing,
        );
      }
    }
    _dropCollapsed(table, columns);
    return columns;
  }

  /// Marks the [columns] of [table] that a `col`, or a `colgroup` with no
  /// `col` of its own, sets to `visibility: collapse`, measured like the
  /// others, cells spanning them shared over them too: they then ask for
  /// nothing, as Chrome drops them.
  void _dropCollapsed(int table, List<_Column> columns) {
    final boxes = _columnBoxes(table);
    if (boxes.isEmpty) return;
    for (final box in boxes) {
      if (box.column >= columns.length) continue;
      final style = engine.style(box.node);
      if (style.keywordOf(Prop.visibility) != Kw.collapse) continue;
      // The cols of a colgroup inherit its visibility and set their own.
      final hasCols =
          box.group &&
          boxes.any(
            (other) =>
                !other.group && engine.arena.parentIdx[other.node] == box.node,
          );
      if (hasCols) continue;
      final end = math.min(columns.length, box.column + box.span);
      for (var index = box.column; index < end; index++) {
        if (columns[index].collapsed) continue;
        columns[index]
          ..collapsed = true
          ..hidden = columns[index].maximum
          ..minimum = 0
          ..maximum = 0
          ..percent = 0
          ..percentExtra = 0
          ..fixed = false;
      }
    }
  }

  /// How many spacings a table with [columns] takes across: one before
  /// each column that is not collapsed and one after the last.
  static int _gapsAcross(List<_Column> columns) {
    var open = 0;
    for (final column in columns) {
      if (!column.collapsed) open++;
    }
    return math.max(open, math.min(columns.length, 1)) + 1;
  }

  /// Where each of [columns], [widths] wide, starts in the table's content
  /// box: past the spacing at its edge, then [spacing] before each column
  /// that is not collapsed and follows one that is not, as Chrome places
  /// collapsed columns.
  static List<double> _columnLefts(
    List<_Column> columns,
    List<double> widths,
    double spacing,
  ) {
    final lefts = <double>[];
    var at = 0.0;
    var open = false;
    for (var index = 0; index < widths.length; index++) {
      final collapsed = columns[index].collapsed;
      if (index == 0 || (open && !collapsed)) at += spacing;
      lefts.add(at);
      at += widths[index];
      if (!collapsed) open = true;
    }
    return lefts;
  }

  /// The border spacing of a table with [rows]: none when no row has a
  /// cell, as Chrome lays out a table without columns.
  double _spacingOf(ComputedStyle style, List<_Row> rows) {
    final hasCells = rows.any((row) => row.cells.isNotEmpty);
    if (!hasCells) return 0;
    return _spacing(style);
  }

  /// Whether [table] is laid out with `table-layout: fixed`, which holds
  /// only for a table with a width of its own, as in Chrome.
  bool _isFixedLayout(int table) {
    final style = engine.style(table);
    return style.keywordOf(Prop.tableLayout) == Kw.fixed &&
        !style.isAuto(Prop.width);
  }

  /// The columns of a table laid out with `table-layout: fixed`: the widths
  /// its `col` elements and the cells of its first row ask for, whatever
  /// any cell holds, the content of the others ignored; a column with no
  /// width asks for nothing and shares what the table leaves, and
  /// percentages past 100% in all share the width by their sizes.
  void _fixedColumns(
    int table,
    List<_Row> rows,
    List<_Column> columns,
    double spacing,
  ) {
    void setFixed(int column, double width) {
      if (column >= columns.length) return;
      columns[column]
        ..minimum = width
        ..maximum = width
        ..fixed = true;
    }

    final fromColumns = <int>{};
    for (final (column, style) in _columnStyles(table, columns.length)) {
      final percent = style.percentOf(Prop.width);
      fromColumns.add(column);
      if (percent > 0) {
        columns[column]
          ..percent = percent
          ..percentExtra = 0;
        continue;
      }
      setFixed(column, style.pxOf(Prop.width));
    }
    final firstRow = rows.where((row) => row.cells.isNotEmpty).firstOrNull;
    if (firstRow == null) return;
    for (final cell in firstRow.cells) {
      if (cell.run.isNotEmpty) continue;
      final spanned = [
        for (var index = cell.column; index < cell.column + cell.span; index++)
          if (index < columns.length && !fromColumns.contains(index)) index,
      ];
      if (spanned.isEmpty) continue;
      final style = engine.style(cell.node);
      if (style.kindOf(Prop.width) != ValueKind.length) continue;
      final percent = style.percentOf(Prop.width);
      if (percent > 0) {
        final extra = switch (cell.span == 1 && !style.sizesBorderBox) {
          true => BoxMetrics(style, 0, engine.units).extraWidth,
          false => 0.0,
        };
        // The padding and border stay whatever the percentages give up.
        for (final index in spanned) {
          columns[index]
            ..percent = percent / cell.span
            ..percentExtra = extra
            ..minimum = math.max(columns[index].minimum, extra);
        }
        continue;
      }
      final extra = BoxMetrics(style, 0, engine.units).extraWidth;
      final outer = switch (style.sizesBorderBox) {
        true => math.max(style.pxOf(Prop.width), extra),
        false => style.pxOf(Prop.width) + extra,
      };
      final each = math.max(
        0.0,
        (outer - spacing * (cell.span - 1)) / cell.span,
      );
      for (final index in spanned) {
        setFixed(index, each);
      }
    }
    // Percentages past 100% are not cut: they share what there is by their
    // sizes when the columns are given their widths, as in Chrome.
  }

  /// Grows the [spanned] columns to hold [cell], which spans them all, as
  /// Chrome does: its minimum and its maximum are each shared out over them
  /// the way a table shares its width, so columns that ask for a percentage
  /// take their part by it. The spacing between the columns it spans is
  /// already inside it, so only the rest is shared out.
  void _spread(List<_Column> spanned, _Cell cell, double spacing) {
    final inner = spacing * (spanned.length - 1);
    final needMin = math.max(0.0, cell.minimum - inner);
    final needMax = math.max(0.0, cell.maximum - inner);
    final haveMin = spanned.fold(0.0, (sum, column) => sum + column.minimum);
    if (needMin > haveMin) {
      final widths = _distribute(spanned, needMin);
      for (var index = 0; index < spanned.length; index++) {
        final column = spanned[index];
        column.minimum = math.max(column.minimum, widths[index]);
        column.maximum = math.max(column.maximum, column.minimum);
      }
    }
    final haveMax = spanned.fold(0.0, (sum, column) => sum + column.maximum);
    if (needMax <= haveMax) return;
    final widths = _distribute(spanned, needMax);
    for (var index = 0; index < spanned.length; index++) {
      final column = spanned[index];
      column.maximum = math.max(column.maximum, widths[index]);
    }
  }

  /// Sets the min-content and max-content widths [cell] gives its column,
  /// and returns whether its width is a fixed length. A cell's `width` does
  /// not raise its minimum, which only its content and `min-width` set: it
  /// sets the cell's maximum instead, past which the column does not grow
  /// for it, as in the CSS table algorithm Chrome follows.
  bool _measureCell(_Cell cell) {
    if (cell.run.isNotEmpty) {
      _measureRun(cell);
      return false;
    }
    final style = engine.style(cell.node);
    if (style.display == Kw.tableRow) {
      cell.minimum = engine.intrinsic.minContent(cell.node);
      cell.maximum = engine.intrinsic.maxContent(cell.node);
      return false;
    }
    // A width of 0 is fixed too: the column takes the cell's min-content
    // width, as in Chrome.
    final fixed =
        style.kindOf(Prop.width) == ValueKind.length &&
        style.percentOf(Prop.width) == 0 &&
        style.pxOf(Prop.width) >= 0;
    if (!fixed) {
      cell.minimum = engine.intrinsic.minContent(cell.node);
      cell.maximum = engine.intrinsic.maxContent(cell.node);

      return false;
    }
    final metrics = BoxMetrics(style, 0, engine.units);
    final extra = metrics.extraWidth;
    final outer = switch (style.sizesBorderBox) {
      true => style.pxOf(Prop.width),
      false => style.pxOf(Prop.width) + extra,
    };
    var minimum = engine.intrinsic.contentMinContent(cell.node);
    if (style.kindOf(Prop.minWidth) == ValueKind.length &&
        style.percentOf(Prop.minWidth) == 0) {
      final floor = switch (style.sizesBorderBox) {
        true => style.pxOf(Prop.minWidth),
        false => style.pxOf(Prop.minWidth) + extra,
      };
      minimum = math.max(minimum, floor);
    }
    cell.minimum = math.max(minimum, extra);
    cell.maximum = math.max(cell.minimum, outer);
    return true;
  }

  /// The widths of the anonymous cell [cell]: the widest of its boxes, or
  /// at the most its inline boxes side by side.
  void _measureRun(_Cell cell) {
    final store = engine.store;
    var minimum = 0.0;
    var maximum = 0.0;
    var line = 0.0;
    for (final member in cell.run) {
      final margins = store.marginLeft[member] + store.marginRight[member];
      final least = engine.intrinsic.minContent(member) + margins;
      final most = engine.intrinsic.maxContent(member) + margins;
      minimum = math.max(minimum, least);
      final isInline = engine.classify(member) == FlowKind.inline;
      if (isInline) {
        line += most;
        maximum = math.max(maximum, line);
        continue;
      }
      line = 0;
      maximum = math.max(maximum, most);
    }
    cell.minimum = minimum;
    cell.maximum = math.max(minimum, maximum);
  }

  /// The percentage of the table's width [cell] asks for, or 0.
  double _percentOf(_Cell cell) {
    if (cell.run.isNotEmpty) return 0;
    final style = engine.style(cell.node);
    if (style.display == Kw.tableRow) return 0;
    if (style.kindOf(Prop.width) != ValueKind.length) return 0;
    return math.max(0.0, style.percentOf(Prop.width));
  }

  /// Percentages past 100% in all are cut, the last columns first.
  static void _limitPercents(List<_Column> columns) {
    var left = 100.0;
    for (final column in columns) {
      if (column.percent <= 0) continue;
      column.percent = math.min(column.percent, left);
      left -= column.percent;
    }
  }

  /// Lays out the table [node] inside [contentWidth] and returns its content
  /// height.
  double layout(
    int node,
    double contentWidth,
    double? definiteHeight,
    BoxMetrics metrics,
  ) {
    if (!engine.collapsed.isCurrent(node)) prepareCollapse(node);
    final style = engine.style(node);
    final captions = <int>[];
    final others = <int>[];
    final rows = _rows(node, captions, others);
    final spacing = _spacingOf(style, rows);
    final columns = _measureColumns(
      rows,
      spacing,
      fixedLayout: _isFixedLayout(node),
      table: node,
    );
    final paint = <int>[
      ...captions,
      for (final row in rows)
        if (row.node != DocumentArena.noNode)
          row.node
        else
          for (final cell in row.cells)
            if (!_overCollapsedOnly(cell, columns)) cell.node,
      ...others,
    ];
    switch (paint.isEmpty) {
      case true:
        engine.store.paintItems.remove(node);
      case false:
        engine.store.paintItems[node] = paint;
    }
    final available = contentWidth - spacing * _gapsAcross(columns);
    final widths = _distribute(columns, available);

    // Captions stand outside the table's border and padding, as wide as its
    // border box: those of caption-side: top above it, the others below,
    // placed once the table's height is known ([placeCaptionsBelow]).
    final borderWidth = contentWidth + metrics.extraWidth;
    var above = 0.0;
    var below = 0.0;
    for (final caption in captions) {
      engine.block.layout(caption, borderWidth, bfcRoot: true);
      final outer = _outerHeight(caption);
      if (_standsBelow(caption)) {
        below += outer;
        continue;
      }
      engine.setPosition(
        caption,
        engine.store.marginLeft[caption],
        above + engine.store.marginTop[caption],
      );
      above += outer;
    }
    switch (above + below > 0) {
      case true:
        engine.store.captionRoom[node] = (above, below);
      case false:
        engine.store.captionRoom.remove(node);
    }
    final contentTop = metrics.contentTop + above;
    final down = _verticalSpacingOf(style, rows);
    var cursor = _layoutRows(
      node,
      rows,
      columns,
      widths,
      spacing,
      contentWidth,
      metrics.contentLeft,
      contentTop,
      down,
      definiteHeight,
      down: down,
    );
    if (rows.isNotEmpty && engine.collapsed.tableOf(node) == node) {
      _keepCollapsedLines(
        node,
        rows,
        widths,
        contentWidth,
        metrics.contentLeft,
        contentTop + down,
      );
    }
    if (rows.isNotEmpty) {
      _keepColumnBoxes(
        node,
        columns,
        widths,
        spacing,
        contentWidth,
        metrics.contentLeft,
        contentTop + down,
        cursor - 2 * down,
      );
    }
    for (final other in others) {
      engine.block.layout(other, contentWidth, bfcRoot: true);
      engine.setPosition(other, metrics.contentLeft, contentTop + cursor);
      cursor += engine.height(other);
    }
    if (rows.isEmpty) cursor -= down;
    return math.max(0.0, cursor);
  }

  /// Keeps the grid lines of [table], whose borders collapse, for its
  /// borders to be painted on ([LayoutStore.collapsedLines]): its columns
  /// are [widths] wide in a content box [contentWidth] wide from [left], its
  /// [rows] stacked from [top].
  void _keepCollapsedLines(
    int table,
    List<_Row> rows,
    List<double> widths,
    double contentWidth,
    double left,
    double top,
  ) {
    // The columns the borders were worked out on, as [prepareCollapse]
    // counts them.
    var columns = 0;
    for (final row in rows) {
      for (final cell in row.cells) {
        if (cell.run.isNotEmpty) continue;
        columns = math.max(columns, cell.column + cell.span);
      }
    }
    final fromRight = engine.style(table).keywordOf(Prop.direction) == Kw.rtl;
    final fits = switch (fromRight) {
      true => columns == widths.length,
      false => columns <= widths.length,
    };
    if (columns == 0 || !fits) return;
    final starts = <double>[0];
    for (final width in widths) {
      starts.add(starts.last + width);
    }
    final out = <double>[columns.toDouble(), rows.length.toDouble()];
    for (var line = 0; line <= columns; line++) {
      out.add(switch (fromRight) {
        true => left + contentWidth - starts[columns - line],
        false => left + starts[line],
      });
    }
    var y = top;
    out.add(y);
    for (final row in rows) {
      y += row.height;
      out.add(y);
    }
    engine.store.collapsedLines[table] = Float64List.fromList(out);
  }

  /// Keeps the boxes of the `colgroup` and `col` elements of [table], whose
  /// columns are [widths] wide and [spacing] apart in a content box
  /// [contentWidth] wide from [left], from the first row's [top] down
  /// [height]: for their cells to paint their backgrounds in.
  void _keepColumnBoxes(
    int table,
    List<_Column> columns,
    List<double> widths,
    double spacing,
    double contentWidth,
    double left,
    double top,
    double height,
  ) {
    final boxes = _columnBoxes(table);
    if (boxes.isEmpty || widths.isEmpty) return;
    final fromRight = engine.style(table).keywordOf(Prop.direction) == Kw.rtl;
    final starts = _columnLefts(columns, widths, spacing);
    // The left and right of the columns from [first], [span] of them.
    (double, double) across(int first, int span) {
      final last = math.min(widths.length, first + span) - 1;
      final from = starts[first];
      final to = starts[last] + widths[last];
      return switch (fromRight) {
        true => (left + contentWidth - to, left + contentWidth - from),
        false => (left + from, left + to),
      };
    }

    // A col that spans columns, split into one for each, is one box again.
    final merged = <CollapseColumn>[];
    for (final box in boxes) {
      final last = merged.lastOrNull;
      final joins =
          last != null &&
          !box.group &&
          !last.group &&
          last.node == box.node &&
          last.column + last.span == box.column;
      if (!joins) {
        merged.add(box);
        continue;
      }
      merged[merged.length - 1] = CollapseColumn(
        box.node,
        last.column,
        last.span + box.span,
        group: false,
      );
    }
    final out = <double>[];
    for (final group in [true, false]) {
      for (final box in merged) {
        if (box.group != group || box.column >= widths.length) continue;
        final span = math.max(1, box.span);
        final (boxLeft, boxRight) = across(box.column, span);
        // A box over collapsed columns only is 0 tall too, as in Chrome.
        var open = false;
        final end = math.min(widths.length, box.column + span);
        for (var index = box.column; index < end; index++) {
          open = open || !columns[index].collapsed;
        }
        out.addAll([
          box.node.toDouble(),
          switch (group) {
            true => 1,
            false => 0,
          },
          boxLeft,
          top,
          boxRight - boxLeft,
          switch (open) {
            true => math.max(0.0, height),
            false => 0.0,
          },
        ]);
      }
    }
    if (out.isEmpty) return;
    engine.store.tableColumns[table] = Float64List.fromList(out);
  }

  double _outerHeight(int node) =>
      engine.store.marginTop[node] +
      engine.height(node) +
      engine.store.marginBottom[node];

  bool _standsBelow(int caption) =>
      engine.style(caption).keywordOf(Prop.captionSide) == Kw.bottom;

  /// The height the captions of the table [node] take above and below its
  /// border box, [borderWidth] wide, their margins included: laid out as
  /// [layout] lays them out, so that layout finds them done.
  double captionsHeight(int node, double borderWidth) {
    final arena = engine.arena;
    var height = 0.0;
    for (final child in engine.flowChildren(node)) {
      if (!arena.isElement(child) || !_isCaption(child)) continue;
      final kind = engine.classify(child);
      if (kind == FlowKind.skip || kind == FlowKind.outOfFlow) continue;
      engine.block.layout(child, borderWidth, bfcRoot: true);
      height += _outerHeight(child);
    }
    return height;
  }

  /// Places the captions of the table [node] that stand below it from
  /// [top], the bottom of its border box in its own box.
  void placeCaptionsBelow(int node, double top) {
    var cursor = top;
    for (final child in engine.flowChildren(node)) {
      if (!_isCaption(child)) continue;
      if (!_standsBelow(child)) continue;
      if (engine.classify(child) == FlowKind.skip) continue;
      engine.setPosition(
        child,
        engine.store.marginLeft[child],
        cursor + engine.store.marginTop[child],
      );
      cursor += _outerHeight(child);
    }
  }

  /// The widths of [columns] sharing [available], as the CSS table
  /// algorithm Chrome follows does: from every column at its minimum, the
  /// width goes first to percentage columns up to their share, then to
  /// columns of a fixed width up to it, then to the others up to their
  /// maximum, each step in proportion to what its columns still ask for;
  /// what is left over goes to the auto columns, or failing those to the
  /// fixed ones, or to the percentage ones.
  List<double> _distribute(List<_Column> columns, double available) {
    if (columns.isEmpty) return const [];

    var minGuess = 0.0;
    var percentGuess = 0.0;
    var specifiedGuess = 0.0;
    var maxGuess = 0.0;
    final percentWidths = [
      for (final column in columns)
        math.max(
          column.minimum,
          // Chrome resolves the percentage to sixty-fourths, down.
          engine.units.truncate(available * column.percent / 100) +
              column.percentExtra,
        ),
    ];
    for (var index = 0; index < columns.length; index++) {
      final column = columns[index];
      minGuess += column.minimum;
      switch (column.kind) {
        case _ColumnKind.percent:
          percentGuess += percentWidths[index];
          specifiedGuess += percentWidths[index];
          maxGuess += percentWidths[index];
        case _ColumnKind.fixed:
          percentGuess += column.minimum;
          specifiedGuess += column.maximum;
          maxGuess += column.maximum;
        case _ColumnKind.auto:
          percentGuess += column.minimum;
          specifiedGuess += column.minimum;
          maxGuess += column.maximum;
      }
    }
    if (available <= minGuess) {
      return [for (final column in columns) column.minimum];
    }
    double between(double from, double to, double low, double high) =>
        switch (high - low <= 0) {
          true => to,
          false => from + (to - from) * (available - low) / (high - low),
        };
    if (available <= percentGuess) {
      return [
        for (var index = 0; index < columns.length; index++)
          switch (columns[index].kind) {
            _ColumnKind.percent => between(
              columns[index].minimum,
              percentWidths[index],
              minGuess,
              percentGuess,
            ),
            _ => columns[index].minimum,
          },
      ];
    }
    if (available <= specifiedGuess) {
      return [
        for (var index = 0; index < columns.length; index++)
          switch (columns[index].kind) {
            _ColumnKind.percent => percentWidths[index],
            _ColumnKind.fixed => between(
              columns[index].minimum,
              columns[index].maximum,
              percentGuess,
              specifiedGuess,
            ),
            _ColumnKind.auto => columns[index].minimum,
          },
      ];
    }
    if (available <= maxGuess) {
      return [
        for (var index = 0; index < columns.length; index++)
          switch (columns[index].kind) {
            _ColumnKind.percent => percentWidths[index],
            _ColumnKind.fixed => columns[index].maximum,
            _ColumnKind.auto => between(
              columns[index].minimum,
              columns[index].maximum,
              specifiedGuess,
              maxGuess,
            ),
          },
      ];
    }
    final widths = [
      for (var index = 0; index < columns.length; index++)
        switch (columns[index].kind) {
          _ColumnKind.percent => percentWidths[index],
          _ => columns[index].maximum,
        },
    ];
    _shareExcess(columns, widths, available - maxGuess);
    return widths;
  }

  /// Gives [excess] to the auto columns in proportion to their maximum, or
  /// evenly when they are empty; without auto columns to the fixed ones the
  /// same way, and without those to the percentage ones by percentage.
  static void _shareExcess(
    List<_Column> columns,
    List<double> widths,
    double excess,
  ) {
    for (final kind in [_ColumnKind.auto, _ColumnKind.fixed]) {
      final taking = [
        for (var index = 0; index < columns.length; index++)
          if (columns[index].kind == kind && !columns[index].collapsed) index,
      ];
      if (taking.isEmpty) continue;
      final total = taking.fold(
        0.0,
        (sum, index) => sum + columns[index].maximum,
      );
      for (final index in taking) {
        widths[index] += switch (total <= 0) {
          true => excess / taking.length,
          false => excess * columns[index].maximum / total,
        };
      }
      return;
    }
    final total = columns.fold(0.0, (sum, column) => sum + column.percent);
    if (total <= 0) return;
    for (var index = 0; index < columns.length; index++) {
      widths[index] += excess * columns[index].percent / total;
    }
  }

  /// The width of [cell] across the columns it spans, which start at
  /// [lefts] and are [widths] wide: the spacing between them included.
  static double _cellWidth(
    _Cell cell,
    List<double> lefts,
    List<double> widths,
  ) {
    final last = cell.column + cell.span - 1;
    return lefts[last] + widths[last] - lefts[cell.column];
  }

  /// Sets the width [cell] is laid out at: as wide as it would be with no
  /// column collapsed when it spans a collapsed one, as Chrome lays such a
  /// cell out before narrowing its box.
  static void _widenOverCollapsed(
    _Cell cell,
    List<_Column> columns,
    List<double> widths,
    double spacing,
  ) {
    cell.layoutWidth = cell.width;
    var any = false;
    var full = spacing * (cell.span - 1);
    for (var index = cell.column; index < cell.column + cell.span; index++) {
      final column = columns[index];
      switch (column.collapsed) {
        case true:
          any = true;
          full += column.hidden;
        case false:
          full += widths[index];
      }
    }
    cell.hidden = any && _overCollapsedOnly(cell, columns);
    if (any) cell.layoutWidth = full;
  }

  /// Whether every column [cell] spans is collapsed.
  static bool _overCollapsedOnly(_Cell cell, List<_Column> columns) {
    for (var index = cell.column; index < cell.column + cell.span; index++) {
      if (!columns[index].collapsed) return false;
    }
    return true;
  }

  /// The spacing before each of [rows] in [table], the first [top] past
  /// the table's edge, as Chrome spaces them: [down] between row groups,
  /// and within a group before a row that is not collapsed and follows one
  /// that is not; a collapsed row takes none.
  List<double> _rowGaps(int table, List<_Row> rows, double top, double down) {
    final collapsing = rows.any((row) => row.collapsed);
    if (!collapsing) {
      return [
        for (var index = 0; index < rows.length; index++)
          switch (index) {
            0 => top,
            _ => down,
          },
      ];
    }
    final parents = engine.arena.parentIdx;
    final gaps = <double>[];
    var group = DocumentArena.noNode;
    var open = false;
    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      final rowGroup = switch (row.node == DocumentArena.noNode) {
        true => table,
        false => parents[row.node],
      };
      final starts = index == 0 || rowGroup != group;
      if (starts) open = false;
      gaps.add(switch ((index == 0, starts, open && !row.collapsed)) {
        (true, _, _) => top,
        (false, true, _) || (false, false, true) => down,
        _ => 0.0,
      });
      group = rowGroup;
      if (!row.collapsed) open = true;
    }
    return gaps;
  }

  /// Sizes every row, then places the cells. Rows first take the height of
  /// their tallest single-row cell and any `height` of their own; cells that
  /// span rows then grow the last row they cover when they need more room.
  /// Returns where the next content starts.
  double _layoutRows(
    int table,
    List<_Row> rows,
    List<_Column> columns,
    List<double> widths,
    double spacing,
    double contentWidth,
    double contentLeft,
    double contentTop,
    double top,
    double? tableHeight, {
    required double down,
    bool anonymous = false,
  }) {
    // Rows stack down the page, so those that start below what layout
    // reaches are estimated. Cells that span rows only ever grow the rows
    // below them, so the tops worked out here are never below the real ones.
    final deferral = engine.deferral;
    if (!anonymous) deferral.setFlowLike(table, value: true);
    final flowY = deferral.flowY;
    final lefts = _columnLefts(columns, widths, spacing);
    final gaps = _rowGaps(table, rows, top, down);
    var rowTop = flowY + contentTop;
    for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
      final row = rows[rowIndex];
      rowTop += gaps[rowIndex];
      var height = 0.0;
      final estimates = deferral.mayEstimateAt(rowTop);
      var estimatedAll = row.cells.isNotEmpty;
      for (final cell in row.cells) {
        cell.width = _cellWidth(cell, lefts, widths);
        _widenOverCollapsed(cell, columns, widths, spacing);
        if (cell.run.isNotEmpty) {
          estimatedAll = false;
          deferral.flowY = rowTop;
          cell.natural = _layoutRun(cell);
          height = math.max(height, cell.natural);
          continue;
        }
        cell.estimated =
            estimates &&
            deferral.estimate(
              cell.node,
              engine.style(cell.node),
              cell.layoutWidth,
              cell.layoutWidth,
            );
        if (!cell.estimated) {
          estimatedAll = false;
          deferral.flowY = rowTop;
          engine.block.layout(
            cell.node,
            cell.layoutWidth,
            forcedWidth: cell.layoutWidth,
            bfcRoot: true,
          );
        }
        cell.natural = engine.height(cell.node);
        if (!cell.estimated) {
          // A set height is the least the cell takes: content taller than
          // it makes the cell as tall, as in Chrome.
          final metrics = BoxMetrics(
            engine.style(cell.node),
            cell.layoutWidth,
            engine.units,
          );
          cell.natural = math.max(
            cell.natural,
            metrics.extraHeight + engine.store.flowHeight[cell.node],
          );
        }
        if (cell.rowSpan == 1) height = math.max(height, cell.natural);
      }
      // Cells aligned on their baseline line their first lines up, as low
      // as the lowest of them, which may make the row taller.
      row.baseline = 0;
      var below = 0.0;
      for (final cell in row.cells) {
        final at = _ownBaseline(cell);
        if (at == null) continue;
        row.baseline = math.max(row.baseline, at);
        // What the content reaches below its baseline, whatever height the
        // cell is set to.
        final metrics = BoxMetrics(
          engine.style(cell.node),
          cell.layoutWidth,
          engine.units,
        );
        final reach = switch (cell.run.isEmpty) {
          true => metrics.extraHeight + engine.store.flowHeight[cell.node],
          false => cell.natural,
        };
        below = math.max(below, reach - at);
      }
      if (below > 0) height = math.max(height, row.baseline + below);
      row.estimated = estimatedAll;
      if (row.node != DocumentArena.noNode) {
        final style = engine.style(row.node);
        if (style.kindOf(Prop.height) == ValueKind.length &&
            style.percentOf(Prop.height) == 0) {
          height = math.max(height, style.pxOf(Prop.height));
        }
      }
      // A collapsed row takes no height, its cells measured all the same.
      row.height = switch (row.collapsed) {
        true => 0,
        false => height,
      };
      rowTop += row.height;
    }
    deferral.flowY = flowY;
    // Cells spanning rows grow them smallest span first, in row order among
    // equal spans, as Chrome does.
    final spanning = [
      for (var index = 0; index < rows.length; index++)
        for (final cell in rows[index].cells)
          if (cell.rowSpan > 1)
            (index, math.min(rows.length - 1, index + cell.rowSpan - 1), cell),
    ];
    if (spanning.isNotEmpty) {
      final starts = List.filled(rows.length, false);
      for (final (index, _, _) in spanning) {
        starts[index] = true;
      }
      final order = List.generate(spanning.length, (at) => at)
        ..sort((a, b) {
          final (fromA, toA, _) = spanning[a];
          final (fromB, toB, _) = spanning[b];
          final bySpan = (toA - fromA).compareTo(toB - fromB);
          return switch (bySpan) {
            0 => a.compareTo(b),
            _ => bySpan,
          };
        });
      for (final at in order) {
        final (index, last, cell) = spanning[at];
        var total = rows[index].height;
        for (var row = index + 1; row <= last; row++) {
          total += gaps[row] + rows[row].height;
        }
        if (cell.natural <= total) continue;
        _shareSpan(rows, index, last, cell.natural - total, starts);
      }
    }
    if (!anonymous) _fillGroups(table, rows, gaps);
    if (tableHeight != null && rows.isNotEmpty) {
      final spaced = gaps.fold(down, (sum, gap) => sum + gap);
      _fillHeight(rows, tableHeight, tableHeight - spaced);
    }
    // A table that reads from the right puts its first column at the right.
    final fromRight = engine.style(table).keywordOf(Prop.direction) == Kw.rtl;
    if (rows.isEmpty) return top;
    var cursor = 0.0;
    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      cursor += gaps[index];
      _placeRow(
        rows,
        index,
        lefts,
        spacing,
        contentWidth,
        contentLeft,
        contentTop,
        cursor,
        gaps: gaps,
        fromRight: fromRight,
      );
      cursor += row.height;
    }
    return cursor + down;
  }

  /// Whether the content of [cell] resolves percentage heights against the
  /// height its row gives it: only when the cell or its table has a fixed
  /// height of its own, as in Chrome.
  bool _resolvesPercents(int cell) {
    bool hasHeight(int node) {
      final style = engine.style(node);
      return style.kindOf(Prop.height) == ValueKind.length &&
          style.percentOf(Prop.height) == 0;
    }

    if (hasHeight(cell)) return true;
    var cursor = engine.arena.flatParent(cell);
    while (cursor != DocumentArena.noNode && engine.arena.isElement(cursor)) {
      final display = engine.style(cursor).display;
      if (display == Kw.table || display == Kw.inlineTable) {
        return hasHeight(cursor);
      }
      cursor = engine.arena.flatParent(cursor);
    }
    return false;
  }

  /// Grows [rows] to fill [room], what a table [tableHeight] tall leaves
  /// them, as Chrome does: rows of a percentage height first, up to that
  /// share of the table, then the rows not held to a height (see
  /// [_isConstrained]) in proportion to
  /// their heights (evenly when they have none), or failing those every row.
  /// Only the body grows while there is one: the rows of the header and
  /// footer groups keep their heights.
  void _fillHeight(List<_Row> all, double tableHeight, double room) {
    var extra = room - all.fold(0.0, (sum, row) => sum + row.height);
    if (extra <= 0.01) return;
    // A collapsed row stays 0 tall.
    final open = [
      for (final row in all)
        if (!row.collapsed) row,
    ];
    final body = [
      for (final row in open)
        if (!row.inEdgeGroup) row,
    ];
    final rows = switch (body.isEmpty) {
      true => open,
      false => body,
    };
    for (final row in rows) {
      if (extra <= 0) return;
      final percent = _percentHeight(row);
      if (percent <= 0) continue;
      final grow = math.min(
        extra,
        math.max(0.0, tableHeight * percent / 100 - row.height),
      );
      row.height += grow;
      extra -= grow;
    }
    if (extra <= 0.01) return;
    var taking = [
      for (final row in rows)
        if (!_isConstrained(row) && _percentHeight(row) <= 0) row,
    ];
    if (taking.isEmpty) taking = rows;
    final weight = taking.fold(0.0, (sum, row) => sum + row.height);
    for (final row in taking) {
      row.height += switch (weight <= 0) {
        true => extra / taking.length,
        false => extra * row.height / weight,
      };
    }
  }

  /// Grows the rows of each row group of [table] set to a fixed height to
  /// fill it, as a table's height grows its rows, as Chrome does.
  void _fillGroups(int table, List<_Row> rows, List<double> gaps) {
    final parents = engine.arena.parentIdx;
    int groupOf(_Row row) => switch (row.node == DocumentArena.noNode) {
      true => DocumentArena.noNode,
      false => parents[row.node],
    };
    var first = 0;
    while (first < rows.length) {
      final group = groupOf(rows[first]);
      var last = first;
      while (last + 1 < rows.length && groupOf(rows[last + 1]) == group) {
        last++;
      }
      if (group != table && group != DocumentArena.noNode) {
        final style = engine.style(group);
        final isGroup = switch (style.specifiedDisplay) {
          Kw.tableRowGroup ||
          Kw.tableHeaderGroup ||
          Kw.tableFooterGroup => true,
          _ => false,
        };
        if (isGroup &&
            style.kindOf(Prop.height) == ValueKind.length &&
            style.percentOf(Prop.height) == 0) {
          final height = style.pxOf(Prop.height);
          var room = height;
          for (var index = first + 1; index <= last; index++) {
            room -= gaps[index];
          }
          _fillHeight(rows.sublist(first, last + 1), height, room);
        }
      }
      first = last + 1;
    }
  }

  double _percentHeight(_Row row) {
    if (row.node == DocumentArena.noNode) return 0;
    final style = engine.style(row.node);
    if (style.kindOf(Prop.height) != ValueKind.length) return 0;
    return style.percentOf(Prop.height);
  }

  /// The baseline of [cell], from the top of its border box, when it is
  /// aligned on the baseline of its row, or `null`.
  double? _ownBaseline(_Cell cell) {
    if (cell.rowSpan != 1 || cell.estimated) return null;
    if (cell.run.isNotEmpty) return cell.runBaseline;
    // A cell keeps top, middle and bottom; every other vertical-align
    // (sub, super, text-top, a length) puts it on the baseline, as in
    // Chrome and CSS 2.
    final align = engine.style(cell.node).keywordOf(Prop.verticalAlign);
    if (align == Kw.top || align == Kw.middle || align == Kw.bottom) {
      return null;
    }
    final baseline = engine.store.baseline[cell.node];
    if (!baseline.isNaN) return baseline;
    // A cell with no line stands on the bottom of its content, as in
    // Chrome, and one with nothing in flow takes no part.
    if (!_holdsFlow(cell.node)) return null;
    final metrics = BoxMetrics(
      engine.style(cell.node),
      cell.layoutWidth,
      engine.units,
    );
    return metrics.contentTop + engine.store.flowHeight[cell.node];
  }

  /// Whether [node] holds a box or text in flow.
  bool _holdsFlow(int node) {
    for (final child in engine.flowChildren(node)) {
      final kind = engine.classify(child);
      if (kind == FlowKind.skip || kind == FlowKind.outOfFlow) continue;
      if (engine.isCollapsibleBlank(child)) continue;
      return true;
    }
    return false;
  }

  /// How far [cell] moves down to stand on the baseline of [row].
  double _baselineDrop(_Row row, _Cell cell) => switch (_ownBaseline(cell)) {
    final at? => row.baseline - at,
    null => 0,
  };

  /// Gives rows [first] to [last] the [extra] height a cell spanning them
  /// needs, as Chrome does: to the rows below [first] where another
  /// spanning cell starts ([starts]) first, then in proportion to their
  /// heights to the rows with a height not held to it, failing those to
  /// every row with a height, or to the last row when none has any yet.
  void _shareSpan(
    List<_Row> rows,
    int first,
    int last,
    double extra,
    List<bool> starts,
  ) {
    List<_Row> open(bool Function(int index) test) => [
      for (var index = first; index <= last; index++)
        if (!rows[index].collapsed && test(index)) rows[index],
    ];
    var taking = open((index) => index > first && starts[index]);
    if (taking.isEmpty) {
      taking = open(
        (index) => rows[index].height > 0 && !_isConstrained(rows[index]),
      );
    }
    if (taking.isEmpty) taking = open((index) => rows[index].height > 0);
    if (taking.isEmpty) {
      // A collapsed row stays 0 tall: the last open row grows.
      taking = open((index) => true);
      if (taking.isNotEmpty) taking.last.height += extra;
      return;
    }
    final weight = taking.fold(0.0, (sum, row) => sum + row.height);
    for (final row in taking) {
      row.height += switch (weight > 0) {
        true => extra * row.height / weight,
        false => extra / taking.length,
      };
    }
  }

  /// Whether [row] is held to its height, as Chrome has it: by a fixed
  /// height on the row or on one of its cells that span no other row,
  /// unless the row or one of those cells has a percentage height.
  bool _isConstrained(_Row row) {
    var fixed = false;
    bool percent(ComputedStyle style) {
      if (style.kindOf(Prop.height) != ValueKind.length) return false;
      if (style.percentOf(Prop.height) > 0) return true;
      fixed = true;
      return false;
    }

    if (row.node != DocumentArena.noNode && percent(engine.style(row.node))) {
      return false;
    }
    for (final cell in row.cells) {
      if (cell.rowSpan != 1 || cell.run.isNotEmpty) continue;
      if (percent(engine.style(cell.node))) return false;
    }
    return fixed;
  }

  void _placeRow(
    List<_Row> rows,
    int index,
    List<double> lefts,
    double spacing,
    double contentWidth,
    double contentLeft,
    double contentTop,
    double top, {
    required List<double> gaps,
    required bool fromRight,
  }) {
    final row = rows[index];
    var reach = row.height;
    for (final cell in row.cells) {
      if (cell.run.isNotEmpty) {
        _placeRun(
          cell,
          row,
          lefts,
          contentWidth,
          fromRight,
          // Without a row element the boxes sit straight in the table box.
          switch (row.node == DocumentArena.noNode) {
            true => (contentLeft, contentTop + top),
            false => (-spacing, 0.0),
          },
        );
        continue;
      }
      final last = math.min(rows.length - 1, index + cell.rowSpan - 1);
      var height = row.height;
      for (var below = index + 1; below <= last; below++) {
        height += gaps[below] + rows[below].height;
      }
      // A row of no cell is its own anonymous cell.
      final isRow = cell.node == row.node;
      // A cell measured wider, over a collapsed column, is laid out again
      // at its own width in the row's height, its content overflowing.
      final resizes =
          (engine.height(cell.node) - height).abs() > 0.001 ||
          cell.layoutWidth != cell.width;
      if (resizes && cell.estimated) {
        engine.deferral.resizeEstimate(cell.node, height);
      }
      if (resizes && !cell.estimated) {
        final percents = _resolvesPercents(cell.node);
        if (!percents) engine.block.heightWithoutPercents.add(cell.node);
        engine.block.layout(
          cell.node,
          cell.width,
          forcedWidth: cell.width,
          forcedHeight: height,
          bfcRoot: true,
        );
        engine.block.heightWithoutPercents.remove(cell.node);
      }
      // A cell on the row's baseline moves down to it.
      final drop = _baselineDrop(row, cell);
      if (drop > 0 && !cell.estimated) {
        if (!resizes) {
          final percents = _resolvesPercents(cell.node);
          if (!percents) engine.block.heightWithoutPercents.add(cell.node);
          engine.block.layout(
            cell.node,
            cell.width,
            forcedWidth: cell.width,
            forcedHeight: height,
            bfcRoot: true,
          );
          engine.block.heightWithoutPercents.remove(cell.node);
        }
        engine.shiftContent(cell.node, drop);
        engine.store.baseline[cell.node] += drop;
      }
      // A cell is as wide as its columns and one in a collapsed row 0 tall,
      // even below its padding and border, as in Chrome: a column a fixed
      // table leaves nothing, or what a collapsed column leaves.
      if (engine.width(cell.node) > cell.width + 0.001 || row.collapsed) {
        engine.setSize(
          cell.node,
          cell.width,
          math.min(engine.height(cell.node), height),
        );
      }
      var left = lefts[cell.column];
      if (fromRight) left = contentWidth - left - cell.width;
      switch (row.node == DocumentArena.noNode) {
        case false when isRow:
          break;
        case true:
          // Cells without a row element sit straight in the table box.
          engine.setPosition(
            cell.node,
            contentLeft + left,
            contentTop + top,
          );
        case false:
          // The row starts past the spacing before the first column.
          engine.setPosition(cell.node, left - spacing, 0);
      }
      reach = math.max(reach, height);
    }
    if (row.node == DocumentArena.noNode) return;
    engine.deferral.markRow(row.node, estimated: row.estimated);
    // A row spans its cells and the spacing between them, as Chrome lays
    // it out, not the spacing at the table's edges.
    final rowWidth = math.max(0.0, contentWidth - 2 * spacing);
    engine.setSize(row.node, rowWidth, row.height);
    engine.setPosition(
      row.node,
      contentLeft + spacing,
      contentTop + top,
    );
    final store = engine.store;
    store.marginTop[row.node] = 0;
    store.marginBottom[row.node] = 0;
    store.marginLeft[row.node] = 0;
    store.marginRight[row.node] = 0;
    final (shiftX, shiftY) = _relativeShift(row.node, contentWidth);
    store.offsetX[row.node] = shiftX;
    store.offsetY[row.node] = shiftY;
    final isOwnCell = row.cells.length == 1 && row.cells.first.node == row.node;
    // A sticky cell is held in its table, not its row, so it can show while
    // its row is out of view: the painter may not pass the row by.
    final holdsSticky = row.cells.any(
      (cell) =>
          cell.run.isEmpty &&
          cell.node != row.node &&
          engine.style(cell.node).position == Kw.sticky,
    );
    if (holdsSticky) {
      store.escapes[row.node] |=
          LayoutStore.escapesCull | LayoutStore.escapesSkip;
    }
    if (!isOwnCell) {
      store.overflowRight[row.node] = rowWidth;
      store.overflowBottom[row.node] = reach;
      // A cell in collapsed columns only is not painted, as in Chrome.
      store.paintItems[row.node] = [
        for (final cell in row.cells)
          if (cell.run.isNotEmpty) ...cell.run else if (!cell.hidden) cell.node,
      ];
    }
    engine.arena.dirtyFlags[row.node] &= ~DirtyFlags.layout;
  }

  /// How far the row [row] moves by its own `position: relative` and that
  /// of the row group it stands in, which has no box of its own here, as
  /// Chrome moves them, in a table whose content box is [width] wide.
  (double, double) _relativeShift(int row, double width) {
    final (x, y) = _shiftOf(row, width);
    final parent = engine.arena.parentIdx[row];
    if (!_isRowGroup(parent)) return (x, y);
    final (groupX, groupY) = _shiftOf(parent, width);
    return (x + groupX, y + groupY);
  }

  /// How far the row group [group] moves its rows by its own
  /// `position: relative`: what its box, the rows it holds, moves by.
  (double, double) groupShift(int group) {
    final table = engine.arena.parentIdx[group];
    if (table < 0) return (0, 0);
    final width = engine.width(table);
    final box = BoxMetrics(engine.style(table), width, engine.units);
    return _shiftOf(group, width - box.extraWidth);
  }

  bool _isRowGroup(int node) =>
      node >= 0 &&
      engine.arena.isElement(node) &&
      switch (engine.arena.tagAtom[node]) {
        Atoms.thead || Atoms.tbody || Atoms.tfoot => true,
        _ => false,
      };

  /// The offset `position: relative` gives the table part [part]: its
  /// insets, left over right and top over bottom, percentages across of
  /// the table's content [width]; a percentage down counts as none, the
  /// table's height following its rows.
  (double, double) _shiftOf(int part, double width) {
    final style = engine.style(part);
    if (style.position != Kw.relative) return (0, 0);
    double? across(int prop) => switch (style.kindOf(prop)) {
      ValueKind.length => style.lengthOf(prop, width),
      _ => null,
    };
    double? down(int prop) => switch (style.kindOf(prop)) {
      ValueKind.length when style.percentOf(prop) == 0 => style.lengthOf(
        prop,
        0,
      ),
      _ => null,
    };
    return (
      across(Prop.left) ?? -(across(Prop.right) ?? 0),
      down(Prop.top) ?? -(down(Prop.bottom) ?? 0),
    );
  }

  /// Places the boxes of the anonymous cell [cell] of [row] on the row's
  /// baseline, from [origin] in the box they sit in.
  void _placeRun(
    _Cell cell,
    _Row row,
    List<double> lefts,
    double contentWidth,
    bool fromRight,
    (double, double) origin,
  ) {
    var left = lefts[cell.column];
    if (fromRight) left = contentWidth - left - cell.width;
    final drop = _baselineDrop(row, cell);
    for (var index = 0; index < cell.run.length; index++) {
      final (x, y) = cell.offsets[index];
      final (originX, originY) = origin;
      engine.setPosition(
        cell.run[index],
        originX + left + x,
        originY + drop + y,
      );
    }
  }
}
