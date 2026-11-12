import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';

/// A cell of a table whose borders collapse: its row, its first column and
/// how many it spans, the columns counted as the table reads them.
final class CollapseCell {
  const CollapseCell(this.node, this.row, this.column, this.span, this.rowSpan);

  final int node;
  final int row;
  final int column;
  final int span;
  final int rowSpan;
}

/// A `col` or `colgroup` of a table whose borders collapse: the first column
/// it covers, counted as the table reads them, and how many.
final class CollapseColumn {
  const CollapseColumn(
    this.node,
    this.column,
    this.span, {
    required this.group,
  });

  final int node;
  final int column;
  final int span;

  /// Whether it is a `colgroup`, which loses a tie to a `col`.
  final bool group;
}

/// One border of a collapsed table as it is painted: a box from the table's
/// border box, drawn as the top side of a border when [horizontal], else as
/// the left side, in [style] and [color].
final class CollapsedSegment {
  const CollapsedSegment(
    this.left,
    this.top,
    this.right,
    this.bottom,
    this.style,
    this.color, {
    required this.horizontal,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;
  final int style;
  final int color;
  final bool horizontal;
}

/// A border that competes for a grid line.
final class _Edge {
  const _Edge(
    this.width,
    this.style,
    this.source,
    this.side,
    this.rank,
    this.order,
  );

  final double width;
  final int style;
  final ComputedStyle source;
  final int side;

  /// What the border belongs to, in the order a tie goes: a cell, a row, a
  /// row group, a column, a column group, the table.
  final int rank;

  /// Where what it belongs to stands among those of its [rank]: the cells
  /// in reading order, the rows and columns by index; the first wins a
  /// corner the others tie on.
  final int order;

  bool get hidden => style == Kw.hidden;
}

/// The borders of tables with `border-collapse: collapse`, as Chrome has
/// them: the cells of a row share each border, the widest of those that meet
/// on a line (a hidden one wins over all, then the wider, then the style
/// that shows the most, then a cell's over a row's over a row group's over a
/// column's over a column group's over the table's) and each
/// side of it takes half the line, so a cell and the table draw the half
/// of a border that is inside them.
///
/// A box is given the borders it draws as a style of its own, kept here and
/// handed out by [styleOf], which [LayoutEngine.style] asks; what script
/// reads is the style as written.
final class CollapsedBorders {
  CollapsedBorders(this.engine);

  final LayoutEngine engine;

  /// The styles of boxes in collapsed tables, by node, each with the id of
  /// the style it was made from, so it stops counting when that changes.
  final Map<int, (int, ComputedStyle)> _styles = {};

  /// The pool ids of the styles of [_styles], by node.
  final Map<int, int> _ids = {};

  /// The boxes each table gave a style to.
  final Map<int, List<int>> _members = {};

  /// The table of each such box, the table itself included.
  final Map<int, int> _tables = {};

  /// The grid lines of each table and what wins them, for painting.
  final Map<int, _Grid> _grids = {};

  /// The collapsed table [node] is, or whose cell it is, or `null`.
  int? tableOf(int node) => switch (_tables.isEmpty) {
    true => null,
    false => _tables[node],
  };

  /// The borders [table] paints, each a [CollapsedSegment], placed on the
  /// grid [lines] hold ([LayoutStore.collapsedLines]); `null` when the grid
  /// is not the one the borders were worked out on.
  List<CollapsedSegment>? segmentsOf(int table, Float64List lines) {
    final grid = _grids[table];
    if (grid == null) return null;
    if (identical(grid._placedOn, lines)) return grid._placed;
    grid
      .._placedOn = lines
      .._placed = grid.segments(lines);
    return grid._placed;
  }

  /// Whether [lines] fit the grid the borders of [table] were worked out
  /// on, so that it paints them.
  bool fits(int table, Float64List lines) {
    final grid = _grids[table];
    if (grid == null) return false;
    return grid.fits(lines);
  }

  /// When a table was last worked out, as [ViewportDeferral.scanEpoch]
  /// counts: its borders hold while nothing in the tree, its attributes or
  /// its styles changed. Worked out again in every pass, the tables of
  /// w3.org's specifications took a tenth of each idle slice of their load.
  final Map<int, int> _passes = {};

  /// Forgets the tables and boxes from [first] up to [end], whose nodes
  /// the document drops ([DocumentArena.truncate]).
  void forgetFrom(int first, int end) {
    for (var node = first; node < end; node++) {
      _styles.remove(node);
      _ids.remove(node);
      _tables.remove(node);
    }
    _members.removeWhere((table, _) => table >= first);
    _grids.removeWhere((table, _) => table >= first);
    _passes.removeWhere((table, _) => table >= first);
    // The tables before the cut are as they were, so their borders hold
    // past the epoch the cut moves on, unless the table restyles: a long
    // reply streamed into a page worked every table out again at each
    // update.
    final arena = engine.arena;
    final settled =
        arena.pipelineDirtyMask & (DirtyFlags.style | DirtyFlags.layout) == 0;
    if (!settled) return;
    final epoch = engine.deferral.scanEpoch;
    for (final MapEntry(key: table, value: pass) in _passes.entries) {
      if (pass == epoch) _kept[table] = arena.styleId[table];
    }
  }

  /// Tables that a cut after them left as they were, with the style each
  /// had, until the layout pass that follows asks about them.
  final Map<int, int> _kept = {};

  /// Ends a layout pass: what a cut kept holds only up to it.
  void endPass() => _kept.clear();

  /// Whether some box has a style of its own.
  bool get inUse => _styles.isNotEmpty;

  /// The style [node] is laid out with, or `null` when it is its own.
  ComputedStyle? styleOf(int node) {
    if (_styles[node] case (
      final id,
      final style,
    ) when id == engine.arena.styleId[node]) {
      return style;
    }
    return null;
  }

  /// The pool id of the style [node] is laid out with: that of its own
  /// borders when its table's collapse, else its cascaded one.
  int styleIdOf(int node) {
    final own = engine.arena.styleId[node];
    if (_styles[node] case (final id, _) when id == own) {
      return _ids[node] ?? own;
    }
    return own;
  }

  /// Whether [table] was worked out since anything changed.
  bool isCurrent(int table) {
    final epoch = engine.deferral.scanEpoch;
    if (_passes[table] == epoch) return true;
    final style = _kept.remove(table);
    if (style == null || style != engine.arena.styleId[table]) return false;
    _passes[table] = epoch;
    return true;
  }

  /// Gives the boxes of [table] the borders they draw, or takes the styles
  /// it gave away when its borders no longer collapse. [rows] holds the node
  /// of each row, which is a [DocumentArena.noNode] for cells that stand
  /// straight in the table, [groups] the row group each is in (the same
  /// when it has none), [columnBoxes] the `col` and `colgroup` elements, and
  /// [columns] counts its columns.
  void apply(
    int table,
    List<int> rows,
    List<int> groups,
    List<CollapseCell> cells,
    List<CollapseColumn> columnBoxes,
    int columns, {
    required bool collapses,
    required bool rightToLeft,
  }) {
    _passes[table] = engine.deferral.scanEpoch;
    final before = _members.remove(table);
    _grids.remove(table);
    if (before != null) {
      for (final node in before) {
        _styles.remove(node);
        _ids.remove(node);
        _tables.remove(node);
      }
    }
    if (!collapses || rows.isEmpty || columns == 0) return;
    final grid = _Grid(
      engine,
      table,
      rows,
      groups,
      cells,
      columnBoxes,
      columns,
      rightToLeft: rightToLeft,
    )..resolve();
    final pool = engine.styles.pool;
    final members = <int>[];
    void give(int node, List<BorderSide?> sides) {
      final id = engine.arena.styleId[node];
      final bordered = pool.withBorders(id, sides);
      _styles[node] = (id, pool[bordered]);
      _ids[node] = bordered;
      members.add(node);
    }

    give(table, grid.tableSides());
    _tables[table] = table;
    for (final row in rows) {
      if (row == DocumentArena.noNode) continue;
      give(row, const [null, null, null, null]);
    }
    for (final cell in cells) {
      give(cell.node, grid.cellSides(cell));
      _tables[cell.node] = table;
    }
    _members[table] = members;
    _grids[table] = grid;
  }
}

/// The grid lines of one table and what wins each.
final class _Grid {
  _Grid(
    this.engine,
    this.table,
    this.rows,
    this.groups,
    this.cells,
    this.columnBoxes,
    this.columns, {
    required this.rightToLeft,
  });

  final LayoutEngine engine;
  final int table;
  final List<int> rows;
  final List<int> groups;
  final List<CollapseCell> cells;
  final List<CollapseColumn> columnBoxes;
  final int columns;
  final bool rightToLeft;

  static const int _rowRank = 1;
  static const int _groupRank = 2;
  static const int _columnRank = 3;
  static const int _columnGroupRank = 4;
  static const int _tableRank = 5;

  int get _rowCount => rows.length;

  /// The lines between columns for each row, the winners, counted from the
  /// left: row `r` has `columns + 1` of them.
  late final List<List<_Edge?>> _vertical = [
    for (var row = 0; row < _rowCount; row++)
      List<_Edge?>.filled(columns + 1, null),
  ];

  /// The lines between rows for each column, counted from the top.
  late final List<List<_Edge?>> _horizontal = [
    for (var line = 0; line <= _rowCount; line++)
      List<_Edge?>.filled(columns, null),
  ];

  ComputedStyle _written(int node) => engine.styles.styleOf(node);

  _Edge? _edgeOf(ComputedStyle style, int side, int rank, int order) {
    final kind = style.keywordOf(Prop.borderTopStyle + side);
    if (kind == Kw.none) return null;
    final width = style.pxOf(Prop.borderTopWidth + side);
    return _Edge(width, kind, style, side, rank, order);
  }

  /// The column a cell starts at counted from the left.
  int _left(CollapseCell cell) => switch (rightToLeft) {
    true => columns - cell.span - cell.column,
    false => cell.column,
  };

  void resolve() {
    final tableStyle = _written(table);
    for (var row = 0; row < _rowCount; row++) {
      final node = rows[row];
      final rowStyle = switch (node == DocumentArena.noNode) {
        true => null,
        false => _written(node),
      };
      _offerV(row, 0, tableStyle, 3, _tableRank, 0);
      _offerV(row, columns, tableStyle, 1, _tableRank, 0);
      if (rowStyle != null) {
        _offerV(row, 0, rowStyle, 3, _rowRank, row);
        _offerV(row, columns, rowStyle, 1, _rowRank, row);
      }
    }
    for (var column = 0; column < columns; column++) {
      _offerH(0, column, tableStyle, 0, _tableRank, 0);
      _offerH(_rowCount, column, tableStyle, 2, _tableRank, 0);
    }
    for (var row = 0; row < _rowCount; row++) {
      final node = rows[row];
      if (node == DocumentArena.noNode) continue;
      final rowStyle = _written(node);
      for (var column = 0; column < columns; column++) {
        _offerH(row, column, rowStyle, 0, _rowRank, row);
        _offerH(row + 1, column, rowStyle, 2, _rowRank, row);
      }
    }
    _offerGroups();
    _offerColumns();
    final ordered = [...cells]
      ..sort(
        (a, b) => switch (a.row != b.row) {
          true => a.row.compareTo(b.row),
          false => switch (rightToLeft) {
            true => _left(b).compareTo(_left(a)),
            false => _left(a).compareTo(_left(b)),
          },
        },
      );
    for (final (order, cell) in ordered.indexed) {
      final style = _written(cell.node);
      final left = _left(cell);
      final right = left + cell.span;
      final last = _lastRow(cell);
      for (var row = cell.row; row <= last; row++) {
        // The cell a tie goes to offers first: the left one, or in a table
        // that reads from the right, the right one.
        _offerV(row, left, style, 3, 0, order);
        _offerV(row, right, style, 1, 0, order);
      }
      for (var column = left; column < right; column++) {
        _offerH(cell.row, column, style, 0, 0, order);
        _offerH(last + 1, column, style, 2, 0, order);
      }
    }
  }

  /// The borders of row groups: left and right on each row of the group, top
  /// above its first row and bottom below its last.
  void _offerGroups() {
    var first = 0;
    while (first < _rowCount) {
      final node = groups[first];
      var last = first;
      while (last + 1 < _rowCount && groups[last + 1] == node) {
        last++;
      }
      if (node != DocumentArena.noNode && node != table) {
        final style = _written(node);
        for (var row = first; row <= last; row++) {
          _offerV(row, 0, style, 3, _groupRank, first);
          _offerV(row, columns, style, 1, _groupRank, first);
        }
        for (var column = 0; column < columns; column++) {
          _offerH(first, column, style, 0, _groupRank, first);
          _offerH(last + 1, column, style, 2, _groupRank, first);
        }
      }
      first = last + 1;
    }
  }

  /// The borders of `col` and `colgroup` boxes: left and right on each row
  /// along the columns they cover, top and bottom at the ends of them.
  void _offerColumns() {
    for (final box in columnBoxes) {
      final style = _written(box.node);
      final rank = switch (box.group) {
        true => _columnGroupRank,
        false => _columnRank,
      };
      final left = switch (rightToLeft) {
        true => columns - box.span - box.column,
        false => box.column,
      };
      final right = left + box.span;
      for (var row = 0; row < _rowCount; row++) {
        _offerV(row, left, style, 3, rank, left);
        _offerV(row, right, style, 1, rank, left);
      }
      for (var column = left; column < right; column++) {
        _offerH(0, column, style, 0, rank, left);
        _offerH(_rowCount, column, style, 2, rank, left);
      }
    }
  }

  int _lastRow(CollapseCell cell) {
    final last = cell.row + cell.rowSpan - 1;
    if (last >= _rowCount) return _rowCount - 1;
    return last;
  }

  void _offerV(
    int row,
    int line,
    ComputedStyle style,
    int side,
    int rank,
    int order,
  ) {
    final edge = _edgeOf(style, side, rank, order);
    if (edge == null) return;
    if (line < 0 || line > columns) return;
    _vertical[row][line] = _winner(_vertical[row][line], edge);
  }

  void _offerH(
    int line,
    int column,
    ComputedStyle style,
    int side,
    int rank,
    int order,
  ) {
    final edge = _edgeOf(style, side, rank, order);
    if (edge == null) return;
    if (line < 0 || line > _rowCount || column < 0 || column >= columns) {
      return;
    }
    _horizontal[line][column] = _winner(_horizontal[line][column], edge);
  }

  /// Which of two borders on one line is drawn: a hidden one, then the wider,
  /// then the style that shows the most, then the one of a cell over a row
  /// over the table; the one offered first keeps a tie.
  static _Edge _winner(_Edge? held, _Edge offered) {
    if (held == null) return offered;
    if (held.hidden) return held;
    if (offered.hidden) return offered;
    if (offered.width != held.width) {
      return switch (offered.width > held.width) {
        true => offered,
        false => held,
      };
    }
    final heldShows = _shows(held.style);
    final offeredShows = _shows(offered.style);
    if (offeredShows != heldShows) {
      return switch (offeredShows > heldShows) {
        true => offered,
        false => held,
      };
    }
    return switch (offered.rank < held.rank) {
      true => offered,
      false => held,
    };
  }

  static int _shows(int style) => switch (style) {
    Kw.doubleLine => 8,
    Kw.solid => 7,
    Kw.dashed => 6,
    Kw.dotted => 5,
    Kw.ridge => 4,
    Kw.outset => 3,
    Kw.groove => 2,
    Kw.inset => 1,
    _ => 0,
  };

  /// The widest of [edges], which is what a cell with several lines along
  /// a side draws.
  static _Edge? _widest(Iterable<_Edge?> edges) {
    _Edge? widest;
    for (final edge in edges) {
      if (edge == null) continue;
      if (widest == null || edge.width > widest.width) widest = edge;
    }
    return widest;
  }

  BorderSide? _half(_Edge? edge) {
    if (edge == null || edge.hidden) return null;
    return BorderSide(edge.width / 2, edge.source, edge.side);
  }

  /// The borders of the table itself: the half of each outer line outside
  /// the cells.
  List<BorderSide?> tableSides() => [
    _half(_widest(_horizontal.first)),
    _half(_widest([for (final line in _vertical) line.last])),
    _half(_widest(_horizontal.last)),
    _half(_widest([for (final line in _vertical) line.first])),
  ];

  /// The half of each line round [cell] that is inside it.
  List<BorderSide?> cellSides(CollapseCell cell) {
    final left = _left(cell);
    final right = left + cell.span;
    final last = _lastRow(cell);
    return [
      _half(
        _widest([for (var c = left; c < right; c++) _horizontal[cell.row][c]]),
      ),
      _half(
        _widest([for (var r = cell.row; r <= last; r++) _vertical[r][right]]),
      ),
      _half(
        _widest([for (var c = left; c < right; c++) _horizontal[last + 1][c]]),
      ),
      _half(
        _widest([for (var r = cell.row; r <= last; r++) _vertical[r][left]]),
      ),
    ];
  }

  /// The lines inside a cell that spans columns or rows, which no border
  /// crosses: vertical ones by row, horizontal ones by line.
  late final Set<int> _insideV = {
    for (final cell in cells)
      for (var row = cell.row; row <= _lastRow(cell); row++)
        for (var line = _left(cell) + 1; line < _left(cell) + cell.span; line++)
          row * (columns + 1) + line,
  };

  late final Set<int> _insideH = {
    for (final cell in cells)
      for (var line = cell.row + 1; line <= _lastRow(cell); line++)
        for (
          var column = _left(cell);
          column < _left(cell) + cell.span;
          column++
        )
          line * columns + column,
  };

  /// The edge drawn between columns [line] - 1 and [line] along [row].
  _Edge? _drawnV(int row, int line) {
    if (row < 0 || row >= _rowCount || line < 0 || line > columns) return null;
    if (_insideV.contains(row * (columns + 1) + line)) return null;
    final edge = _vertical[row][line];
    if (edge == null || edge.hidden || edge.width <= 0) return null;
    return edge;
  }

  /// The edge drawn between rows [line] - 1 and [line] over [column].
  _Edge? _drawnH(int line, int column) {
    if (line < 0 || line > _rowCount || column < 0 || column >= columns) {
      return null;
    }
    if (_insideH.contains(line * columns + column)) return null;
    final edge = _horizontal[line][column];
    if (edge == null || edge.hidden || edge.width <= 0) return null;
    return edge;
  }

  /// Whether [other] wins a corner over [edge]: wider, then of a style
  /// that shows more, then of a cell over a row and on to the table, then
  /// the first in reading order.
  static bool _beats(_Edge other, _Edge edge) {
    if (other.width != edge.width) return other.width > edge.width;
    final shows = _shows(other.style) - _shows(edge.style);
    if (shows != 0) return shows > 0;
    if (other.rank != edge.rank) return other.rank < edge.rank;
    return other.order < edge.order;
  }

  /// How far [edge] reaches past a corner whose crossing edges are
  /// [crossing]: through the corner, half the widest of them, when none
  /// wins over it, else short of it by as much.
  static double _reach(_Edge edge, List<_Edge?> crossing) {
    var widest = 0.0;
    var beaten = false;
    for (final other in crossing) {
      if (other == null) continue;
      widest = math.max(widest, other.width);
      if (_beats(other, edge)) beaten = true;
    }
    return switch (beaten) {
      true => -widest / 2,
      false => widest / 2,
    };
  }

  /// What a 3D style is drawn as on a collapsed line, as in Chrome: an
  /// inset line as a ridge, an outset one as a groove.
  static int _drawnStyle(int style) => switch (style) {
    Kw.inset => Kw.ridge,
    Kw.outset => Kw.groove,
    _ => style,
  };

  /// The color of [edge]: its own, even for a 3D style in `currentcolor`,
  /// which Chrome shades from light gray on a box but not on a collapsed
  /// line.
  static int _colorOf(_Edge edge) =>
      edge.source.numberOf(Prop.borderTopColor + edge.side).toInt();

  /// The grid lines [_placed] was last worked out on, and what it was.
  Float64List? _placedOn;
  List<CollapsedSegment>? _placed;

  /// Whether [lines] count as many columns and rows as this grid.
  bool fits(Float64List lines) =>
      lines.length == columns + _rowCount + 4 &&
      lines[0] == columns &&
      lines[1] == _rowCount;

  /// Every edge drawn, placed on the grid [lines]: the count of columns and
  /// of rows, the x of each line between columns from the left, then the y
  /// of each line between rows, from the table's border box; `null` when
  /// they do not fit this grid.
  List<CollapsedSegment>? segments(Float64List lines) {
    if (!fits(lines)) return null;
    double x(int line) => lines[2 + line];
    double y(int line) => lines[3 + columns + line];
    final out = <(_Edge, CollapsedSegment)>[];
    for (var row = 0; row < _rowCount; row++) {
      for (var line = 0; line <= columns; line++) {
        final edge = _drawnV(row, line);
        if (edge == null) continue;
        final start = _reach(edge, [
          _drawnH(row, line - 1),
          _drawnH(row, line),
        ]);
        final end = _reach(edge, [
          _drawnH(row + 1, line - 1),
          _drawnH(row + 1, line),
        ]);
        final left = x(line) - edge.width / 2;
        out.add((
          edge,
          CollapsedSegment(
            left,
            y(row) - start,
            left + edge.width,
            y(row + 1) + end,
            _drawnStyle(edge.style),
            _colorOf(edge),
            horizontal: false,
          ),
        ));
      }
    }
    for (var line = 0; line <= _rowCount; line++) {
      for (var column = 0; column < columns; column++) {
        final edge = _drawnH(line, column);
        if (edge == null) continue;
        final start = _reach(edge, [
          _drawnV(line - 1, column),
          _drawnV(line, column),
        ]);
        final end = _reach(edge, [
          _drawnV(line - 1, column + 1),
          _drawnV(line, column + 1),
        ]);
        final top = y(line) - edge.width / 2;
        out.add((
          edge,
          CollapsedSegment(
            x(column) - start,
            top,
            x(column + 1) + end,
            top + edge.width,
            _drawnStyle(edge.style),
            _colorOf(edge),
            horizontal: true,
          ),
        ));
      }
    }
    // Where two edges run through a corner, the one painted last shows: of
    // one box, its sides in the order start, top, end, bottom, as Chrome
    // paints a cell's.
    int sideOrder(_Edge edge) => switch ((edge.side, rightToLeft)) {
      (0, _) => 1,
      (2, _) => 3,
      (3, false) || (1, true) => 0,
      _ => 2,
    };
    out.sort((first, second) {
      final (a, _) = first;
      final (b, _) = second;
      if (a.rank != b.rank) return a.rank.compareTo(b.rank);
      if (a.order != b.order) return a.order.compareTo(b.order);
      return sideOrder(a).compareTo(sideOrder(b));
    });
    return [for (final (_, segment) in out) segment];
  }
}
