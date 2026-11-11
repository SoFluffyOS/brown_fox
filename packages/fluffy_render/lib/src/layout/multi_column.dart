import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/laid_paragraph.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';
import 'package:fluffy_render/src/layout/line_geometry.dart';

/// The columns of a multi-column container: how many and how wide.
typedef ColumnBox = ({int count, double width, double gap});

/// CSS multi-column layout for a block container whose content is laid out
/// at the width of one column and then shared out between the columns,
/// balanced to the shortest height that holds it. Content breaks between
/// the container's children and between the lines of its paragraphs, a
/// paragraph's lines going on at the top of the next column, as Chrome
/// fragments them; a child block is kept whole.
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

  /// Moves the content of [node], laid out in one column from [top] down
  /// [flowHeight] tall, into [columns] balanced columns and returns their
  /// height: the shortest that holds the content, starting from an even
  /// share of that height, the last child's margin in it, as Chrome
  /// balances them. With [fillHeight], as `column-fill: auto` asks, each
  /// column is filled in turn to that height instead.
  static double balance(
    LayoutEngine engine,
    int node,
    double top,
    ColumnBox columns, {
    double flowHeight = 0,
    double? fillHeight,
  }) {
    // The pieces that may go to different columns: boxes, the lines of
    // paragraphs, and the boxes of a paragraph of nothing but boxes, each
    // on its own; a plain block's own pieces stand in for it.
    final pieces = <_Piece>[];
    final wrappers = <_Wrapper>[];
    _collect(engine, node, 0, pieces, wrappers);
    if (pieces.isEmpty) return 0;
    final tops = [for (final piece in pieces) piece.top];
    final bottoms = [
      for (final piece in pieces) math.max(piece.top, piece.bottom),
    ];
    // A block's top edge goes with its first piece and its bottom edge with
    // its last.
    for (final wrapper in wrappers) {
      final boxTop = wrapper.offset + engine.y(wrapper.box);
      final boxBottom = boxTop + engine.height(wrapper.box);
      tops[wrapper.first] = math.min(tops[wrapper.first], boxTop);
      bottoms[wrapper.end - 1] = math.max(bottoms[wrapper.end - 1], boxBottom);
    }
    var tallest = 0.0;
    for (var index = 0; index < pieces.length; index++) {
      tallest = math.max(tallest, bottoms[index] - tops[index]);
    }
    final total = math.max(bottoms.fold(top, math.max) - top, flowHeight);
    // The shortest column height that fits the content in the columns there
    // are, to a tenth of a pixel.
    var low = math.max(tallest, total / columns.count);
    var high = math.max(low, total);
    // Filled in turn, a column is as tall as the height given, or the
    // whole content where that is more.
    if (fillHeight != null) {
      low = math.max(math.min(fillHeight, total), tallest);
      high = low;
    }
    final searches = fillHeight == null;
    if (searches &&
        _starts(pieces, tops, bottoms, top, low).length > columns.count) {
      while (high - low > 0.1) {
        final middle = (low + high) / 2;
        final fits =
            _starts(pieces, tops, bottoms, top, middle).length <= columns.count;
        switch (fits) {
          case true:
            high = middle;
          case false:
            low = middle;
        }
      }
      // The columns are as tall as the tallest one the search ended with
      // needs, not a hair taller as the search left it.
      low = _tallestColumn(
        tops,
        bottoms,
        top,
        _starts(pieces, tops, bottoms, top, high),
      );
    }
    final starts = _starts(pieces, tops, bottoms, top, low);
    var column = 0;
    var columnTop = top;
    var height = 0.0;
    final moved = <InlineRun>{};
    // How far each line of a paragraph split between columns moves: across
    // and down, two numbers a line.
    final lineMoves = <InlineRun, Float64List>{};
    final placed = Float64List(pieces.length * 2);
    for (var index = 0; index < pieces.length; index++) {
      final opensColumn =
          index > 0 &&
          column < columns.count - 1 &&
          column + 1 < starts.length &&
          starts[column + 1] == index;
      if (opensColumn) {
        column++;
        columnTop = tops[index];
      }
      final dx = column * (columns.width + columns.gap);
      final dy = top - columnTop;
      placed[index * 2] = dx;
      placed[index * 2 + 1] = dy;
      height = math.max(height, bottoms[index] - columnTop);
      if (dx == 0 && dy == 0) continue;
      switch (pieces[index]) {
        case _Piece(box: final box) when box >= 0:
          engine.setPosition(box, engine.x(box) + dx, engine.y(box) + dy);
        case _Piece(run: final run?, atomic: final atomic) when atomic >= 0:
          run.atomicOffsets[atomic * 2] += dx;
          run.atomicOffsets[atomic * 2 + 1] += dy;
          moved.add(run);
        case _Piece(run: final run?, line: final line) when line >= 0:
          final moves = lineMoves[run] ??= Float64List(
            (_linesOf(engine, run)?.count ?? 0) * 2,
          );
          if (line * 2 + 1 < moves.length) {
            moves[line * 2] = dx;
            moves[line * 2 + 1] = dy;
          }
        case _Piece(run: final run?):
          run
            ..x += dx
            ..y += dy;
          moved.add(run);
        case _Piece(slices: true, boxes: final boxes, runs: final runs):
          // A slice carries what starts in it, inside its block.
          for (final box in boxes) {
            engine.setPosition(box, engine.x(box) + dx, engine.y(box) + dy);
          }
          for (final run in runs) {
            run
              ..x += dx
              ..y += dy;
            moved.add(run);
          }
        case _:
          break;
      }
    }
    for (final MapEntry(key: run, value: moves) in lineMoves.entries) {
      _splitLines(engine, run, moves);
      moved.add(run);
    }
    for (final run in moved) {
      engine.inline.placeRun(run);
    }
    // A plain block split between columns spans the pieces of it, as the
    // fragments of a box are told as one.
    for (final wrapper in wrappers.reversed) {
      _span(engine, wrapper, tops, bottoms, placed, top, low);
    }
    return math.max(height, low);
  }

  /// Adds the pieces of the content of [node], whose top is [offset] below
  /// the container's, to [pieces], and each plain block whose pieces were
  /// added in its place to [wrappers].
  static void _collect(
    LayoutEngine engine,
    int node,
    double offset,
    List<_Piece> pieces,
    List<_Wrapper> wrappers,
  ) {
    final store = engine.store;
    final items = store.paintItems[node];
    if (items == null || items.isEmpty) return;
    final runs = store.runs[node];
    for (final item in items) {
      if (item >= 0) {
        final y = offset + engine.y(item);
        if (_splits(engine, item)) {
          final first = pieces.length;
          _collect(engine, item, y, pieces, wrappers);
          if (pieces.length > first) {
            wrappers.add(_Wrapper(item, first, pieces.length, offset));
            continue;
          }
        }
        // A block with no lines or children to break between, or of a set
        // height, is sliced where a column ends, as Chrome slices it.
        if (_slices(engine, item)) {
          final first = pieces.length;
          _addSlices(engine, item, y, pieces);
          wrappers.add(_Wrapper(item, first, pieces.length, offset));
          continue;
        }
        pieces.add(_Piece.box(item, y, y + engine.height(item)));
        continue;
      }
      final run = runs?[-1 - item];
      if (run == null) continue;
      if (_holdsOnlyBoxes(engine, run)) {
        for (var index = 0; index < run.atomics.length; index++) {
          final atomic = run.atomics[index];
          final y = offset + engine.y(atomic) - store.marginTop[atomic];
          final bottom =
              offset +
              engine.y(atomic) +
              engine.height(atomic) +
              store.marginBottom[atomic];
          pieces.add(_Piece.atomic(run, index, y, bottom));
        }
        continue;
      }
      final lines = _linesOf(engine, run);
      if (lines == null || lines.count < 2) {
        final y = offset + run.y;
        pieces.add(_Piece.run(run, y, y + run.height));
        continue;
      }
      for (var line = 0; line < lines.count; line++) {
        final lineTop = offset + run.y + lines.topOf(line);
        pieces.add(
          _Piece.line(
            run,
            line,
            lineTop,
            lineTop + lines.heightOf(line),
            lineCount: lines.count,
          ),
        );
      }
    }
  }

  /// Whether the child [box] of a multi-column container's content is a
  /// block whose lines and children can go to different columns, its
  /// background and border sliced between them: in flow, cutting nothing
  /// off, not turned, and of no set height.
  static bool _splits(LayoutEngine engine, int box) {
    if (!engine.arena.isElement(box)) return false;
    final style = engine.style(box);
    if (style.display != Kw.block && style.display != Kw.listItem) {
      return false;
    }
    if (style.isFloat || style.isOutOfFlow) return false;
    if (style.position == Kw.relative || style.position == Kw.sticky) {
      return false;
    }
    if (style.keywordOf(Prop.overflowX) != Kw.visible ||
        style.keywordOf(Prop.overflowY) != Kw.visible) {
      return false;
    }
    if (style.rawAtom(Prop.transform) >= 0) return false;
    // A block of a set height keeps it, which its lines cannot tell.
    final sized =
        !style.isAuto(Prop.height) ||
        style.kindOf(Prop.minHeight) == ValueKind.length ||
        style.kindOf(Prop.maxHeight) == ValueKind.length;
    if (sized) return false;
    // A box asked to stay whole in a column stays whole.
    final breakInside = style.rawAtom(Prop.breakInside);
    if (breakInside >= 0) {
      final keyword = engine.arena.atoms.resolve(breakInside).trim();
      if (keyword == 'avoid' || keyword == 'avoid-column') return false;
    }
    return MultiColumn.of(style, engine.width(box)) == null;
  }

  /// Whether the child [box] of a multi-column container's content is a
  /// block that may be sliced between columns at any height: in flow,
  /// cutting nothing off, not turned, not a picture or a control, not
  /// asked to stay whole, and taller than one slice.
  static bool _slices(LayoutEngine engine, int box) {
    if (!engine.arena.isElement(box)) return false;
    final style = engine.style(box);
    if (style.display != Kw.block && style.display != Kw.listItem) {
      return false;
    }
    if (style.isFloat || style.isOutOfFlow) return false;
    if (style.position == Kw.relative || style.position == Kw.sticky) {
      return false;
    }
    if (style.keywordOf(Prop.overflowX) != Kw.visible ||
        style.keywordOf(Prop.overflowY) != Kw.visible) {
      return false;
    }
    if (style.rawAtom(Prop.transform) >= 0) return false;
    final breakInside = style.rawAtom(Prop.breakInside);
    if (breakInside >= 0) {
      final keyword = engine.arena.atoms.resolve(breakInside).trim();
      if (keyword == 'avoid' || keyword == 'avoid-column') return false;
    }
    if (engine.height(box) <= _sliceStep) return false;
    if (MultiColumn.of(style, engine.width(box)) != null) return false;
    return engine.measureReplaced(box, style) == null;
  }

  /// The thinnest slice a sliced block is cut into, the sixty-fourth of a
  /// pixel Chrome lays boxes out in.
  static const double _sliceStep = 1 / 64;

  /// The most slices one block is cut into; a taller one is cut coarser.
  static const int _mostSlices = 16000;

  /// Adds [box], whose top is [y] below the container's, to [pieces] as
  /// slices that may go to different columns: thin ones down its height,
  /// but none cutting through a child or a paragraph of it, each of which
  /// goes with the slice it starts in.
  static void _addSlices(
    LayoutEngine engine,
    int box,
    double y,
    List<_Piece> pieces,
  ) {
    final store = engine.store;
    final height = engine.height(box);
    final runs = store.runs[box];
    // What the box holds, as the stretch of its height each takes.
    final solids = <(double, double, int, InlineRun?)>[];
    for (final item in store.paintItems[box] ?? const <int>[]) {
      if (item >= 0) {
        final top = engine.y(item);
        solids.add((top, top + engine.height(item), item, null));
        continue;
      }
      final run = runs?[-1 - item];
      if (run == null) continue;
      solids.add((run.y, run.y + run.height, -1, run));
    }
    final step = math.max(_sliceStep, height / _mostSlices);
    final cuts = <double>[0];
    for (var at = step; at < height - step / 2; at += step) {
      final inside = solids.any(
        (solid) => solid.$1 < at - 0.001 && at < solid.$2 - 0.001,
      );
      if (!inside) cuts.add(at);
    }
    cuts.add(height);
    for (var index = 0; index + 1 < cuts.length; index++) {
      final top = cuts[index];
      final bottom = cuts[index + 1];
      final last = index + 2 == cuts.length;
      // A child goes with the slice its top is in.
      bool starts(double solidTop) =>
          (solidTop >= top || index == 0) && (solidTop < bottom || last);
      pieces.add(
        _Piece.slice(
          y + top,
          y + bottom,
          boxes: [
            for (final solid in solids)
              if (solid.$3 >= 0 && starts(solid.$1)) solid.$3,
          ],
          runs: [
            for (final solid in solids)
              if (solid.$4 != null && starts(solid.$1)) ?solid.$4,
          ],
        ),
      );
    }
  }

  /// Sets the box of [wrapper] to span where its pieces were put, as moved
  /// by [placed], two numbers a piece: its left edge in the first column it
  /// stands in, as wide as the columns it takes; down one column from its
  /// first piece's top to its last's bottom, and split between columns as
  /// tall as the columns [height] from their [top], as Chrome tells the
  /// fragments of a box as one.
  static void _span(
    LayoutEngine engine,
    _Wrapper wrapper,
    List<double> tops,
    List<double> bottoms,
    Float64List placed,
    double top,
    double height,
  ) {
    final box = wrapper.box;
    final firstX = placed[wrapper.first * 2];
    final firstY = placed[wrapper.first * 2 + 1];
    var alike = true;
    var minX = double.infinity;
    var maxX = double.negativeInfinity;
    var minY = double.infinity;
    var maxY = double.negativeInfinity;
    for (var index = wrapper.first; index < wrapper.end; index++) {
      final dx = placed[index * 2];
      final dy = placed[index * 2 + 1];
      if (dx != firstX || dy != firstY) alike = false;
      minX = math.min(minX, dx);
      maxX = math.max(maxX, dx);
      minY = math.min(minY, tops[index] + dy);
      maxY = math.max(maxY, bottoms[index] + dy);
    }
    if (alike && firstX == 0 && firstY == 0) return;
    final width = engine.width(box);
    // Kept whole in one column, it moves with its pieces as it is; split,
    // it spans the columns it takes, as tall as they are.
    final (x, y, spanWidth, spanHeight) = switch (alike) {
      true => (
        engine.x(box) + firstX,
        engine.y(box) + firstY,
        width,
        engine.height(box),
      ),
      false => (
        engine.x(box) + minX,
        math.min(minY, top) - wrapper.offset,
        width + (maxX - minX),
        math.max(maxY, top + height) - math.min(minY, top),
      ),
    };
    // Its own children stand where they were put, whatever it moves by.
    final shiftX = x - engine.x(box);
    final shiftY = y - engine.y(box);
    if (!alike) {
      engine.store.fragments[box] = _fragments(
        wrapper,
        tops,
        bottoms,
        placed,
        top,
        height,
        left: engine.x(box) - x,
        down: -wrapper.offset - y,
        width: width,
      );
    }
    engine.setPosition(box, x, y);
    engine.setSize(box, spanWidth, spanHeight);
    engine.store
      ..cacheFlags[box] &= ~LayoutStore.cacheValid
      ..escapes[box] |= LayoutStore.escapesUnordered
      ..overflowRight[box] = spanWidth
      ..overflowBottom[box] = spanHeight;
    final store = engine.store;
    final runs = store.runs[box];
    for (final item in store.paintItems[box] ?? const <int>[]) {
      if (item >= 0) {
        engine.setPosition(
          item,
          engine.x(item) - shiftX,
          engine.y(item) - shiftY,
        );
        continue;
      }
      final run = runs?[-1 - item];
      if (run == null) continue;
      run
        ..x -= shiftX
        ..y -= shiftY;
      engine.inline.placeRun(run);
    }
  }

  /// The pieces the box of [wrapper] is split into, one a column it takes:
  /// across where its pieces there were put, [width] wide; down from its
  /// top in its first column, or the columns' [top], to its bottom in its
  /// last, or the columns' [height] below their top. Each is measured from
  /// the box's new corner, [left] across and [down] down from where the
  /// container's columns start.
  static Float64List _fragments(
    _Wrapper wrapper,
    List<double> tops,
    List<double> bottoms,
    Float64List placed,
    double top,
    double height, {
    required double left,
    required double down,
    required double width,
  }) {
    final out = <double>[];
    var index = wrapper.first;
    while (index < wrapper.end) {
      final dx = placed[index * 2];
      var last = index;
      while (last + 1 < wrapper.end && placed[(last + 1) * 2] == dx) {
        last++;
      }
      final fragmentTop = switch (index == wrapper.first) {
        true => tops[index] + placed[index * 2 + 1],
        false => top,
      };
      final fragmentBottom = switch (last == wrapper.end - 1) {
        true => bottoms[last] + placed[last * 2 + 1],
        false => top + height,
      };
      out.addAll([
        left + dx,
        fragmentTop + down,
        width,
        fragmentBottom - fragmentTop,
      ]);
      index = last + 1;
    }
    return Float64List.fromList(out);
  }

  /// How tall the tallest column is with the columns starting at the
  /// pieces of [starts], each from the top of its first piece, the first
  /// from [top].
  static double _tallestColumn(
    List<double> tops,
    List<double> bottoms,
    double top,
    List<int> starts,
  ) {
    var tallest = 0.0;
    for (var column = 0; column < starts.length; column++) {
      final columnTop = switch (column) {
        0 => top,
        _ => tops[starts[column]],
      };
      final end = switch (column + 1 < starts.length) {
        true => starts[column + 1],
        false => bottoms.length,
      };
      for (var index = starts[column]; index < end; index++) {
        tallest = math.max(tallest, bottoms[index] - columnTop);
      }
    }
    return tallest;
  }

  /// The pieces that start each column for columns [height] tall from
  /// [top]: a column takes pieces while they fit, and a paragraph leaves at
  /// least two lines at the foot of a column and takes at least two to the
  /// next, as `orphans` and `widows` ask by default, unless that leaves a
  /// column empty.
  static List<int> _starts(
    List<_Piece> pieces,
    List<double> tops,
    List<double> bottoms,
    double top,
    double height,
  ) {
    const orphans = 2;
    const widows = 2;
    final starts = [0];
    var columnTop = top;
    var index = 1;
    while (index < pieces.length) {
      if (bottoms[index] - columnTop <= height + 0.01) {
        index++;
        continue;
      }
      var at = index;
      final piece = pieces[at];
      if (piece.line >= 0) {
        final count = piece.lineCount;
        final first = at - piece.line;
        // Too few lines left behind: the paragraph goes on whole.
        if (piece.line < orphans) at = first;
        // Too few lines taken on: more of them go, if enough stay.
        final after = count - piece.line;
        if (at != first && after < widows) {
          final back = at - (widows - after);
          at = switch (back - first >= orphans) {
            true => back,
            false => first,
          };
        }
        if (at <= starts.last) at = index;
      }
      starts.add(at);
      columnTop = tops[at];
      index = at + 1;
    }
    return starts;
  }

  /// The lines of [run] as laid out, or `null` when its paragraph keeps no
  /// line geometry.
  static LineGeometry? _linesOf(LayoutEngine engine, InlineRun run) =>
      switch (engine.inline.paragraphFor(run)) {
        final LaidParagraph laid => laid.lines,
        _ => null,
      };

  /// Moves each line of [run] across and down by [moves], two numbers a
  /// line, with the boxes that stand on it, and has its paragraph built
  /// again with its lines so: lines all moving alike move the run.
  static void _splitLines(
    LayoutEngine engine,
    InlineRun run,
    Float64List moves,
  ) {
    final lines = _linesOf(engine, run);
    if (lines == null || moves.length != lines.count * 2) return;
    final count = lines.count;
    var alike = true;
    for (var line = 1; line < count && alike; line++) {
      alike = moves[line * 2] == moves[0] && moves[line * 2 + 1] == moves[1];
    }
    if (alike) {
      run
        ..x += moves[0]
        ..y += moves[1];
      return;
    }
    // Boxes and pictures on a line move with it.
    void shift(List<double> offsets, int stride, int length) {
      for (var index = 0; index < length; index++) {
        final top = offsets[index * stride + 1];
        final line = lines.lineAt(top + 0.01).clamp(0, count - 1);
        offsets[index * stride] += moves[line * 2];
        offsets[index * stride + 1] += moves[line * 2 + 1];
      }
    }

    shift(run.atomicOffsets, 2, run.atomics.length);
    shift(run.brokenOffsets, 4, run.brokenImages.length);
    shift(run.outOfFlowOffsets, 2, run.outOfFlow.length);
    var bottom = 0.0;
    var highest = 0.0;
    for (var line = 0; line < count; line++) {
      final moved = lines.topOf(line) + moves[line * 2 + 1];
      highest = math.min(highest, moved);
      bottom = math.max(bottom, moved + lines.heightOf(line));
    }
    run
      ..extentTop = highest
      ..baseline += moves[1]
      ..lastBaseline += moves[(count - 1) * 2 + 1]
      ..height = bottom;
    final plan = Float64List(count * 2);
    var before = 0.0;
    for (var line = 0; line < count; line++) {
      plan[line * 2] = moves[line * 2];
      plan[line * 2 + 1] = moves[line * 2 + 1] - before;
      before = moves[line * 2 + 1];
    }
    run.columnPlan = plan;
    engine.inline.forget(run);
    // Its block is laid out again before it is balanced again, so the lines
    // are shared out from where one column puts them; until then its runs
    // and children are out of the order the painter's early exit needs.
    engine.store
      ..cacheFlags[run.block] &= ~LayoutStore.cacheValid
      ..escapes[run.block] |= LayoutStore.escapesUnordered;
  }

  /// Whether [run] holds boxes and white space only, so its boxes can go to
  /// different columns while its empty text stays.
  static bool _holdsOnlyBoxes(LayoutEngine engine, InlineRun run) {
    if (run.atomics.isEmpty || run.brokenImages.isNotEmpty) return false;
    for (final item in run.items) {
      if (run.atomics.contains(item)) continue;
      if (engine.isBlankText(item)) continue;
      return false;
    }
    return true;
  }
}

/// A piece of a multi-column container's content: a box, a paragraph, one
/// line of a paragraph, or one box of a paragraph of boxes.
final class _Piece {
  _Piece.box(this.box, this.top, this.bottom)
    : run = null,
      atomic = -1,
      line = -1,
      lineCount = 0,
      slices = false,
      boxes = const [],
      runs = const [];
  _Piece.run(InlineRun this.run, this.top, this.bottom)
    : box = -1,
      atomic = -1,
      line = -1,
      lineCount = 0,
      slices = false,
      boxes = const [],
      runs = const [];
  _Piece.atomic(InlineRun this.run, this.atomic, this.top, this.bottom)
    : box = -1,
      line = -1,
      lineCount = 0,
      slices = false,
      boxes = const [],
      runs = const [];
  _Piece.line(
    InlineRun this.run,
    this.line,
    this.top,
    this.bottom, {
    required this.lineCount,
  }) : box = -1,
       atomic = -1,
       slices = false,
       boxes = const [],
       runs = const [];
  _Piece.slice(
    this.top,
    this.bottom, {
    required this.boxes,
    required this.runs,
  }) : box = -1,
       run = null,
       atomic = -1,
       line = -1,
       lineCount = 0,
       slices = true;

  final int box;
  final InlineRun? run;
  final int atomic;

  /// The line of [run] this piece is, or -1, and how many lines the run
  /// has.
  final int line;
  final int lineCount;
  final double top;
  final double bottom;

  /// Whether this piece is a slice of a block, and the children and
  /// paragraphs of that block that start in it.
  final bool slices;
  final List<int> boxes;
  final List<InlineRun> runs;
}

/// A plain block whose pieces stand in for it among a multi-column
/// container's: those from [first] up to [end], its parent's top [offset]
/// below the container's.
final class _Wrapper {
  _Wrapper(this.box, this.first, this.end, this.offset);

  final int box;
  final int first;
  final int end;
  final double offset;
}
