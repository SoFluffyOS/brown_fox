import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/laid_paragraph.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';
import 'package:fluffy_render/src/layout/line_geometry.dart';

/// The columns of a multi-column container: how many and how wide, and
/// whether they run from the right, as they do right to left.
typedef ColumnBox = ({int count, double width, double gap, bool rtl});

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
    return (
      count: count,
      width: columnWidth,
      gap: gap,
      rtl: style.keywordOf(Prop.direction) == Kw.rtl,
    );
  }

  /// Moves the content of [node], laid out in one column from [top] down
  /// [flowHeight] tall, into [columns] balanced columns and returns their
  /// height: the shortest that holds the content, starting from an even
  /// share of that height, the last child's margin in it, as Chrome
  /// balances them. With [fillHeight], as `column-fill: auto` asks, each
  /// column is filled in turn to that height instead. A child with
  /// `column-span: all` stands across the columns between rows of them,
  /// each balanced on its own: the row before it keeps no bottom margin,
  /// its own margins stand between it and the rows, and the next row's
  /// first child keeps its top margin, as Chrome stacks them. Each row
  /// laid adds its top, height and the number of columns it put content in
  /// to [rows]. The last row's columns are no taller than what is left of
  /// [limitHeight], the height the box has; what they cannot hold goes on in
  /// more columns past the box, as it does when they are filled in turn.
  static double balance(
    LayoutEngine engine,
    int node,
    double top,
    ColumnBox columns, {
    double flowHeight = 0,
    double? fillHeight,
    double? limitHeight,
    List<double>? rows,
  }) {
    // The pieces that may go to different columns: boxes, the lines of
    // paragraphs, and the boxes of a paragraph of nothing but boxes, each
    // on its own; a plain block's own pieces stand in for it.
    final pieces = <_Piece>[];
    final wrappers = <_Wrapper>[];
    final spanners = <int>[];
    final childAt = <int, int>{};
    _collect(
      engine,
      node,
      0,
      pieces,
      wrappers,
      spanners: spanners,
      childAt: childAt,
    );
    if (pieces.isEmpty) return 0;
    if (spanners.isEmpty) {
      return _balanceRow(
        engine,
        pieces,
        wrappers,
        top,
        top,
        columns,
        flowHeight: flowHeight,
        fillHeight: fillHeight,
        limitHeight: limitHeight,
        rows: rows,
      );
    }
    final store = engine.store;
    var place = top;
    var flowTop = top;
    var start = 0;
    for (var at = 0; at <= spanners.length; at++) {
      final last = at == spanners.length;
      final end = switch (last) {
        true => pieces.length,
        false => spanners[at],
      };
      if (end > start) {
        final rowWrappers = [
          for (final wrapper in wrappers)
            if (wrapper.first >= start && wrapper.end <= end)
              _Wrapper(
                wrapper.box,
                wrapper.first - start,
                wrapper.end - start,
                wrapper.offset,
              ),
        ];
        place += _balanceRow(
          engine,
          pieces.sublist(start, end),
          rowWrappers,
          flowTop,
          place,
          columns,
          flowHeight: switch (last) {
            true => math.max(0.0, flowHeight - (flowTop - top)),
            false => 0.0,
          },
          fillHeight: switch ((last, fillHeight)) {
            (true, final fill?) => math.max(0.0, fill - (place - top)),
            _ => null,
          },
          limitHeight: switch ((last, limitHeight)) {
            (true, final limit?) => math.max(0.0, limit - (place - top)),
            _ => null,
          },
          rows: rows,
        );
      }
      if (last) break;
      final spanner = pieces[end].box;
      final y = place + store.marginTop[spanner];
      engine.setPosition(spanner, engine.x(spanner), y);
      place = y + engine.height(spanner) + store.marginBottom[spanner];
      start = end + 1;
      if (start < pieces.length) {
        flowTop = switch (childAt[start]) {
          final child? => engine.y(child) - store.marginTop[child],
          null => pieces[start].top,
        };
      }
    }
    return place - top;
  }

  /// Whether [style] asks its box to stand across the columns of the
  /// multi-column container it is a child of: `column-span: all` on a box
  /// in the flow.
  static bool spans(ComputedStyle style) =>
      style.keywordOf(Prop.columnSpan) == Kw.all &&
      !style.isFloat &&
      !style.isOutOfFlow;

  /// [pieces] of one row of columns, laid out in one column from [top],
  /// shared out between [columns] balanced columns placed from [placeTop];
  /// returns their height, which [rows] takes with the top and the number
  /// of columns that took content.
  static double _balanceRow(
    LayoutEngine engine,
    List<_Piece> rowPieces,
    List<_Wrapper> rowWrappers,
    double top,
    double placeTop,
    ColumnBox columns, {
    required double flowHeight,
    required double? fillHeight,
    double? limitHeight,
    List<double>? rows,
  }) {
    var pieces = rowPieces;
    var wrappers = rowWrappers;
    var tops = [for (final piece in pieces) piece.top];
    var bottoms = [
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
    // The tallest piece a column must take whole; a stretch of a sliced
    // block goes a step at a time.
    var tallest = 0.0;
    for (var index = 0; index < pieces.length; index++) {
      final whole = switch (pieces[index].step > 0) {
        true => pieces[index].step,
        false => bottoms[index] - tops[index],
      };
      tallest = math.max(tallest, whole);
    }
    // A paragraph is cut no finer than its orphans at its head and its
    // widows at its foot allow, as Chrome cuts it: the columns hold the
    // taller of those runs of lines.
    var uncut = 0.0;
    for (var index = 0; index < pieces.length; index++) {
      final piece = pieces[index];
      if (piece.line != 0) continue;
      final count = piece.lineCount;
      final head = math.min(piece.orphans, count);
      // The first column holds what stands above its first piece too.
      final from = switch (index) {
        0 => math.min(top, tops[index]),
        _ => tops[index],
      };
      uncut = math.max(uncut, bottoms[index + head - 1] - from);
      final foot = math.min(piece.widows, count - 1);
      if (foot <= 0) continue;
      final last = index + count - 1;
      uncut = math.max(uncut, bottoms[last] - tops[last - foot + 1]);
    }
    final total = math.max(bottoms.fold(top, math.max) - top, flowHeight);
    // The shortest column height that fits the content in the columns there
    // are, to a tenth of a pixel.
    final even = math.max(tallest, total / columns.count);
    var low = math.max(even, uncut);
    var high = math.max(low, total);
    // Filled in turn, a column is as tall as the height given, or the
    // whole content where that is more.
    if (fillHeight != null) {
      low = math.max(math.min(fillHeight, total), tallest);
      high = low;
    }
    final searches = fillHeight == null;
    final fitsAtLow =
        _cutStarts(pieces, tops, bottoms, top, low).length <= columns.count;
    // Raised to hold a paragraph's uncut lines, the columns are as tall as
    // the tallest one then needs, no shorter than an even share.
    if (searches && fitsAtLow && uncut > even) {
      low = math.max(
        even,
        _tallestCut(
          tops,
          bottoms,
          top,
          _cutStarts(pieces, tops, bottoms, top, low),
        ),
      );
    }
    if (searches && !fitsAtLow) {
      while (high - low > 0.1) {
        final middle = (low + high) / 2;
        final fits =
            _cutStarts(pieces, tops, bottoms, top, middle).length <=
            columns.count;
        switch (fits) {
          case true:
            high = middle;
          case false:
            low = middle;
        }
      }
      // The columns are as tall as the tallest one the search ended with
      // needs, not a hair taller as the search left it.
      low = _tallestCut(
        tops,
        bottoms,
        top,
        _cutStarts(pieces, tops, bottoms, top, high),
      );
    }
    // Columns filled in turn, or balanced taller than the box, go on past
    // it in more columns, as tall as the box.
    var overflows = fillHeight != null;
    if (fillHeight == null && limitHeight != null && low > limitHeight + 0.01) {
      low = math.max(limitHeight, tallest);
      overflows = true;
    }
    // The stretches of sliced blocks the columns start inside of are cut
    // into pieces of their own there, which the columns then take whole.
    final cut = _materialize(
      pieces,
      tops,
      bottoms,
      wrappers,
      _cutStarts(pieces, tops, bottoms, top, low),
    );
    pieces = cut.pieces;
    tops = cut.tops;
    bottoms = cut.bottoms;
    wrappers = cut.wrappers;
    final starts = cut.starts;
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
          (overflows || column < columns.count - 1) &&
          column + 1 < starts.length &&
          starts[column + 1] == index;
      if (opensColumn) {
        column++;
        columnTop = tops[index];
      }
      // Right to left, the first column stands at the right.
      final place = switch (columns.rtl) {
        true => columns.count - 1 - column,
        false => column,
      };
      final dx = place * (columns.width + columns.gap);
      final dy = placeTop - columnTop;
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
      _span(engine, wrapper, tops, bottoms, placed, placeTop, low);
    }
    final rowHeight = math.max(height, low);
    rows?.addAll([placeTop, rowHeight, column + 1.0]);
    return rowHeight;
  }

  /// Adds the pieces of the content of [node], whose top is [offset] below
  /// the container's, to [pieces], each plain block whose pieces were added
  /// in its place to [wrappers], and, at the container's own level, the
  /// index of the piece of each child that spans the columns to [spanners]
  /// and the child each index starts to [childAt].
  static void _collect(
    LayoutEngine engine,
    int node,
    double offset,
    List<_Piece> pieces,
    List<_Wrapper> wrappers, {
    List<int>? spanners,
    Map<int, int>? childAt,
  }) {
    final store = engine.store;
    final items = store.paintItems[node];
    if (items == null || items.isEmpty) return;
    final runs = store.runs[node];
    for (final item in items) {
      if (item >= 0) {
        final y = offset + engine.y(item);
        childAt?[pieces.length] = item;
        if (spanners != null &&
            engine.arena.isElement(item) &&
            spans(engine.style(item))) {
          spanners.add(pieces.length);
          pieces.add(_Piece.box(item, y, y + engine.height(item)));
          continue;
        }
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
      final paragraph = engine.style(run.block);
      final orphans = math.max(1, paragraph.numberOf(Prop.orphans).toInt());
      final widows = math.max(1, paragraph.numberOf(Prop.widows).toInt());
      for (var line = 0; line < lines.count; line++) {
        final lineTop = offset + run.y + lines.topOf(line);
        pieces.add(
          _Piece.line(
            run,
            line,
            lineTop,
            lineTop + lines.heightOf(line),
            lineCount: lines.count,
            orphans: orphans,
            widows: widows,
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
  /// slices that may go to different columns, cut at whole steps down its
  /// height: a piece for each child or paragraph of it, or for those that
  /// overlap, which goes whole and carries them, and between them a
  /// stretch a column may end in at any step.
  static void _addSlices(
    LayoutEngine engine,
    int box,
    double y,
    List<_Piece> pieces,
  ) {
    final store = engine.store;
    final height = engine.height(box);
    final runs = store.runs[box];
    final step = math.max(_sliceStep, height / _mostSlices);
    // The last step a cut may fall at, half a step short of the bottom.
    final lastStep = ((height - step / 2) / step).ceil() - 1;
    double at(int index) => switch (index > lastStep) {
      true => height,
      false => index * step,
    };
    // What the box holds, as the steps it spans: from the last step at or
    // above its top to the first at or below its bottom.
    final solids = <_Solid>[];
    void hold(double solidTop, double solidBottom, int child, InlineRun? run) {
      final first = math.min(
        math.max(0, ((solidTop + 0.001) / step).floor()),
        math.max(0, lastStep),
      );
      final last = math.max(
        first + 1,
        ((solidBottom - 0.001) / step).ceil(),
      );
      solids.add(_Solid(first, last, child, run));
    }

    for (final item in store.paintItems[box] ?? const <int>[]) {
      if (item >= 0) {
        final top = engine.y(item);
        hold(top, top + engine.height(item), item, null);
        continue;
      }
      final run = runs?[-1 - item];
      if (run == null) continue;
      hold(run.y, run.y + run.height, -1, run);
    }
    solids.sort((a, b) => a.first.compareTo(b.first));
    var reached = 0;
    var index = 0;
    while (index < solids.length) {
      final first = solids[index].first;
      var last = solids[index].last;
      final boxes = <int>[];
      final held = <InlineRun>[];
      // Children that overlap go whole together.
      while (index < solids.length && solids[index].first < last) {
        final solid = solids[index];
        last = math.max(last, solid.last);
        if (solid.child >= 0) boxes.add(solid.child);
        if (solid.run case final run?) held.add(run);
        index++;
      }
      if (first > reached) {
        pieces.add(
          _Piece.stretch(y + at(reached), y + at(first), y, step, lastStep),
        );
      }
      pieces.add(
        _Piece.slice(y + at(first), y + at(last), boxes: boxes, runs: held),
      );
      reached = last;
    }
    if (at(reached) < height) {
      pieces.add(
        _Piece.stretch(y + at(reached), y + height, y, step, lastStep),
      );
    }
  }

  /// Where the columns start for columns [height] tall from [top], as the
  /// piece each starts in and how far down it starts: a column takes
  /// pieces while they fit and a stretch of a sliced block up to the last
  /// step that fits; a paragraph leaves its `orphans` lines at the foot of
  /// a column, else goes on whole, and takes its `widows` lines to the next,
  /// breaking earlier for them while its orphans stay, unless that leaves a
  /// column empty. A column takes its first piece, or the first step of a
  /// stretch, whatever its height.
  static List<(int, double)> _cutStarts(
    List<_Piece> pieces,
    List<double> tops,
    List<double> bottoms,
    double top,
    double height,
  ) {
    final starts = <(int, double)>[(0, top)];
    var columnTop = top;
    var empty = true;
    var index = 0;
    while (index < pieces.length) {
      final piece = pieces[index];
      final fits = bottoms[index] - columnTop <= height + 0.01;
      if (fits || (empty && piece.step == 0)) {
        index++;
        empty = false;
        continue;
      }
      if (piece.step > 0) {
        // How far into the stretch the column already is.
        final from = math.max(tops[index], columnTop);
        final last = piece.lastCutBefore(columnTop + height + 0.01, from);
        final forced = switch ((last, empty)) {
          (null, true) => piece.firstCutAfter(from),
          _ => last,
        };
        if (forced != null) {
          starts.add((index, forced));
          columnTop = forced;
          empty = true;
          continue;
        }
        if (empty) {
          index++;
          empty = false;
          continue;
        }
        starts.add((index, tops[index]));
        columnTop = tops[index];
        empty = true;
        continue;
      }
      var at = index;
      if (piece.line >= 0) {
        // The paragraph's first line, its first in this column, and how
        // many of its lines the column holds and are left after it.
        final first = index - piece.line;
        final from = math.max(first, starts.last.$1);
        final before = index - from;
        final after = piece.lineCount - piece.line;
        if (before < piece.orphans) {
          // Too few lines left behind: the paragraph goes on whole.
          at = first;
        } else if (after < piece.widows) {
          // Too few lines taken on: more of them go, as many as leave the
          // orphans behind.
          at = math.max(from + piece.orphans, index - (piece.widows - after));
        }
        if (at <= starts.last.$1) at = index;
      }
      starts.add((at, tops[at]));
      columnTop = tops[at];
      index = at;
      empty = true;
    }
    return starts;
  }

  /// How tall the tallest column is with the columns starting where
  /// [starts] says, each from where it starts, the first from [top].
  static double _tallestCut(
    List<double> tops,
    List<double> bottoms,
    double top,
    List<(int, double)> starts,
  ) {
    var tallest = 0.0;
    for (var column = 0; column < starts.length; column++) {
      final (first, from) = starts[column];
      final columnTop = switch (column) {
        0 => top,
        _ => from,
      };
      final (end, endAt) = switch (column + 1 < starts.length) {
        true => starts[column + 1],
        false => (bottoms.length, double.infinity),
      };
      for (var index = first; index < bottoms.length; index++) {
        if (index < end) {
          tallest = math.max(tallest, bottoms[index] - columnTop);
          continue;
        }
        // The piece the next column starts inside of, down to there.
        if (endAt > tops[index] + 0.000001) {
          tallest = math.max(tallest, endAt - columnTop);
        }
        break;
      }
    }
    return tallest;
  }

  /// [pieces] with each stretch a column of [starts] starts inside of cut
  /// in two there, with their [tops], [bottoms] and [wrappers] to match,
  /// and the piece each column starts with.
  static ({
    List<_Piece> pieces,
    List<double> tops,
    List<double> bottoms,
    List<_Wrapper> wrappers,
    List<int> starts,
  })
  _materialize(
    List<_Piece> pieces,
    List<double> tops,
    List<double> bottoms,
    List<_Wrapper> wrappers,
    List<(int, double)> starts,
  ) {
    final cutsAt = <int, List<double>>{};
    for (final (index, at) in starts.skip(1)) {
      if (index < pieces.length && at > tops[index] + 0.000001) {
        (cutsAt[index] ??= []).add(at);
      }
    }
    if (cutsAt.isEmpty) {
      return (
        pieces: pieces,
        tops: tops,
        bottoms: bottoms,
        wrappers: wrappers,
        starts: [for (final (index, _) in starts) index],
      );
    }
    final outPieces = <_Piece>[];
    final outTops = <double>[];
    final outBottoms = <double>[];
    // Where each piece went, and each cut, in the new list.
    final moved = List<int>.filled(pieces.length + 1, 0);
    final cutIndex = <(int, double), int>{};
    for (var index = 0; index < pieces.length; index++) {
      moved[index] = outPieces.length;
      final cuts = cutsAt[index];
      if (cuts == null) {
        outPieces.add(pieces[index]);
        outTops.add(tops[index]);
        outBottoms.add(bottoms[index]);
        continue;
      }
      cuts.sort();
      var from = tops[index];
      for (final cut in [...cuts, bottoms[index]]) {
        if (cut != bottoms[index]) {
          cutIndex[(index, cut)] = outPieces.length + 1;
        }
        outPieces.add(_Piece.slice(from, cut, boxes: const [], runs: const []));
        outTops.add(from);
        outBottoms.add(cut);
        from = cut;
      }
    }
    moved[pieces.length] = outPieces.length;
    return (
      pieces: outPieces,
      tops: outTops,
      bottoms: outBottoms,
      wrappers: [
        for (final wrapper in wrappers)
          _Wrapper(
            wrapper.box,
            moved[wrapper.first],
            moved[wrapper.end],
            wrapper.offset,
          ),
      ],
      starts: [
        for (final (index, at) in starts)
          cutIndex[(index, at)] ?? moved[math.min(index, pieces.length)],
      ],
    );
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
      orphans = 1,
      widows = 1,
      slices = false,
      boxes = const [],
      runs = const [];
  _Piece.run(InlineRun this.run, this.top, this.bottom)
    : box = -1,
      atomic = -1,
      line = -1,
      lineCount = 0,
      orphans = 1,
      widows = 1,
      slices = false,
      boxes = const [],
      runs = const [];
  _Piece.atomic(InlineRun this.run, this.atomic, this.top, this.bottom)
    : box = -1,
      line = -1,
      lineCount = 0,
      orphans = 1,
      widows = 1,
      slices = false,
      boxes = const [],
      runs = const [];
  _Piece.line(
    InlineRun this.run,
    this.line,
    this.top,
    this.bottom, {
    required this.lineCount,
    required this.orphans,
    required this.widows,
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
       orphans = 1,
       widows = 1,
       slices = true;
  _Piece.stretch(
    this.top,
    this.bottom,
    this.origin,
    this.step,
    this.lastStep,
  ) : box = -1,
      run = null,
      atomic = -1,
      line = -1,
      lineCount = 0,
      orphans = 1,
      widows = 1,
      slices = true,
      boxes = const [],
      runs = const [];

  final int box;
  final InlineRun? run;
  final int atomic;

  /// The line of [run] this piece is, or -1, and how many lines the run
  /// has.
  final int line;
  final int lineCount;

  /// The paragraph's `orphans` and `widows`, for a line; 1 for the rest.
  final int orphans;
  final int widows;
  final double top;
  final double bottom;

  /// Whether this piece is a slice of a block, and the children and
  /// paragraphs of that block that start in it.
  final bool slices;
  final List<int> boxes;
  final List<InlineRun> runs;

  /// For a stretch of a sliced block a column may end in: the block's top,
  /// the step it is cut at from there, and the last step a cut may fall
  /// at; [step] is 0 for any other piece.
  double origin = 0;
  double step = 0;
  int lastStep = 0;

  /// The last step of this stretch below [from] and at most [limit] down,
  /// short of its bottom, or `null` for none.
  double? lastCutBefore(double limit, double from) {
    var index = ((limit - origin) / step + 0.000001).floor();
    index = math.min(index, lastStep);
    var cut = origin + index * step;
    if (cut >= bottom - 0.000001) {
      index = ((bottom - origin) / step - 0.000001).ceil() - 1;
      cut = origin + index * step;
    }
    if (cut <= from + 0.000001 || cut > limit + 0.000001) return null;
    return cut;
  }

  /// The first step of this stretch below [from], short of its bottom, or
  /// `null` for none.
  double? firstCutAfter(double from) {
    final index = ((from - origin) / step + 0.000001).floor() + 1;
    if (index > lastStep) return null;
    final cut = origin + index * step;
    if (cut >= bottom - 0.000001) return null;
    return cut;
  }
}

/// What a sliced block holds, as the steps of its height it spans: a
/// child box or a paragraph.
final class _Solid {
  _Solid(this.first, this.last, this.child, this.run);

  final int first;
  final int last;
  final int child;
  final InlineRun? run;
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
