import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/culled_inline.dart';
import 'package:fluffy_render/src/layout/first_line_styles.dart';
import 'package:fluffy_render/src/layout/inline_builder.dart';
import 'package:fluffy_render/src/layout/laid_paragraph.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';
import 'package:fluffy_render/src/layout/line_break_rules.dart';
import 'package:fluffy_render/src/layout/list_box_rows.dart';
import 'package:fluffy_render/src/layout/preserved_space.dart';
import 'package:fluffy_render/src/layout/split_edge_lines.dart';
import 'package:fluffy_render/src/layout/text_transform.dart';
import 'package:fluffy_render/src/layout/three_d_space.dart';
import 'package:fluffy_render/src/layout/transform_list.dart';
import 'package:fluffy_render/src/layout/transform_matrix.dart';
import 'package:fluffy_render/src/layout/transform_style.dart';
import 'package:fluffy_render/src/layout/wrap_marks.dart';
import 'package:fluffy_render/src/text/svg_text_styles.dart';
import 'package:fluffy_svg/fluffy_svg.dart';

/// How many spaces of a text node's slice of its paragraph are not its own,
/// at the start, and how many of its own lie after the slice.
typedef _Spaces = ({int before, int after});

const _Spaces _noSpaces = (before: 0, after: 0);

/// A piece of a paragraph range on one line, and the right edge of the
/// line's content.
typedef _Segment = ({int start, int end, double left, double right});

/// A segment of [start] to [end] with no edge of its line to clip at.
_Segment _open(int start, int end) => (
  start: start,
  end: end,
  left: double.negativeInfinity,
  right: double.infinity,
);

/// The boxes script reads of an element or of a stretch of text, as
/// `getClientRects()`, `getBoundingClientRect()` and the `offset*` metrics
/// answer: one border box per line an inline element spans, padding and
/// border on the ends where its box starts and stops, else the element's
/// border box. Rects are in document coordinates; [of] and [textRects] apply
/// the transforms of the element and its ancestors, [untransformed] does not.
final class ClientRects {
  ClientRects(this.engine, {this.scrollY = 0});

  final LayoutEngine engine;

  /// Where the viewport is scrolled to, which places sticky boxes.
  final double scrollY;

  DocumentArena get _arena => engine.arena;

  /// The border boxes of [node], transforms applied: none when it makes no
  /// box, as with `display: none` or `contents`, or out of the document. An
  /// element inside an `<svg>` has the box its geometry covers.
  List<ui.Rect> of(int node) {
    final foreign = engine.foreignObjects.foreignObjectOf(node);
    if (foreign != DocumentArena.noNode) return _inForeignObject(node, foreign);
    if (_svgOf(node) case final svg?) {
      return switch (_svgCorners(node, svg)) {
        final corners? => [_transformedCorners(corners, svg)],
        null => const [],
      };
    }
    return [for (final rect in untransformed(node)) _transformed(rect, node)];
  }

  /// The boxes of [node], laid out in the `<foreignObject>` [foreign],
  /// carried from its corner into its user space and from there to the
  /// page, as Chrome measures HTML inside SVG.
  List<ui.Rect> _inForeignObject(int node, int foreign) {
    final objects = engine.foreignObjects;
    final svg = objects.outerSvg(foreign);
    if (svg == DocumentArena.noNode || !_rendered(svg)) return const [];
    final placed = objects.placeOf(foreign, svg);
    if (placed == null) return const [];
    final (matrix, box) = placed;
    final corner = engine.borderBoxInDocument(foreign).topLeft;
    (double, double) toPage(double x, double y) =>
        matrix.apply(x - corner.dx + box.left, y - corner.dy + box.top);
    // The content's own CSS transforms move it within the foreignObject,
    // before its user space carries it to the page.
    return [
      for (final rect in untransformed(node))
        _transformedCorners([
          for (final (x, y) in _movedCorners(
            [
              (rect.left, rect.top),
              (rect.right, rect.top),
              (rect.right, rect.bottom),
              (rect.left, rect.bottom),
            ],
            node,
            stop: foreign,
          ))
            toPage(x, y),
        ], svg),
    ];
  }

  /// The border boxes of [node] as laid out, before any transform, sticky
  /// boxes where the scroll puts them.
  List<ui.Rect> untransformed(int node) {
    if (!_arena.isElement(node)) return const [];
    final tag = _arena.tagAtom[node];
    if (tag == Atoms.col || tag == Atoms.colgroup) {
      return switch (_columnBox(node)) {
        final rect? => [rect],
        null => const [],
      };
    }
    if (tag == Atoms.option || tag == Atoms.optgroup) {
      if (_listBoxRow(node) case final rect?) return [rect];
    }
    if (!_rendered(node)) return const [];
    final style = engine.style(node);
    if (style.display == Kw.contents) {
      return switch (_rowGroupBox(node, style)) {
        final rect? => [rect],
        null => const [],
      };
    }
    final shift = _stickyShift(node) + _fixedShift(node);
    final across = _stickyShiftX(node);
    final rects = _laidOut(node, style);
    if (shift == 0 && across == 0) return rects;
    return [for (final rect in rects) rect.translate(across, shift)];
  }

  /// The box of the option or optgroup [node] in a select shown as a list
  /// box: its rows, as wide as the select's content box, from where the
  /// rows before it end, as Chrome lays an option out as a block; `null`
  /// when it is in no list box that is shown.
  ui.Rect? _listBoxRow(int node) {
    final select = ListBoxRows.selectOf(_arena, node);
    if (select == DocumentArena.noNode) return null;
    if (engine.replaced.listBoxRows(_arena, select) == null) return null;
    final boxes = untransformed(select);
    if (boxes.isEmpty) return null;
    final rows = ListBoxRows.of(_arena, select);
    final span = ListBoxRows.span(_arena, rows, node);
    if (span == null) return null;
    final (first, count) = span;
    final selectStyle = engine.style(select);
    final box = boxes.first;
    final metrics = BoxMetrics(selectStyle, box.width, engine.units);
    final row = engine.controls.listBoxRow(selectStyle);
    return ui.Rect.fromLTWH(
      box.left + metrics.contentLeft,
      box.top + metrics.contentTop + first * row,
      math.max(0.0, box.width - metrics.extraWidth),
      count * row,
    );
  }

  /// How far a fixed box [node] is in has moved down the document since the
  /// page was laid out: it stays where it is in the view, and a box
  /// measured from the document moves with the scroll.
  double _fixedShift(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      if (engine.style(cursor).position == Kw.fixed &&
          engine.isViewportFixed(cursor)) {
        return scrollY;
      }
      cursor = _arena.flatParent(cursor);
    }
    return 0;
  }

  List<ui.Rect> _laidOut(int node, ComputedStyle style) {
    if (_inLines(node, style) case final rects?) {
      final (across, down) = _relativeShift(node);
      if (across == 0 && down == 0) return rects;
      return [for (final rect in rects) rect.translate(across, down)];
    }
    return [engine.borderBoxInDocument(node)];
  }

  /// The border boxes of the inline element [node] where its lines put it,
  /// in the document, before a `position: relative` moves them, or `null`
  /// when it is not measured from lines.
  List<ui.Rect>? inlineBoxes(int node) => _inLines(node, engine.style(node));

  /// The boxes of [node] where its lines put it, or `null` when it is not
  /// measured from them.
  List<ui.Rect>? _inLines(int node, ComputedStyle style) {
    if (_arena.tagAtom[node] == Atoms.br) {
      if (_breakBox(node) case final rect?) return [rect];
    }
    // An `<object>` that shows its picture is one box, whatever it holds.
    final picture = engine.showsObjectPicture(node);
    if (style.display == Kw.inline && !picture) {
      if (CulledInline.rectsOf(this, node) case final pieces?) return pieces;
      if (_inlineFragments(node) case final fragments?) return fragments;
      if (_alignedInline(node) case final rect?) return [rect];
      if (_emptyInline(node) case final rect?) return [rect];
      if (_aroundBlocks(node) case final rects?) return rects;
      if (_emptyInLine(node) case final rect?) return [rect];
    }
    return null;
  }

  /// How far the `position: relative` of the inline boxes [node] stands in,
  /// itself first, moves it from where its lines put it: the boxes laid out
  /// in its lines are moved by them as they are by every box they are in.
  (double, double) _relativeShift(int node) {
    final store = engine.store;
    var across = 0.0;
    var down = 0.0;
    var cursor = node;
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      if (engine.style(cursor).display != Kw.inline) break;
      across += store.offsetX[cursor];
      down += store.offsetY[cursor];
      cursor = _arena.flatParent(cursor);
    }
    return (across, down);
  }

  /// The box of the `col` or `colgroup` [node], which lays out no box of
  /// its own: across the columns it covers, from the top of its table's
  /// first row to the bottom of its last, as table layout keeps it
  /// ([LayoutStore.tableColumns]) and Chrome gives it; `null` when its
  /// table keeps none.
  ui.Rect? _columnBox(int node) {
    var table = _arena.parentIdx[node];
    if (table >= 0 && _arena.tagAtom[table] == Atoms.colgroup) {
      table = _arena.parentIdx[table];
    }
    if (table < 0) return null;
    final boxes = engine.store.tableColumns[table];
    if (boxes == null || !_rendered(table)) return null;
    // Each box: the element, whether it is a colgroup, then its left, top,
    // width and height in the table's border box.
    for (var at = 0; at + 5 < boxes.length; at += 6) {
      if (boxes[at].toInt() != node) continue;
      final origin = engine.borderBoxInDocument(table).topLeft;
      return ui.Rect.fromLTWH(
        origin.dx + boxes[at + 2],
        origin.dy + boxes[at + 3],
        boxes[at + 4],
        boxes[at + 5],
      );
    }
    return null;
  }

  /// The box of a row group, which table layout lays out as `contents`:
  /// from its first row to its last, as Chrome gives it.
  ui.Rect? _rowGroupBox(int node, ComputedStyle style) {
    final isGroup = switch (style.specifiedDisplay) {
      Kw.tableRowGroup || Kw.tableHeaderGroup || Kw.tableFooterGroup => true,
      _ => false,
    };
    if (!isGroup) return null;
    ui.Rect? box;
    var child = _arena.flatFirstChild(node);
    while (child != DocumentArena.noNode) {
      final isRow =
          _arena.isElement(child) && engine.style(child).display == Kw.tableRow;
      if (isRow) {
        // The rows where layout put them, before they moved by a relative
        // position of their own or of the group.
        final row = engine
            .borderBoxInDocument(child)
            .translate(
              -engine.store.offsetX[child],
              -engine.store.offsetY[child],
            );
        box = switch (box) {
          null => row,
          final union => union.expandToInclude(row),
        };
      }
      child = _arena.flatNextSibling(child);
    }
    if (box == null) return null;
    final (x, y) = engine.table.groupShift(node);
    return box.translate(x, y);
  }

  /// The paragraph of [run] to read where things stand from: what follows
  /// the lines of a `-webkit-line-clamp` stands on the lines it has
  /// unclamped, as Chrome reports it.
  ui.Paragraph _paragraphOf(InlineRun run) =>
      switch (engine.inline.paragraphFor(run)) {
        final LaidParagraph laid => laid.unclamped,
        final other => other,
      };

  /// The ellipsis a `-webkit-line-clamp` ends the last line it keeps of
  /// [run] in: the offset of what ends that line, the `<br>` or the last
  /// letter Chrome makes the ellipsis a piece of, the line, how far the
  /// ellipsis stands from where the line ends (left of it where the line is
  /// cut) and how wide it is; `null` for a run that ends in none.
  ({int last, int line, double shift, double width})? _clampEllipsisIn(
    InlineRun run,
  ) {
    if (run.clampLines == 0 && !run.ellipsisAfter) return null;
    final laid = engine.inline.paragraphFor(run);
    if (laid is! LaidParagraph) return null;
    final ellipsis = laid.clampEllipsis;
    if (ellipsis == null) return null;
    final text = laid.text;
    final end = math.min(ellipsis.end, text.length);
    var last = end - 1;
    while (last >= ellipsis.start && _trailsLine(text.codeUnitAt(last))) {
      last--;
    }
    // The break that ends the line may stand just past its range.
    final breakAfter =
        end < text.length &&
        text.codeUnitAt(end) == _newLine &&
        laid.native.getLineNumberAt(end) == ellipsis.line;
    if (breakAfter) last = end;
    if (last < ellipsis.start) return null;
    return (
      last: last,
      line: ellipsis.line,
      shift: ellipsis.left - ellipsis.lineEnd,
      width: ellipsis.width,
    );
  }

  /// Whether [unit] trails a line without being any of its content: a
  /// space, or the separator or mark a line was ended at.
  static bool _trailsLine(int unit) =>
      unit == 0x20 || unit == 0x2028 || unit == 0x200B;

  static const int _newLine = 0x0A;

  /// The box of the ellipsis a `-webkit-line-clamp` ends its last line in,
  /// when the text node [node] holds the last letter of that line: Chrome
  /// makes the ellipsis a piece of that text, beside its box on the line,
  /// so an inline box it culls takes it in (see `CulledInline`); `null`
  /// otherwise.
  ui.Rect? clampEllipsisOf(int node) {
    if (_arena.tagAtom[node] != Atoms.text) return null;
    // Only the runs of a block a clamp cuts are looked into.
    var block = _arena.flatParent(node);
    while (block != DocumentArena.noNode && engine.store.runs[block] == null) {
      block = _arena.flatParent(block);
    }
    final runs = engine.store.runs[block];
    if (runs == null) return null;
    if (!runs.any((run) => run.clampLines > 0 || run.ellipsisAfter)) {
      return null;
    }
    final located = _spanOf(node);
    if (located == null) return null;
    final (holder, run, span) = located;
    final ellipsis = _clampEllipsisIn(run);
    if (ellipsis == null) return null;
    final last = ellipsis.last;
    if (last < span.start || last >= span.end) return null;
    final laid = engine.inline.paragraphFor(run);
    if (laid is! LaidParagraph) return null;
    if (laid.text.codeUnitAt(last) == _newLine) return null;
    final rects = untransformedText(node);
    if (rects.isEmpty) return null;
    // The text's box on the clamped line: the one whose middle is nearest
    // that line's.
    final band = _inDocument(
      holder,
      run,
      ui.Rect.fromLTRB(
        0,
        laid.lines.topOf(ellipsis.line),
        0,
        laid.lines.topOf(ellipsis.line + 1),
      ),
    );
    var onLine = rects.first;
    for (final rect in rects) {
      final off = (rect.center.dy - band.center.dy).abs();
      if (off < (onLine.center.dy - band.center.dy).abs()) onLine = rect;
    }
    return ui.Rect.fromLTWH(
      onLine.right + ellipsis.shift,
      onLine.top,
      ellipsis.width,
      onLine.height,
    );
  }

  /// The box of the `<br>` [node]: no wider than a caret, where its line
  /// ends before the break, as tall as the text of the box it is in.
  ui.Rect? _breakBox(int node) {
    final parent = _arena.flatParent(node);
    // The break, and the inlines it is in up to the block: a run of an
    // inline a block splits holds the inline's children, not the inline.
    final inside = <int>[node];
    var block = parent;
    while (block != DocumentArena.noNode) {
      for (final run in engine.store.runs[block] ?? const <InlineRun>[]) {
        if (!inside.any(run.items.contains)) continue;
        final paragraph = _paragraphOf(run);
        if (paragraph is! LaidParagraph) continue;
        final script = paragraph.script;
        final index = script.breakElements.indexOf(node);
        if (index < 0) continue;
        final text = paragraph.text;
        final noted = script.breakElementOffsets[index];
        // The break is written after any edge of an inline box opened
        // before it.
        var at = noted;
        while (at < text.length &&
            at < noted + _breakSearch &&
            text.codeUnitAt(at) != 0x0A) {
          at++;
        }
        if (at >= text.length || text.codeUnitAt(at) != 0x0A) {
          at = math.min(noted, text.length);
        }
        final area = _contentArea(parent);
        final line = _onLine(
          paragraph,
          _open(at, at),
          area,
        ).translate(0, _moved(parent, block));
        // A break whose box has no strut on its line is a point on the
        // baseline.
        final height = switch (_breakWithoutStrut(node)) {
          true => 0.0,
          false => line.height,
        };
        final top = switch (height == 0) {
          true => line.top + area.ascent,
          false => line.top,
        };
        // A break that ends the last line a line clamp keeps is the piece
        // its ellipsis is, as wide.
        final (left, width) = switch (_clampEllipsisIn(run)) {
          final ellipsis? when ellipsis.last == at => (
            line.left + ellipsis.shift,
            ellipsis.width,
          ),
          _ => (line.left, 0.0),
        };
        return _inDocument(
          block,
          run,
          ui.Rect.fromLTWH(left, top, width, height),
        );
      }
      inside.add(block);
      block = _arena.flatParent(block);
    }
    return null;
  }

  /// Whether, in quirks mode, the `<br>` [node] stands in a box that holds
  /// no text of its own on its line but other content: Chrome gives that
  /// box no strut and the break no height (`<span><b>a</b><br></span>`,
  /// a picture and a break), while a break in a box with text of its own
  /// before it, or alone in its box, is as tall as the box's text.
  bool _breakWithoutStrut(int node) {
    if (!engine.styles.quirksMode) return false;
    var other = false;
    var text = false;
    var child = _arena.flatFirstChild(_arena.flatParent(node));
    while (child != DocumentArena.noNode && child != node) {
      final tag = _arena.tagAtom[child];
      if (tag == Atoms.text) {
        text = text || _arena.textOf(child).trim().isNotEmpty;
      } else if (tag == Atoms.br || engine.classify(child) == FlowKind.block) {
        // A break or a block ends the line before it.
        other = false;
        text = false;
      } else if (_arena.isElement(child)) {
        other = other || !engine.style(child).isDisplayNone;
      }
      child = _arena.flatNextSibling(child);
    }
    return other && !text;
  }

  /// How far past where it was noted a break is looked for.
  static const int _breakSearch = 4;

  /// The box of an inline element that holds nothing in a block with no
  /// line: a point where an empty line of the block would start, at the
  /// edge of the content its text alignment starts from, and for a button
  /// in the middle of the room its content has, as Chrome puts it.
  ui.Rect? _emptyInline(int node) {
    if (!_holdsNothing(node)) return null;
    var block = _arena.flatParent(node);
    while (block != DocumentArena.noNode &&
        _arena.isElement(block) &&
        engine.style(block).display == Kw.inline) {
      block = _arena.flatParent(block);
    }
    if (block == DocumentArena.noNode || !_arena.isElement(block)) return null;
    if (_inRun(node, block)) return null;
    final style = engine.style(block);
    final box = engine.borderBoxInDocument(block);
    final metrics = BoxMetrics(style, box.width, engine.units);
    final left = box.left + metrics.contentLeft;
    final right = box.right - metrics.borderRight - metrics.paddingRight;
    final room = math.max(0.0, box.height - metrics.extraHeight);
    final x = switch (style.textAlign) {
      Kw.center || Kw.webkitCenter => (left + right) / 2,
      Kw.right || Kw.end || Kw.webkitRight => right,
      _ => left,
    };
    final centres =
        _arena.tagAtom[block] == Atoms.button &&
        switch (style.display) {
          Kw.flex || Kw.inlineFlex || Kw.grid || Kw.inlineGrid => false,
          _ => true,
        };
    // Its line would stand below the block before it and that block's
    // bottom margin, as Chrome places the empty anonymous block it is in.
    final y = switch (_blockBefore(node, block)) {
      final before? =>
        engine.borderBoxInDocument(before).bottom +
            _finite(engine.store.marginBottom[before]),
      null =>
        box.top +
            metrics.contentTop +
            switch (centres) {
              true => room / 2,
              false => 0,
            },
    };
    return ui.Rect.fromLTWH(
      _besideFloats(node, block, x, y, left, right),
      y,
      0,
      0,
    );
  }

  /// Whether a run of lines of [block] holds the inline [node]: it, an
  /// inline it is in, or what stands beside them up to the blocks around
  /// them in [block]. A block's other inline content makes lines of its own
  /// between its blocks, which an empty inline between two blocks is in
  /// none of.
  bool _inRun(int node, int block) {
    final runs = engine.store.runs[block];
    if (runs == null) return false;
    bool held(int item) {
      for (final run in runs) {
        if (run.items.contains(item)) return true;
        for (final box in run.boxes) {
          if (box.node == item) return true;
        }
      }
      return false;
    }

    bool isBlock(int item) {
      if (!_arena.isElement(item)) return false;
      final style = engine.style(item);
      if (style.isDisplayNone || style.isFloat || style.isOutOfFlow) {
        return false;
      }
      return style.display != Kw.inline;
    }

    var cursor = node;
    while (cursor != DocumentArena.noNode && cursor != block) {
      if (held(cursor)) return true;
      final parent = _arena.flatParent(cursor);
      if (parent == block) break;
      cursor = parent;
    }
    if (cursor == DocumentArena.noNode || cursor == block) return false;
    // The inline content between the blocks around [cursor].
    var segmentHeld = false;
    var child = _arena.flatFirstChild(block);
    while (child != DocumentArena.noNode) {
      if (isBlock(child)) {
        if (child == cursor) return false;
        segmentHeld = false;
      } else {
        segmentHeld = segmentHeld || held(child);
        if (child == cursor) {
          var next = _arena.flatNextSibling(child);
          while (next != DocumentArena.noNode && !isBlock(next)) {
            if (held(next)) return true;
            next = _arena.flatNextSibling(next);
          }
          return segmentHeld;
        }
      }
      child = _arena.flatNextSibling(child);
    }
    return false;
  }

  /// The box of the inline [node] that holds nothing in a line, beside a
  /// float it holds or among spaces: as in Chrome, empty where the text
  /// after it starts and as tall as that text; `null` when no text in the
  /// same line follows.
  ui.Rect? _emptyInLine(int node) {
    if (!_holdsNothing(node) || _isAtomic(node)) return null;
    final (text, at) = _textAfter(node);
    if (text == DocumentArena.noNode) return null;
    final rects = textRects(text, at, at + 1);
    if (rects.isEmpty) return null;
    final first = rects.first;
    return ui.Rect.fromLTWH(first.left, first.top, 0, first.height);
  }

  /// Whether the line layout of the block [node] stands in placed it as
  /// one atomic box, as a form control or an `<svg>` is, whose own box is
  /// its rect however little it holds.
  bool _isAtomic(int node) {
    var block = _arena.flatParent(node);
    while (block != DocumentArena.noNode &&
        _arena.isElement(block) &&
        engine.style(block).display == Kw.inline) {
      block = _arena.flatParent(block);
    }
    if (block == DocumentArena.noNode) return false;
    final runs = engine.store.runs[block];
    if (runs == null) return false;
    return runs.any((run) => run.atomicAt.containsKey(node));
  }

  /// The first text after [node] in the flow it stands in that shows a
  /// character, and that character's offset; [DocumentArena.noNode] when a
  /// block or the end of the inline formatting context comes first.
  (int, int) _textAfter(int node) {
    (int, int)? inside(int cursor) {
      if (_arena.tagAtom[cursor] == Atoms.text) {
        final data = _arena.textOf(cursor);
        for (var at = 0; at < data.length; at++) {
          final unit = data.codeUnitAt(at);
          final blank = unit == 0x20 || unit == 0x0A || unit == 0x09;
          if (!blank) return (cursor, at);
        }
        return null;
      }
      if (!_arena.isElement(cursor)) return null;
      final style = engine.style(cursor);
      if (style.isDisplayNone || style.isFloat || style.isOutOfFlow) {
        return null;
      }
      if (style.display != Kw.inline) return (DocumentArena.noNode, 0);
      var child = _arena.flatFirstChild(cursor);
      while (child != DocumentArena.noNode) {
        if (inside(child) case final found?) return found;
        child = _arena.flatNextSibling(child);
      }
      return null;
    }

    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      var next = _arena.flatNextSibling(cursor);
      while (next != DocumentArena.noNode) {
        if (inside(next) case final found?) return found;
        next = _arena.flatNextSibling(next);
      }
      final parent = _arena.flatParent(cursor);
      if (parent == DocumentArena.noNode || !_arena.isElement(parent)) break;
      if (engine.style(parent).display != Kw.inline) break;
      cursor = parent;
    }
    return (DocumentArena.noNode, 0);
  }

  /// [x] moved off the floats before [node] among the children of [block]
  /// that stand beside the height [y], as a line there starts beside them:
  /// past a left one at the start of the line, before a right one at its
  /// end; the line runs from [left] to [right].
  double _besideFloats(
    int node,
    int block,
    double x,
    double y,
    double left,
    double right,
  ) {
    final atStart = x == left;
    final atEnd = x == right && x != left;
    if (!atStart && !atEnd) return x;
    var item = node;
    while (item != DocumentArena.noNode && _arena.flatParent(item) != block) {
      item = _arena.flatParent(item);
    }
    var placed = x;
    // The floats before it among the children of the block, then those
    // inside the inline itself, which stand before its empty place.
    final before = <int>[];
    var sibling = _arena.flatFirstChild(block);
    while (sibling != DocumentArena.noNode && sibling != item) {
      before.add(sibling);
      sibling = _arena.flatNextSibling(sibling);
    }
    for (final child in [...before, ..._floatsInside(node)]) {
      if (_arena.isElement(child) && _rendered(child)) {
        final style = engine.style(child);
        if (style.isFloat) {
          final rect = engine.borderBoxInDocument(child);
          final margins = BoxMetrics(style, rect.width, engine.units);
          final top = rect.top - margins.marginTop;
          final bottom = rect.bottom + margins.marginBottom;
          if (top <= y && y < bottom) {
            if (atStart && style.floatSide == Kw.left) {
              placed = math.max(placed, rect.right + margins.marginRight);
            } else if (atEnd && style.floatSide == Kw.right) {
              placed = math.min(placed, rect.left - margins.marginLeft);
            }
          }
        }
      }
    }
    return placed;
  }

  /// The floats among the children of the inline [node], and of the empty
  /// inlines it holds.
  List<int> _floatsInside(int node) => [
    for (final child in _withGenerated(node))
      if (_arena.isElement(child))
        if (engine.style(child).isFloat)
          child
        else if (engine.style(child).display == Kw.inline)
          ..._floatsInside(child),
  ];

  /// The last block in flow among the children of [block] before the one
  /// that holds [node], or `null` when there is none.
  int? _blockBefore(int node, int block) {
    var item = node;
    while (item != DocumentArena.noNode && _arena.flatParent(item) != block) {
      item = _arena.flatParent(item);
    }
    if (item == DocumentArena.noNode) return null;
    int? before;
    var child = _arena.flatFirstChild(block);
    while (child != DocumentArena.noNode && child != item) {
      if (_arena.isElement(child) &&
          _rendered(child) &&
          engine.classify(child) == FlowKind.block) {
        before = child;
      }
      child = _arena.flatNextSibling(child);
    }
    return before;
  }

  /// The rects of the inline [node] that holds blocks and nothing on a line
  /// besides: as in Chrome, which wraps the blocks in one box as wide as
  /// the content of the block around, an empty piece at its start where
  /// the first block's border starts, that box from the first block's
  /// border to the last one's, and an empty piece below the last block's
  /// margin; `null` when it holds anything else.
  /// The children of [node] in order, its `::before` and `::after` boxes
  /// around them.
  List<int> _withGenerated(int node) {
    final generated = _arena.pseudoNodes.isNotEmpty;
    final before = switch (generated) {
      true => _arena.pseudoOf(node, before: true),
      false => DocumentArena.noNode,
    };
    final after = switch (generated) {
      true => _arena.pseudoOf(node, before: false),
      false => DocumentArena.noNode,
    };
    return [
      if (before != DocumentArena.noNode) before,
      for (
        var child = _arena.flatFirstChild(node);
        child != DocumentArena.noNode;
        child = _arena.flatNextSibling(child)
      )
        child,
      if (after != DocumentArena.noNode) after,
    ];
  }

  List<ui.Rect>? _aroundBlocks(int node) {
    double? top;
    double? above;
    double? bottom;
    double? below;
    var firstBlock = DocumentArena.noNode;
    var lastBlock = DocumentArena.noNode;
    // Generated boxes are children too: a link that holds only a block
    // `::before` is split around it.
    for (final child in _withGenerated(node)) {
      if (_arena.tagAtom[child] == Atoms.text) {
        if (_arena.textOf(child).trim().isNotEmpty) return null;
      } else if (_arena.isElement(child)) {
        final style = engine.style(child);
        final placedOff = style.isDisplayNone || style.isOutOfFlow;
        if (!placedOff && !_drawsNothingInline(child, style)) {
          if (engine.classify(child) != FlowKind.block) return null;
          if (firstBlock == DocumentArena.noNode) firstBlock = child;
          lastBlock = child;
          final box = engine.borderBoxInDocument(child);
          above ??= box.top - _finite(engine.store.marginTop[child]);
          top ??= box.top;
          // A block that is never laid out, such as a closed dialog, stands
          // at the page's top and ends nothing.
          final end = box.bottom + _finite(engine.store.marginBottom[child]);
          bottom = math.max(bottom ?? box.bottom, box.bottom);
          below = math.max(below ?? end, end);
        }
      }
    }
    if ((top, above, bottom, below) case (
      final first?,
      final margin?,
      final last?,
      final end?,
    )) {
      final (left, width, contentTop) = _contentAcross(node);
      // The box around the blocks starts at the first one's margin, unless
      // that margin collapses through it and the block around.
      final start = math.min(first, math.max(margin, contentTop));
      final edges = BoxMetrics(engine.style(node), 0, engine.units);
      return [
        _pieceOnLine(
              node,
              before: true,
              edge: edges.borderLeft + edges.paddingLeft,
            ) ??
            _pieceOnEdgeLine(
              node,
              firstBlock,
              _lineStartX(node, left, width, room: _edgeRoom(node, true)),
              margin,
              start: true,
            ) ??
            ui.Rect.fromLTWH(_lineStartX(node, left, width), start, 0, 0),
        ui.Rect.fromLTRB(left, first, left + width, last),
        _pieceOnLine(
              node,
              before: false,
              edge: edges.borderRight + edges.paddingRight,
            ) ??
            _pieceOnEdgeLine(
              node,
              lastBlock,
              _lineStartX(node, left, width, room: _edgeRoom(node, false)),
              end,
              start: false,
            ) ??
            ui.Rect.fromLTWH(_lineStartX(node, left, width), end, 0, 0),
      ];
    }
    return null;
  }

  /// Whether [node], an element in a line, is an inline that holds
  /// nothing and takes no room across: an empty `<i>` an icon font draws
  /// in a `::before` it does not have, which makes no line of its own
  /// beside the blocks of the inline around it, in Chrome as here.
  bool _drawsNothingInline(int node, ComputedStyle style) {
    if (style.display != Kw.inline) return false;
    if (engine.measureReplaced(node, style) != null) return false;
    final metrics = BoxMetrics(style, 0, engine.units);
    if (metrics.extraWidth != 0 || metrics.marginWidth != 0) return false;
    for (final child in _withGenerated(node)) {
      if (_arena.tagAtom[child] == Atoms.text) {
        if (_arena.textOf(child).trim().isNotEmpty) return false;
        continue;
      }
      if (!_arena.isElement(child)) continue;
      final inner = engine.style(child);
      if (inner.isDisplayNone || inner.isOutOfFlow) continue;
      if (!_drawsNothingInline(child, inner)) return false;
    }
    return true;
  }

  /// The room the edge of [node] on its [start] side takes on its line.
  double _edgeRoom(int node, bool start) =>
      SplitEdgeLines.sideOf(engine, node, start: start, withMargin: true);

  /// The piece of the inline [node] on the line of its own Chrome makes for
  /// its edge before its first [block] ([start]) or after its last (see
  /// `SplitEdgeLines`): that line ends where the block's margin starts, or
  /// starts at [at], where it ends; `null` when there is no such line.
  ui.Rect? _pieceOnEdgeLine(
    int node,
    int block,
    double x,
    double at, {
    required bool start,
  }) {
    if (block == DocumentArena.noNode) return null;
    var container = _arena.flatParent(node);
    while (container != DocumentArena.noNode &&
        _arena.isElement(container) &&
        engine.style(container).display == Kw.inline) {
      container = _arena.flatParent(container);
    }
    final edges = SplitEdgeLines.edgesAt(
      engine,
      block,
      container,
      start: start,
    );
    if (!edges.contains(node)) return null;
    final line = SplitEdgeLines.lineOf(engine, container, edges);
    final top = switch (start) {
      true => at - line.height,
      false => at,
    };
    final style = engine.style(node);
    final area = engine.text.freshBoxes.contentArea(style);
    final box = BoxMetrics(style, 0, engine.units);
    final above = box.borderTop + box.paddingTop;
    final below = box.borderBottom + box.paddingBottom;
    return ui.Rect.fromLTWH(
      x,
      top + line.baseline - area.ascent - above,
      SplitEdgeLines.sideOf(engine, node, start: start, withMargin: false),
      above + area.ascent + area.descent + below,
    );
  }

  /// The empty piece of the inline [node], which holds only blocks, on the
  /// line of the text that comes [before] it, at that line's end, or after
  /// it, at the next line's start: as tall as [node]'s font around the
  /// line's baseline and as wide as its [edge] there, as Chrome places the
  /// pieces of a split inline. `null` when no text of its block stands
  /// there.
  ui.Rect? _pieceOnLine(
    int node, {
    required bool before,
    required double edge,
  }) {
    var outer = node;
    var beside = _flowSibling(outer, before: before);
    var block = _arena.flatParent(node);
    while (beside == DocumentArena.noNode &&
        block != DocumentArena.noNode &&
        _arena.isElement(block) &&
        engine.style(block).display == Kw.inline) {
      outer = block;
      beside = _flowSibling(outer, before: before);
      block = _arena.flatParent(block);
    }
    while (block != DocumentArena.noNode &&
        _arena.isElement(block) &&
        engine.style(block).display == Kw.inline) {
      block = _arena.flatParent(block);
    }
    if (beside == DocumentArena.noNode) return null;
    for (final run in engine.store.runs[block] ?? const <InlineRun>[]) {
      final holds = switch (before) {
        true =>
          run.items.isNotEmpty && _isInside(run.items.last, beside, block),
        false =>
          run.items.isNotEmpty && _isInside(run.items.first, beside, block),
      };
      if (!holds) continue;
      final paragraph = _paragraphOf(run);
      final at = switch (before) {
        true => switch (paragraph) {
          final LaidParagraph laid => laid.text.length,
          _ => 0,
        },
        false => 0,
      };
      final line = _onLine(
        paragraph,
        _open(at, at),
        _contentArea(node),
      ).translate(0, _moved(node, block));
      return _inDocument(
        block,
        run,
        ui.Rect.fromLTWH(line.left, line.top, edge, line.height),
      );
    }
    return null;
  }

  /// The sibling of [node] next to it in flow, [before] it or after it,
  /// past those not placed in flow; none for a block.
  int _flowSibling(int node, {required bool before}) {
    final siblings = <int>[];
    var child = _arena.flatFirstChild(_arena.flatParent(node));
    while (child != DocumentArena.noNode) {
      siblings.add(child);
      child = _arena.flatNextSibling(child);
    }
    final at = siblings.indexOf(node);
    final ordered = switch (before) {
      true => siblings.sublist(0, at).reversed,
      false => siblings.sublist(at + 1),
    };
    for (final sibling in ordered) {
      if (!_arena.isElement(sibling)) return sibling;
      final style = engine.style(sibling);
      final placedOff = style.isDisplayNone || style.isOutOfFlow;
      if (!placedOff) {
        if (engine.classify(sibling) == FlowKind.block) {
          return DocumentArena.noNode;
        }
        return sibling;
      }
    }
    return DocumentArena.noNode;
  }

  /// Where a line of the block the inline [node] stands in starts across,
  /// by its alignment, in its content [left] and [width] wide, for what
  /// [room] wide stands on it.
  double _lineStartX(int node, double left, double width, {double room = 0}) {
    var block = _arena.flatParent(node);
    while (block != DocumentArena.noNode &&
        _arena.isElement(block) &&
        engine.style(block).display == Kw.inline) {
      block = _arena.flatParent(block);
    }
    if (block == DocumentArena.noNode) return left;
    return switch (engine.style(block).textAlign) {
      Kw.center || Kw.webkitCenter => left + (width - room) / 2,
      Kw.right || Kw.end || Kw.webkitRight => left + width - room,
      _ => left,
    };
  }

  /// [margin], or 0 for a box whose margins were never laid out.
  static double _finite(double margin) => switch (margin.isFinite) {
    true => margin,
    false => 0,
  };

  /// The left, width and top of the content of the block the inline [node]
  /// stands in.
  (double, double, double) _contentAcross(int node) {
    var block = _arena.flatParent(node);
    while (block != DocumentArena.noNode &&
        _arena.isElement(block) &&
        engine.style(block).display == Kw.inline) {
      block = _arena.flatParent(block);
    }
    final box = engine.borderBoxInDocument(block);
    final metrics = BoxMetrics(engine.style(block), box.width, engine.units);
    // Where the content stands once the block's own scroll moved it, as the
    // boxes it holds stand.
    final scroll = _ownScroll(block);
    return (
      box.left + metrics.contentLeft - scroll.dx,
      math.max(0.0, box.width - metrics.extraWidth),
      box.top + metrics.contentTop - scroll.dy,
    );
  }

  /// Whether [node] holds no text but white space and no box but inline
  /// ones that hold nothing either, so no line has anything of it.
  bool _holdsNothing(int node) {
    for (final child in _withGenerated(node)) {
      if (_arena.isElement(child)) {
        final style = engine.style(child);
        // A float or a positioned box stands out of the line: an inline
        // around nothing else is empty there, as in Chrome.
        if (style.isFloat || style.isOutOfFlow) continue;
        final isNone = style.display == Kw.none;
        final isEmptyInline =
            style.display == Kw.inline && _holdsNothing(child);
        if (!isNone && !isEmptyInline) return false;
      } else if (_arena.textOf(child).trim().isNotEmpty) {
        return false;
      }
    }
    return true;
  }

  /// How far across the sticky boxes [node] is in, itself included, are
  /// pushed, as the painter pushes them.
  double _stickyShiftX(int node) {
    var shift = 0.0;
    var cursor = node;
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      final parent = _arena.flatParent(cursor);
      if (engine.style(cursor).position == Kw.sticky &&
          parent != DocumentArena.noNode &&
          _arena.isElement(parent)) {
        final box = engine.borderBoxInDocument(cursor);
        final around = engine.borderBoxInDocument(parent);
        final port = engine.stickyPort(cursor);
        shift += engine.stickyShiftX(
          cursor,
          left: box.left,
          width: box.width,
          parentLeft: around.left,
          parentRight: around.right,
          // Boxes here are where their scrolled boxes moved them, so the
          // view of a box that scrolls starts where that box is.
          scrollX: switch (port) {
            final view? => view.left + view.scrollX - _scrolledLeft(cursor),
            null => 0,
          },
          viewWidth: port?.width,
        );
      }
      cursor = parent;
    }
    return shift;
  }

  /// How far the sticky boxes [node] is in, itself included, are pushed at
  /// [scrollY], as the painter pushes them.
  double _stickyShift(int node) {
    var shift = 0.0;
    var cursor = node;
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      final parent = _arena.flatParent(cursor);
      if (engine.style(cursor).position == Kw.sticky &&
          parent != DocumentArena.noNode &&
          _arena.isElement(parent)) {
        final box = engine.borderBoxInDocument(cursor);
        final around = engine.borderBoxInDocument(parent);
        final port = engine.stickyPort(cursor);
        shift += engine.stickyShift(
          cursor,
          top: box.top,
          height: box.height,
          parentTop: around.top,
          parentBottom: around.bottom,
          // Boxes here are where their scrolled boxes moved them, so the
          // view of a box that scrolls starts where that box is.
          scrollY: switch (port) {
            final view? => view.top + view.scroll - _scrolledAbove(cursor),
            null => scrollY,
          },
          viewHeight: port?.height,
        );
      }
      cursor = parent;
    }
    return shift;
  }

  /// How far the boxes above [node] that scroll moved it up, together.
  double _scrolledAbove(int node) {
    var total = 0.0;
    var cursor = _arena.flatParent(node);
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      if (engine.scrollOffsets.containsKey(cursor)) {
        total += engine.scrollOf(cursor).dy;
      }
      cursor = _arena.flatParent(cursor);
    }
    return total;
  }

  double _scrolledLeft(int node) {
    var total = 0.0;
    var cursor = _arena.flatParent(node);
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      if (engine.scrollOffsets.containsKey(cursor)) {
        total += engine.scrollOf(cursor).dx;
      }
      cursor = _arena.flatParent(cursor);
    }
    return total;
  }

  late final int _svgAtom = _arena.atoms.intern('svg');
  late final SvgRenderer _svgRenderer = SvgRenderer(
    arena: _arena,
    styles: engine.styles,
    text: SvgTextStyles(engine.text),
  );

  /// The outermost `<svg>` [node] is drawn in, laid out as a box of the
  /// page, or `null` when [node] is not inside one.
  int? _svgOf(int node) {
    if (!_arena.isElement(node)) return null;
    int? found;
    var cursor = _arena.flatParent(node);
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      if (_arena.tagAtom[cursor] == _svgAtom) found = cursor;
      cursor = _arena.flatParent(cursor);
    }
    return found;
  }

  /// The bounding box of [node], an element inside an `<svg>`, in its own
  /// user space, before its own transform, as `getBBox()` reads it; `null`
  /// for another element or one that is not shown.
  ui.Rect? svgUserBox(int node) {
    final svg = _svgOf(node);
    if (svg == null) return null;
    final content = _svgContent(node, svg);
    if (content == null) return null;
    return _svgRenderer.placeOf(svg, content, node)?.$2;
  }

  List<(double, double)>? _svgCorners(int node, int svg) {
    final content = _svgContent(node, svg);
    if (content == null) return null;
    return _svgRenderer.cornersOf(svg, content, node);
  }

  /// The content box of the `<svg>` [svg] that [node] is drawn in, on the
  /// page, or `null` when either is not shown.
  ui.Rect? _svgContent(int node, int svg) {
    if (!_rendered(svg) || engine.style(node).isDisplayNone) return null;
    final box = engine.borderBoxInDocument(svg);
    final metrics = BoxMetrics(engine.style(svg), box.width, engine.units);
    final content = ui.Rect.fromLTRB(
      box.left + metrics.contentLeft,
      box.top + metrics.contentTop,
      box.right - metrics.borderRight - metrics.paddingRight,
      box.bottom - metrics.borderBottom - metrics.paddingBottom,
    ).translate(0, _stickyShift(svg));
    return content;
  }

  /// The box of an inline element laid out as a box of its own to raise,
  /// lower or centre it: its text's content area around the baseline it
  /// stands on, as for any inline box, or `null` for one laid out in its
  /// block's lines.
  ui.Rect? _alignedInline(int node) {
    if (engine.store.runs[node] == null) return null;
    final baseline = engine.store.baseline[node];
    if (baseline.isNaN) return null;
    final box = engine.borderBoxInDocument(node);
    final area = _contentArea(node);
    final metrics = BoxMetrics(engine.style(node), box.width, engine.units);
    if (engine.writing.inUse && engine.writing.laysOutTurned(node)) {
      // The box's content area, with the padding and border across the
      // lines, centred on the line's middle, as along the line it is the
      // box's own length.
      final across =
          area.ascent +
          area.descent +
          metrics.paddingTop +
          metrics.borderTop +
          metrics.paddingBottom +
          metrics.borderBottom;
      final middle = (box.left + box.right) / 2;
      return ui.Rect.fromLTRB(
        middle - across / 2,
        box.top,
        middle + across / 2,
        box.bottom,
      );
    }
    return ui.Rect.fromLTRB(
      box.left,
      box.top + baseline - area.ascent - metrics.paddingTop - metrics.borderTop,
      box.right,
      box.top +
          baseline +
          area.descent +
          metrics.paddingBottom +
          metrics.borderBottom,
    );
  }

  /// The element `offsetTop` and `offsetLeft` count from: the nearest flat
  /// ancestor that places positioned boxes, a `td`, `th` or `table` around
  /// a box that is not positioned, else `body`; none for the root, `body`, a
  /// fixed box or one that makes no box.
  int offsetParent(int node) {
    const none = DocumentArena.noNode;
    final arena = _arena;
    if (!arena.isElement(node) || !_rendered(node)) return none;
    final tag = arena.tagAtom[node];
    if (tag == Atoms.html || tag == Atoms.body) return none;
    final style = engine.style(node);
    if (style.position == Kw.fixed) return none;
    final positioned = style.position != Kw.staticPosition;
    var cursor = arena.flatParent(node);
    while (cursor != none && arena.isElement(cursor)) {
      final ancestor = engine.style(cursor);
      final ancestorTag = arena.tagAtom[cursor];
      final placesPositioned =
          ancestor.position != Kw.staticPosition ||
          ancestor.containsByTransform;
      final isCell = switch (ancestorTag) {
        Atoms.td || Atoms.th || Atoms.table => !positioned,
        _ => false,
      };
      if (placesPositioned || isCell || ancestorTag == Atoms.body) {
        return cursor;
      }
      cursor = arena.flatParent(cursor);
    }
    return none;
  }

  /// `offsetLeft`, `offsetTop`, `offsetWidth` and `offsetHeight` of [node]:
  /// its border box, or for an inline the bounds of its lines placed at the
  /// first, before transforms, from the padding edge of its offset parent.
  /// Under a `body` that is not positioned, Chrome counts a box in the flow
  /// from the root's border box and an absolute one, placed against the
  /// initial containing block, from the document; `body` itself stands at
  /// 0, 0, as CSSOM has it.
  ui.Rect? offsetBox(int node) {
    final rects = untransformed(node);
    if (rects.isEmpty) return null;
    final bounds = rects.reduce((all, rect) => all.expandToInclude(rect));
    if (_arena.tagAtom[node] == Atoms.body) {
      return ui.Rect.fromLTWH(0, 0, bounds.width, bounds.height);
    }
    final first = rects.first;
    final parent = offsetParent(node);
    var origin = ui.Offset.zero;
    final fromBody =
        parent != DocumentArena.noNode &&
        _arena.tagAtom[parent] == Atoms.body &&
        engine.style(parent).position == Kw.staticPosition;
    if (fromBody) {
      if (!engine.pageTurned && engine.style(node).position != Kw.absolute) {
        origin = engine.borderBoxInDocument(engine.rootElement()).topLeft;
      }
    } else if (parent != DocumentArena.noNode) {
      final box = engine.borderBoxInDocument(parent);
      final metrics = BoxMetrics(engine.style(parent), box.width, engine.units);
      origin = box.topLeft.translate(metrics.borderLeft, metrics.borderTop);
    }
    final scrolled = _scrolledWithin(node, parent);
    return ui.Rect.fromLTWH(
      first.left - origin.dx + scrolled.dx,
      first.top - origin.dy + scrolled.dy,
      bounds.width,
      bounds.height,
    );
  }

  /// How far the boxes from [node]'s parent up to [parent] scrolled [node],
  /// together: an offset is where layout put a box, which no scroll moves.
  ui.Offset _scrolledWithin(int node, int parent) {
    var total = ui.Offset.zero;
    var cursor = _arena.flatParent(node);
    while (cursor != DocumentArena.noNode && _arena.isElement(cursor)) {
      if (engine.scrollOffsets.containsKey(cursor)) {
        total += engine.scrollOf(cursor);
      }
      if (cursor == parent) break;
      cursor = _arena.flatParent(cursor);
    }
    return total;
  }

  /// `clientLeft`, `clientTop`, `clientWidth` and `clientHeight` of [node]:
  /// its left and top border and its padding box, the viewport for the root
  /// element, and nothing for an inline box or one that makes no box.
  ui.Rect clientBox(int node) {
    if (!_arena.isElement(node) || !_rendered(node)) return ui.Rect.zero;
    if (_arena.tagAtom[node] == Atoms.html) {
      return ui.Rect.fromLTWH(
        0,
        0,
        engine.viewportWidth,
        engine.viewportHeight,
      );
    }
    final style = engine.style(node);
    final isInline =
        style.display == Kw.inline && _inlineFragments(node) != null;
    if (isInline || style.display == Kw.contents) return ui.Rect.zero;
    final box = engine.borderBoxInDocument(node);
    final metrics = BoxMetrics(style, box.width, engine.units);
    return ui.Rect.fromLTWH(
      metrics.borderLeft,
      metrics.borderTop,
      math.max(0, box.width - metrics.borderLeft - metrics.borderRight),
      math.max(0, box.height - metrics.borderTop - metrics.borderBottom),
    );
  }

  /// The rects of the part from [start] to [end] of the first [cut] code
  /// units of the text node [node], which the `::first-letter` box of its
  /// parent shows: the white space before the letters is none of the box's.
  List<ui.Rect> _letterRects(
    int node,
    int cut,
    int start,
    int end,
    bool transform,
  ) {
    final box = _arena.pseudoOf(_arena.parentIdx[node], before: true);
    if (!engine.styles.isFirstLetterBox(box)) return const [];
    final content = _arena.firstChildIdx[box];
    if (content == DocumentArena.noNode) return const [];
    final letters = _arena.textOf(content).length;
    final lead = cut - letters;
    final from = math.max(0, start - lead);
    final to = math.min(end, cut) - lead;
    if (to <= from) return const [];
    return _textRects(content, from, to, transform: transform);
  }

  /// One box per line of the text of the text node [node] from [start] to
  /// [end] in its data, transforms applied.
  List<ui.Rect> textRects(int node, int start, int end) =>
      _textRects(node, start, end, transform: true);

  /// The boxes of all the text of the text node [node], as [textRects] has
  /// them, before any transform.
  List<ui.Rect> untransformedText(int node) =>
      _textRects(node, 0, _arena.textOf(node).length, transform: false);

  List<ui.Rect> _textRects(
    int node,
    int start,
    int end, {
    required bool transform,
  }) {
    final arena = _arena;
    if (arena.tagAtom[node] != Atoms.text) return const [];
    // The letters a `::first-letter` box shows come first, from its text.
    if (arena.textCuts.isNotEmpty) {
      if (arena.textCuts[node] case final cut? when start < cut) {
        final letter = _letterRects(node, cut, start, end, transform);
        if (end <= cut) return letter;
        return [
          ...letter,
          ..._textRects(node, cut, end, transform: transform),
        ];
      }
    }
    final parent = arena.flatParent(node);
    if (parent == DocumentArena.noNode || !_rendered(parent)) return const [];
    final located = _spanOf(node);
    if (located == null) return const [];
    final (block, run, span) = located;
    final paragraph = _paragraphOf(run);
    final text = _spaces(node, span, paragraph);
    final marked = run.wrapMarks;
    final indented = run.breakIndent != 0;
    final from = span.paragraphAt(
      _shown(node, span, start, text, marked: marked, indented: indented),
    );
    final shownEnd = span.paragraphAt(
      _shown(node, span, end, text, marked: marked, indented: indented),
      end: true,
    );
    // The joiner after the span is one cluster with its last letter.
    final to = switch (span.joinedAfter && shownEnd == span.end) {
      true => shownEnd + 1,
      false => shownEnd,
    };
    final raised = _moved(parent, block);
    // Text moves with the relatively positioned inline boxes it is in.
    final (across, down) = _relativeShift(parent);
    ui.Rect place(ui.Rect rect) {
      final placed = _inDocument(block, run, rect).translate(across, down);
      return switch (transform) {
        true => _transformed(placed, parent),
        false => placed,
      };
    }

    final rects = <ui.Rect>[];
    final area = _contentArea(parent);
    final firstArea = _firstLineArea(run, parent);
    final preserved = switch (engine.style(node).whiteSpace) {
      Kw.pre || Kw.preWrap || Kw.breakSpaces => true,
      _ => false,
    };
    final segments = _withHangingSpaces(
      node,
      paragraph,
      _withLeadingSpaces(
        node,
        paragraph,
        _withoutIndents(
          paragraph,
          _lineSegments(
            paragraph,
            from,
            to,
            splitTabs: preserved && _arena.textOf(node).contains('\t'),
            ofText: true,
          ),
          indented: indented && preserved,
        ),
      ),
      to,
    );
    final readsRight = switch (paragraph) {
      LaidParagraph(:final script) => script.readsRight,
      _ => false,
    };
    for (var index = 0; index < segments.length; index++) {
      final segment = segments[index];
      final spanned = _combinedBox(
        paragraph,
        segment,
        _onLine(
          paragraph,
          segment,
          _areaOnLine(paragraph, segment, area, firstArea),
        ).translate(0, raised),
      );
      final line = switch (_tabRunWidth(paragraph, segment)) {
        final width? => ui.Rect.fromLTWH(
          spanned.left,
          spanned.top,
          width,
          spanned.height,
        ),
        null => spanned,
      };
      // Spaces that hang at the end of a line, with more of the text on
      // the next, are in no rect of it.
      final hangs =
          index < segments.length - 1 &&
          line.width == 0 &&
          _isSpaces(paragraph, segment);
      if (hangs) continue;
      // A preserved space a line beside a float was ended at, written as a
      // separator, hangs past the line's end in a rect of its own.
      final hanging = switch (_endedBeside(paragraph, segment, to, node)) {
        null => null,
        final room when readsRight => ui.Rect.fromLTRB(
          line.left - room,
          line.top,
          line.left,
          line.bottom,
        ),
        final room => ui.Rect.fromLTRB(
          line.right,
          line.top,
          line.right + room,
          line.bottom,
        ),
      };
      final hangsLeft = hanging != null && readsRight;
      if (hanging != null && hangsLeft) {
        rects.add(place(hanging));
      }
      // Text that reads both ways on a line is a box for each stretch of
      // one direction, from left to right.
      final runs = _directionRuns(paragraph, segment);
      if (runs.isEmpty) {
        rects.add(place(line));
      }
      for (final (left, right) in runs) {
        final piece = ui.Rect.fromLTRB(left, line.top, right, line.bottom);
        rects.add(place(piece));
      }
      if (hanging != null && !hangsLeft) {
        rects.add(place(hanging));
      }
    }
    return rects;
  }

  /// How wide the preserved space is that ends [segment] of the text of
  /// [node], which reaches to [to], where a line beside a float was ended
  /// by writing it as a separator; `null` for any other end.
  double? _endedBeside(
    ui.Paragraph paragraph,
    _Segment segment,
    int to,
    int node,
  ) {
    if (paragraph is! LaidParagraph) return null;
    final plan = paragraph.script.floatPlan;
    if (plan == null || segment.end >= to) return null;
    if (engine.style(node).whiteSpace != Kw.preWrap) return null;
    if (!plan.breaks.contains(segment.end)) return null;
    return engine.text.spaceAdvance(engine.style(node));
  }

  /// [segments] without the indent of `each-line` a line starts with after
  /// a newline, which is in no rect of the text.
  List<_Segment> _withoutIndents(
    ui.Paragraph paragraph,
    List<_Segment> segments, {
    required bool indented,
  }) {
    if (!indented || paragraph is! LaidParagraph) return segments;
    final text = paragraph.text;
    return [
      for (final segment in segments)
        switch (segment.start > 0 &&
            segment.start < segment.end &&
            segment.end <= text.length &&
            text.codeUnitAt(segment.start) == 0xFFFC &&
            text.codeUnitAt(segment.start - 1) == 0x0A) {
          true => (
            start: segment.start + 1,
            end: segment.end,
            left: segment.left,
            right: segment.right,
          ),
          false => segment,
        },
    ];
  }

  /// [segments] of the text of [node] with the spaces a line of `pre-wrap` or
  /// `break-spaces` text starts with in a segment of their own, as Chrome
  /// lists them apart from the words after them.
  List<_Segment> _withLeadingSpaces(
    int node,
    ui.Paragraph paragraph,
    List<_Segment> segments,
  ) {
    final whiteSpace = engine.style(node).whiteSpace;
    final wraps = whiteSpace == Kw.preWrap || whiteSpace == Kw.breakSpaces;
    if (!wraps || paragraph is! LaidParagraph) return segments;
    final text = paragraph.text;
    final apart = <_Segment>[];
    for (final segment in segments) {
      final startsLine =
          segment.end > segment.start &&
          segment.end <= text.length &&
          _startsText(text, paragraph, segment.start);
      var cut = segment.start;
      while (startsLine && cut < segment.end && _isSpaceUnit(text, cut)) {
        cut++;
      }
      final splits = cut > segment.start && cut < segment.end;
      if (!splits) {
        apart.add(segment);
        continue;
      }
      apart
        ..add((
          start: segment.start,
          end: cut,
          left: segment.left,
          right: segment.right,
        ))
        ..add((
          start: cut,
          end: segment.end,
          left: segment.left,
          right: segment.right,
        ));
    }
    return apart;
  }

  /// Whether [offset] is where a line starts that is not the result of
  /// wrapping: the text's start or what follows a forced break, after the
  /// room text-indent leaves.
  static bool _startsText(String text, ui.Paragraph paragraph, int offset) {
    final lineStart = paragraph
        .getLineBoundary(ui.TextPosition(offset: offset))
        .start;
    for (var index = lineStart; index < offset; index++) {
      if (text.codeUnitAt(index) != 0xFFFC) return false;
    }
    return lineStart == 0 || text.codeUnitAt(lineStart - 1) == 0x0A;
  }

  /// Whether the code unit at [index] of [text] is a space, a no-break space
  /// or the zero-width space that follows one in `break-spaces` text.
  static bool _isSpaceUnit(String text, int index) {
    final unit = text.codeUnitAt(index);
    return unit == 0x20 || unit == 0xA0 || unit == 0x200B;
  }

  /// [segments] of the preserved text of [node] with the spaces that hang at
  /// the end of a line in a segment of their own, at their full width, as
  /// Chrome lists them. Where [to], the end of what is measured, is the end
  /// of the line and the spaces fit in the line, they are part of its last
  /// segment instead.
  List<_Segment> _withHangingSpaces(
    int node,
    ui.Paragraph paragraph,
    List<_Segment> segments,
    int to,
  ) {
    if (paragraph is! LaidParagraph) return segments;
    final whiteSpace = engine.style(node).whiteSpace;
    // Spaces that wrap with their words take room, so none of them hangs.
    if (whiteSpace == Kw.breakSpaces) {
      return [
        for (final segment in segments) _open(segment.start, segment.end),
      ];
    }
    if (whiteSpace != Kw.preWrap) return segments;
    final text = paragraph.text;
    final readsRight =
        paragraph.script.blockStyle.keywordOf(Prop.direction) == Kw.rtl;
    final apart = <_Segment>[];
    for (final segment in segments) {
      final wraps = segment.right.isFinite && segment.end <= text.length;
      var content = segment.end;
      while (wraps &&
          content > segment.start &&
          (text[content - 1] == ' ' || text[content - 1] == '\t')) {
        content--;
      }
      if (!wraps || content == segment.end) {
        apart.add(segment);
        continue;
      }
      var spacesRight = 0.0;
      for (final box in paragraph.getBoxesForRange(content, segment.end)) {
        spacesRight = math.max(spacesRight, box.right);
      }
      final fits = spacesRight <= paragraph.width + _hangSlack;
      // Spaces the end of a box follows are not the end of the line.
      final closed = paragraph.script.edgeEnds.containsKey(segment.end);
      if (segment.end == to && (fits || closed)) {
        apart.add(_open(segment.start, segment.end));
        continue;
      }
      // The spaces hang past the end of the line, on its left where it
      // reads from the right, and its boxes are listed from the left.
      if (readsRight) apart.add(_open(content, segment.end));
      if (content > segment.start) {
        apart.add((
          start: segment.start,
          end: content,
          left: segment.left,
          right: segment.right,
        ));
      }
      if (!readsRight) apart.add(_open(content, segment.end));
    }
    return apart;
  }

  static const double _hangSlack = 0.01;

  /// Whether [segment] is some spaces and nothing else.
  bool _isSpaces(ui.Paragraph paragraph, _Segment segment) {
    if (paragraph is! LaidParagraph || segment.end <= segment.start) {
      return false;
    }
    final text = paragraph.text;
    if (segment.end > text.length) return false;
    for (var index = segment.start; index < segment.end; index++) {
      final unit = text.codeUnitAt(index);
      if (unit != 0x20 && unit != 0xA0) return false;
    }
    return true;
  }

  /// Whether [node] and every flat ancestor make a box in the document.
  bool _rendered(int node) {
    var cursor = node;
    while (cursor != DocumentArena.noNode) {
      final tag = _arena.tagAtom[cursor];
      if (tag == Atoms.document) return true;
      if (_arena.isElement(cursor) && engine.style(cursor).isDisplayNone) {
        return false;
      }
      final hidesChildren =
          cursor != node &&
          (_showsNoChildren(tag) || engine.showsObjectPicture(cursor));
      if (hidesChildren) return false;
      cursor = _arena.flatParent(cursor);
    }
    return false;
  }

  /// Whether an element of [tag] shows something of its own in place of its
  /// children, as a media element or a canvas does with a `<source>` or
  /// fallback content.
  static bool _showsNoChildren(int tag) => switch (tag) {
    Atoms.video ||
    Atoms.audio ||
    Atoms.canvas ||
    Atoms.iframe ||
    Atoms.img => true,
    _ => false,
  };

  /// The run of the nearest block holding the text node [node], and its
  /// span.
  (int, InlineRun, InlineSpan)? _spanOf(int node) {
    var block = _arena.flatParent(node);
    while (block != DocumentArena.noNode) {
      if (engine.store.runs[block] case final runs?) {
        for (final run in runs) {
          for (final span in run.spans) {
            if (span.node == node) return (block, run, span);
          }
        }
      }
      block = _arena.flatParent(block);
    }
    return null;
  }

  /// The offset into the text the paragraph shows for [node] that its data
  /// offset [offset] stands for, whitespace collapsed as layout did.
  int _shown(
    int node,
    InlineSpan span,
    int offset,
    _Spaces spaces, {
    bool marked = false,
    bool indented = false,
  }) {
    // The first letter a `::first-letter` box shows is none of the line's.
    final cut = _arena.textOf(node).length - engine.laidText(node).length;
    if (cut > 0) offset = math.max(0, offset - cut);
    final raw = engine.laidText(node);
    final length = span.end - span.start - span.rooms.length - spaces.before;
    final preserves = switch (engine.style(node).whiteSpace) {
      Kw.pre || Kw.preWrap || Kw.breakSpaces => true,
      _ => false,
    };
    if (preserves) {
      return _preservedOffset(node, offset, length, indented: indented);
    }
    // `word-break: break-all` follows each character with a break point.
    final wordBreak = engine.style(node).keywordOf(Prop.wordBreak);
    final breaksAll = LineBreakRules.breaksAll(engine.style(node));
    final keepsAll = wordBreak == Kw.keepAll;
    // Text kept on its line in a paragraph that wraps has a word joiner
    // wherever the text engine could break it (LineBreakRules.keepWhole).
    final keepsWhole = _keptWhole(node);
    // Text beside floats has a mark where it may wrap without a space.
    final marksWraps = marked && wordBreak == Kw.normal;
    var shown = 0;
    var afterSpace = false;
    // `pre-line` keeps its line breaks, and the paragraph writes a
    // zero-width space before each that follows another.
    final keepsBreaks = engine.style(node).whiteSpace == Kw.preLine;
    var afterBreak = false;
    // A space a mark of LineBreakRules.markSpaceWraps follows, past the
    // leading spaces of the text.
    final marksSpaces =
        !breaksAll && engine.style(node).whiteSpace == Kw.normal;
    var seenWord = false;
    final transform = engine.style(node).textTransform;
    // The character before, as the paragraph holds it, for the marks of
    // LineBreakRules.markPairs; none before a space that starts the text.
    var previous = -1;
    final end = offset.clamp(0, raw.length);
    for (var index = 0; index < end; index++) {
      final unit = raw.codeUnitAt(index);
      final wordBefore = seenWord;
      final isSpace =
          unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0C;
      final marked =
          marksSpaces &&
          seenWord &&
          afterSpace &&
          !isSpace &&
          LineBreakRules.wrapsBefore(unit);
      if (marked) shown++;
      if (!isSpace) seenWord = true;
      if (keepsBreaks && unit == 0x0A) {
        if (afterBreak) shown += 2;
        if (!afterSpace) shown++;
        afterSpace = true;
        afterBreak = true;
        continue;
      }
      if (!isSpace) afterBreak = false;
      if (isSpace && afterSpace) continue;
      afterSpace = isSpace;
      final before = previous;
      previous = switch (isSpace) {
        true when wordBefore => 0x20,
        true => -1,
        false => unit,
      };
      final isHighSurrogate = unit >= 0xD800 && unit <= 0xDBFF;
      shown += switch (breaksAll && !isSpace && !isHighSurrogate) {
        true => 2,
        false => 1,
      };
      shown += _casedExtra(transform, unit);
      if (marksWraps && WrapMarks.follows(raw, index)) shown++;
      final next = switch (index + 1 < raw.length) {
        true => raw.codeUnitAt(index + 1),
        false => -1,
      };
      if (keepsWhole) {
        if (LineBreakRules.joinsAfter(unit, next)) shown++;
        if (next >= 0 && LineBreakRules.joinsIdeographs(unit, next)) shown++;
        continue;
      }
      final paired =
          !breaksAll &&
          index + 1 < raw.length &&
          LineBreakRules.markAfter(before, unit, raw.codeUnitAt(index + 1)) !=
              0;
      if (paired) shown++;
      // `keep-all` writes a word joiner between letters a line may not
      // break between.
      final kept =
          keepsAll &&
          !paired &&
          index + 1 < raw.length &&
          LineBreakRules.joinsIdeographs(unit, raw.codeUnitAt(index + 1));
      if (kept) shown++;
    }
    // A leading space the line or the text before already ended in is not
    // in the paragraph.
    final startsWithSpace =
        raw.isNotEmpty && raw.trimLeft().length < raw.length;
    if (startsWithSpace &&
        _collapsedLength(raw) > length + spaces.after &&
        shown > 0) {
      shown--;
    }
    return spaces.before + shown.clamp(0, length + spaces.after);
  }

  /// The offset into the text the paragraph shows for [node] of the preserved
  /// text before data offset [offset]: one unit for each character, but
  /// where a space is written as several, or a tab as eight spaces.
  /// The code units more than one that `text-transform` writes [unit] in:
  /// a capital `ß` is `SS`.
  static int _casedExtra(int transform, int unit) => switch (transform) {
    Kw.uppercase => TextTransform.upperExtra(unit),
    Kw.lowercase => TextTransform.lowerExtra(unit),
    _ => 0,
  };

  int _casedExtraBefore(int node, int offset) {
    final transform = engine.style(node).textTransform;
    if (transform != Kw.uppercase && transform != Kw.lowercase) return 0;
    final raw = _arena.textOf(node);
    final end = math.min(offset, raw.length);
    var extra = 0;
    for (var index = 0; index < end; index++) {
      extra += _casedExtra(transform, raw.codeUnitAt(index));
    }
    return extra;
  }

  int _preservedOffset(
    int node,
    int offset,
    int length, {
    bool indented = false,
  }) {
    final whiteSpace = engine.style(node).whiteSpace;
    if (whiteSpace != Kw.breakSpaces && indented) {
      // Each line a newline starts in the node has the indent of
      // `each-line` before it.
      final raw = _arena.textOf(node);
      final end = math.min(offset, raw.length);
      var indents = 0;
      for (var index = 0; index < end; index++) {
        final starts = raw.codeUnitAt(index) == 0x0A && index + 1 < raw.length;
        if (starts) indents++;
      }
      return (offset + indents).clamp(0, length);
    }
    if (whiteSpace != Kw.breakSpaces) {
      final joiners = _joinersBefore(node, offset);
      final cased = _casedExtraBefore(node, offset);
      return (offset + _blankLinesBefore(node, offset) + joiners + cased).clamp(
        0,
        length,
      );
    }
    final raw = _arena.textOf(node);
    final end = offset.clamp(0, raw.length);
    var shown = 0;
    for (var index = 0; index < end; index++) {
      shown += PreservedSpace.unitsOf(whiteSpace, raw.codeUnitAt(index));
    }
    return shown.clamp(0, length);
  }

  /// How many marks the paragraph holds in the text of [node] before data
  /// offset [offset] where Chrome breaks a line between two characters
  /// otherwise than the text engine (LineBreakRules.markPairs), unless
  /// every character is a break point, and the word joiners `keep-all`
  /// writes between letters.
  int _joinersBefore(int node, int offset) {
    final style = engine.style(node);
    if (LineBreakRules.breaksAll(style)) return 0;
    final text = _arena.textOf(node);
    if (_keptWhole(node)) return LineBreakRules.wholeBefore(text, offset);
    final marks = LineBreakRules.marksBefore(text, offset);
    if (style.keywordOf(Prop.wordBreak) != Kw.keepAll) return marks;
    return marks + LineBreakRules.keptBefore(text, offset);
  }

  /// Whether the text [node] is kept on its line in a paragraph that wraps,
  /// as `white-space: nowrap` or `pre` keeps an inline box's.
  bool _keptWhole(int node) {
    final kept = switch (engine.style(node).whiteSpace) {
      Kw.nowrap || Kw.pre => true,
      _ => false,
    };
    if (!kept) return false;
    var block = _arena.flatParent(node);
    while (block != DocumentArena.noNode &&
        _arena.isElement(block) &&
        engine.style(block).display == Kw.inline) {
      block = _arena.flatParent(block);
    }
    if (block == DocumentArena.noNode || !_arena.isElement(block)) return false;
    final keepsLines = switch (engine.style(block).whiteSpace) {
      Kw.nowrap || Kw.pre => true,
      _ => false,
    };
    if (!keepsLines) return true;
    // A block that keeps its lines wraps after all, and keeps its own text
    // whole, when a box in it sets its text back to wrapping.
    return _wrapsInside[block] ??= InlineBuilder.holdsWrappingText(engine, [
      for (
        var child = _arena.flatFirstChild(block);
        child != DocumentArena.noNode;
        child = _arena.flatNextSibling(child)
      )
        child,
    ]);
  }

  /// Whether each block asked of keeps its lines but holds text that wraps
  /// (see [InlineBuilder.holdsWrappingText]), by node.
  final Map<int, bool> _wrapsInside = {};

  /// How many of the new lines of [node] before data offset [offset] follow
  /// another: the paragraph writes a zero-width space before each, to give
  /// the empty line between them a glyph.
  int _blankLinesBefore(int node, int offset) {
    final raw = _arena.textOf(node);
    final end = math.min(offset, raw.length);
    var blanks = 0;
    for (var index = 1; index < end; index++) {
      final follows =
          raw.codeUnitAt(index) == 0x0A && raw.codeUnitAt(index - 1) == 0x0A;
      if (follows) blanks++;
    }
    return blanks;
  }

  /// The spaces beside the slice [span] of the paragraph that belong to the
  /// text node [node] or not, and the line breaks before it that do not.
  /// Collapsed white space leaves a space that
  /// ends a text node to layout, which writes it when the next thing is: at
  /// the start of the next text's slice, or on its own, so the slice of the
  /// node leaves it out where Chrome counts it with the node, and the slice
  /// that starts with it holds a space the node does not.
  _Spaces _spaces(int node, InlineSpan span, ui.Paragraph paragraph) {
    if (paragraph is! LaidParagraph) return _noSpaces;
    final raw = _arena.textOf(node);
    if (raw.isEmpty) return _noSpaces;
    final preserves = switch (engine.style(node).whiteSpace) {
      Kw.pre || Kw.preWrap || Kw.breakSpaces => true,
      _ => false,
    };
    if (preserves) return _noSpaces;
    final text = paragraph.text;
    bool isSpaceAt(int index) =>
        index >= 0 &&
        index < text.length &&
        (text.codeUnitAt(index) == 0x20 || text.codeUnitAt(index) == 0xA0);
    // What stands before the node's own text: the space, or the line breaks
    // of a `<br>`, that were pending when its text was written.
    var before = 0;
    if (!_isSpace(raw.codeUnitAt(0))) {
      var index = span.start;
      while (index < span.end - 1) {
        final unit = text.codeUnitAt(index);
        if (unit != 0x20 && unit != 0xA0 && unit != 0x0A && unit != 0x200B) {
          break;
        }
        index++;
      }
      // No-break spaces the node starts with are its own.
      var own = 0;
      while (own < raw.length && raw.codeUnitAt(own) == 0xA0) {
        own++;
      }
      before = math.max(0, index - span.start - own);
    } else if (raw.codeUnitAt(0) != 0x0A) {
      // A node that starts with a space it collapses at the start of a
      // line still has the line breaks of a <br> before it in its slice.
      var index = span.start;
      while (index < span.end - 1) {
        final unit = text.codeUnitAt(index);
        if (unit != 0x0A && unit != 0x200B) break;
        index++;
      }
      before = index - span.start;
    }
    final after = switch (_isSpace(raw.codeUnitAt(raw.length - 1)) &&
        isSpaceAt(span.end)) {
      true => 1,
      false => 0,
    };
    return (before: before, after: after);
  }

  static bool _isSpace(int unit) =>
      unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0C;

  static int _collapsedLength(String raw) {
    var count = 0;
    var afterSpace = false;
    for (var index = 0; index < raw.length; index++) {
      final unit = raw.codeUnitAt(index);
      final isSpace =
          unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0C;
      if (isSpace && afterSpace) continue;
      afterSpace = isSpace;
      count++;
    }
    return count;
  }

  /// The line fragments of the inline element [node], or `null` when no
  /// line holds anything of it.
  List<ui.Rect>? _inlineFragments(int node) {
    var block = _arena.flatParent(node);
    while (block != DocumentArena.noNode) {
      if (engine.store.runs[block] case final runs?) {
        final fragments = <ui.Rect>[];
        final keys = <int>[];
        for (final run in runs) {
          final range = _rangeIn(run, node, block);
          if (range == null) continue;
          final pieces = _fragmentsIn(
            block,
            run,
            node,
            _withSpace(run, node, block, range),
          );
          fragments.addAll(pieces);
          final key = _firstInside(run, node, block);
          keys.addAll([for (final _ in pieces) key]);
        }
        if (fragments.isNotEmpty) {
          return _withBlocks(node, _withEdges(node, block, fragments), keys);
        }
      }
      block = _arena.flatParent(block);
    }
    return null;
  }

  /// The first node of [run] at or below [node], in document order as
  /// parsed, to order its fragments against the blocks [node] holds.
  int _firstInside(InlineRun run, int node, int block) {
    var first = 1 << 30;
    for (final span in run.spans) {
      if (_isInside(span.node, node, block)) first = math.min(first, span.node);
    }
    for (final box in run.boxes) {
      if (_isInside(box.node, node, block)) first = math.min(first, box.node);
    }
    for (final box in run.atomicAt.keys) {
      if (box != node && _isInside(box, node, block)) {
        first = math.min(first, box);
      }
    }
    return first;
  }

  /// [fragments] of the inline [node], keyed by [keys], with the border
  /// boxes of the blocks it was split around, in order, as Chrome lists the
  /// pieces of a split inline.
  List<ui.Rect> _withBlocks(int node, List<ui.Rect> fragments, List<int> keys) {
    final blocks = <(int, ui.Rect)>[];
    final blockNodes = <int>[];
    // A generated box that is a block splits the inline as an element does:
    // `::before` ahead of what the inline holds, `::after` past it.
    void generated(int parent, {required bool before}) {
      if (_arena.pseudoNodes.isEmpty) return;
      final pseudo = _arena.pseudoOf(parent, before: before);
      if (pseudo == DocumentArena.noNode) return;
      final style = engine.style(pseudo);
      final isBlock =
          !style.isDisplayNone &&
          !style.isOutOfFlow &&
          engine.classify(pseudo) == FlowKind.block &&
          style.display != Kw.inline;
      if (!isBlock) return;
      final key = switch (before) {
        true => parent,
        false => 1 << 30,
      };
      blocks.add((key, engine.borderBoxInDocument(pseudo)));
      blockNodes.add(pseudo);
    }

    void collect(int parent) {
      generated(parent, before: true);
      var child = _arena.flatFirstChild(parent);
      while (child != DocumentArena.noNode) {
        if (_arena.isElement(child)) {
          final display = engine.style(child).display;
          switch (display) {
            case Kw.inline:
              collect(child);
            case Kw.none ||
                Kw.contents ||
                Kw.inlineBlock ||
                Kw.inlineFlex ||
                Kw.inlineGrid ||
                Kw.inlineTable:
              break;
            // A float is no block the inline is split around, so its box
            // is not among the inline's, as in Chrome.
            default:
              final style = engine.style(child);
              if (!style.isOutOfFlow && !style.isFloat) {
                blocks.add((child, engine.borderBoxInDocument(child)));
                blockNodes.add(child);
              }
          }
        }
        child = _arena.flatNextSibling(child);
      }
      generated(parent, before: false);
    }

    collect(node);
    if (blocks.isEmpty) return fragments;
    // Fragments of one run share a key and keep their order.
    final keyed =
        [
          for (var index = 0; index < fragments.length; index++)
            (keys[index], index, fragments[index], DocumentArena.noNode),
          for (var index = 0; index < blocks.length; index++)
            (blocks[index].$1, 0, blocks[index].$2, blockNodes[index]),
        ]..sort(
          (a, b) => switch (a.$1.compareTo(b.$1)) {
            0 => a.$2.compareTo(b.$2),
            final order => order,
          },
        );
    final rects = [for (final (_, _, rect, _) in keyed) rect];
    // A piece that ends at a block or starts at one has an empty piece past
    // it, as Chrome lists the box the inline goes on in: on the next line
    // when text follows, as tall as the inline's text there.
    final (_, _, _, lastBlock) = keyed.last;
    if (lastBlock != DocumentArena.noNode) {
      final (left, _, _) = _contentAcross(node);
      final end =
          rects.last.bottom + _finite(engine.store.marginBottom[lastBlock]);
      final height = switch (_flowsAround(node, after: true)) {
        true => _textHeight(node),
        false => 0.0,
      };
      rects.add(ui.Rect.fromLTWH(left, end, 0, height));
    }
    final (_, _, _, firstBlock) = keyed.first;
    final opens =
        firstBlock != DocumentArena.noNode && !_flowsAround(node, after: false);
    if (opens) {
      final (left, _, contentTop) = _contentAcross(node);
      final top = rects.first.top;
      final margin = top - _finite(engine.store.marginTop[firstBlock]);
      final start = math.min(top, math.max(margin, contentTop));
      rects.insert(0, ui.Rect.fromLTWH(left, start, 0, 0));
    }
    return rects;
  }

  /// The height of the text of the inline [node]: its font's ascent and
  /// descent.
  double _textHeight(int node) {
    final font = engine.text.freshBoxes.font(engine.style(node));
    return font.ascent + font.descent;
  }

  /// Whether anything in the flow follows the inline [node] (with [after])
  /// or comes before it, short of the block it stands in.
  bool _flowsAround(int node, {required bool after}) {
    var cursor = node;
    while (true) {
      final parent = _arena.flatParent(cursor);
      if (parent == DocumentArena.noNode || !_arena.isElement(parent)) {
        return false;
      }
      var child = _arena.flatFirstChild(parent);
      var past = false;
      while (child != DocumentArena.noNode) {
        if (child == cursor) {
          past = true;
        } else if (past == after && _showsInFlow(child)) {
          return true;
        }
        child = _arena.flatNextSibling(child);
      }
      if (engine.style(parent).display != Kw.inline) return false;
      cursor = parent;
    }
  }

  bool _showsInFlow(int node) {
    if (_arena.tagAtom[node] == Atoms.text) {
      return _arena.textOf(node).trim().isNotEmpty;
    }
    if (!_arena.isElement(node)) return false;
    final style = engine.style(node);
    return !style.isDisplayNone && !style.isOutOfFlow;
  }

  /// The paragraph range of [node] in [run]: its own, or for an inline split
  /// around a block, the one its pieces in the run cover.
  (int, int)? _rangeIn(InlineRun run, int node, int block) {
    for (final box in run.boxes) {
      if (box.node == node) return (box.start, box.end);
    }
    var start = 1 << 30;
    var end = -1;
    void take(int item, int from, int to) {
      if (!_isInside(item, node, block)) return;
      start = math.min(start, from);
      end = math.max(end, to);
    }

    for (final span in run.spans) {
      take(span.node, span.start, span.end);
    }
    for (final box in run.boxes) {
      take(box.node, box.start, box.end);
    }
    // Boxes inside count, the box itself is no inline: a replaced element
    // set inline is atomic.
    for (final MapEntry(key: box, value: at) in run.atomicAt.entries) {
      if (box != node) take(box, at, at + 1);
    }
    if (end < 0) return null;
    return (start, end);
  }

  /// [range] of [node] in [run], one longer when its last text ends in a
  /// space the paragraph holds after it, as Chrome counts it in the box.
  (int, int) _withSpace(InlineRun run, int node, int block, (int, int) range) {
    final (start, end) = range;
    for (final span in run.spans) {
      if (span.end != end || !_isInside(span.node, node, block)) continue;
      final paragraph = _paragraphOf(run);
      if (_spaces(span.node, span, paragraph).after > 0) {
        return (start, end + 1);
      }
    }
    return range;
  }

  /// Whether [item] is [node] or below it, short of [block].
  bool _isInside(int item, int node, int block) {
    var cursor = item;
    while (cursor != DocumentArena.noNode && cursor != block) {
      if (cursor == node) return true;
      cursor = _arena.flatParent(cursor);
    }
    return false;
  }

  /// The content boxes of [node] on each line of [run] that [range] covers,
  /// as tall as its own font's ascent and descent around the line's
  /// baseline, as Chrome sizes an inline box whatever it holds.
  List<ui.Rect> _fragmentsIn(
    int block,
    InlineRun run,
    int node,
    (int, int) range,
  ) {
    final paragraph = _paragraphOf(run);
    final area = _contentArea(node);
    final firstArea = _firstLineArea(run, node);
    final raised = _moved(node, block);
    final (start, end) = range;
    final fragments = <ui.Rect>[];
    final flat = area.ascent + area.descent == 0;
    final segments = _withHangingSpaces(
      node,
      paragraph,
      _lineSegments(paragraph, start, end),
      end,
    );
    for (final segment in _withLeadingSpaces(node, paragraph, segments)) {
      // The fragment of a forced break has no area in a font of no size,
      // and Chrome leaves it out.
      final emptyBreak = flat && segment.start == segment.end && end > start;
      if (emptyBreak) continue;
      final line = _onLine(
        paragraph,
        segment,
        _areaOnLine(paragraph, segment, area, firstArea),
      ).translate(0, raised);
      fragments.add(_inDocument(block, run, line));
    }
    return fragments;
  }

  /// How far below the baseline the inline boxes from [node] up to [block]
  /// move what they hold: boxes centred with `vertical-align: middle` stand
  /// off it.
  double _moved(int node, int block) {
    var moved = 0.0;
    var cursor = node;
    while (cursor != block && cursor != DocumentArena.noNode) {
      final parent = _arena.flatParent(cursor);
      if (parent == DocumentArena.noNode) break;
      final style = engine.style(cursor);
      moved += engine.text.dropOf(style, engine.style(parent));
      cursor = parent;
    }
    return moved;
  }

  /// Adds [node]'s padding and border: above and below every fragment, on
  /// the start of the first and the end of the last.
  List<ui.Rect> _withEdges(int node, int block, List<ui.Rect> fragments) {
    final writing = engine.writing;
    if (writing.inUse && writing.laysOutTurned(block)) {
      return _withVerticalEdges(node, block, fragments);
    }
    final metrics = BoxMetrics(engine.style(node), 0, engine.units);
    final top = metrics.paddingTop + metrics.borderTop;
    final bottom = metrics.paddingBottom + metrics.borderBottom;
    final left = metrics.paddingLeft + metrics.borderLeft;
    final right = metrics.paddingRight + metrics.borderRight;
    // The first fragment keeps the start of the box and the last its end:
    // the left side and the right for a box that reads from the left, the
    // right side and the left for one that reads from the right. Every
    // fragment of a cloned box has its end, which took no room in its line.
    final style = engine.style(node);
    final reads = style.keywordOf(Prop.direction) == Kw.rtl;
    final clones = style.keywordOf(Prop.boxDecorationBreak) == Kw.clone;
    final last = fragments.length - 1;
    final leftFragment = switch (reads) {
      true => last,
      false => 0,
    };
    final rightFragment = last - leftFragment;
    return [
      for (var index = 0; index <= last; index++)
        ui.Rect.fromLTRB(
          fragments[index].left -
              switch (index == leftFragment || (clones && reads)) {
                true => left,
                false => 0.0,
              },
          fragments[index].top - top,
          fragments[index].right +
              switch (index == rightFragment || (clones && !reads)) {
                true => right,
                false => 0.0,
              },
          fragments[index].bottom + bottom,
        ),
    ];
  }

  /// [_withEdges] for an inline element in lines that run down: the
  /// fragments are in the page's frame, so the sides are those written,
  /// left and right across the lines and top and bottom along them, and
  /// the start of the lines is at the top unless the direction is
  /// right to left or the lines are `sideways-lr`.
  List<ui.Rect> _withVerticalEdges(
    int node,
    int block,
    List<ui.Rect> fragments,
  ) {
    final metrics = BoxMetrics(engine.styles.styleOf(node), 0, engine.units);
    final rtl =
        engine.styles.styleOf(block).keywordOf(Prop.direction) == Kw.rtl;
    final upwards = switch (engine.writing.modeOf(block)) {
      Kw.sidewaysLr => !rtl,
      _ => rtl,
    };
    final top = metrics.paddingTop + metrics.borderTop;
    final bottom = metrics.paddingBottom + metrics.borderBottom;
    final start = switch (upwards) {
      true => bottom,
      false => top,
    };
    final end = switch (upwards) {
      true => top,
      false => bottom,
    };
    final last = fragments.length - 1;
    return [
      for (var index = 0; index <= last; index++)
        ui.Rect.fromLTRB(
          fragments[index].left - metrics.paddingLeft - metrics.borderLeft,
          fragments[index].top -
              switch ((upwards, index == last)) {
                (true, true) => end,
                (false, _) when index == 0 => start,
                _ => 0.0,
              },
          fragments[index].right + metrics.paddingRight + metrics.borderRight,
          fragments[index].bottom +
              switch ((upwards, index == 0)) {
                (true, true) => start,
                (false, _) when index == last => end,
                _ => 0.0,
              },
        ),
    ];
  }

  /// [from] to [to] cut where lines of [paragraph] break, each piece with
  /// the right edge of its line's content, so spaces a soft break left at
  /// the end of a line are not counted, as Chrome leaves them out.
  /// [ofText] when the range is the text of a node, whose own new lines
  /// end its lines.
  List<_Segment> _lineSegments(
    ui.Paragraph paragraph,
    int from,
    int to, {
    bool splitTabs = false,
    bool ofText = false,
  }) {
    if (to <= from) return [_open(from, from)];
    final segments = <_Segment>[];
    // A line read from the right ends at its left, where Chrome lists the
    // new line of text that ends it before the line's text, and a `<br>`
    // after it.
    final readsRight =
        ofText && paragraph is LaidParagraph && paragraph.script.readsRight;
    var lineFirst = segments.length;
    var cursor = from;
    while (cursor < to) {
      final line = paragraph.getLineBoundary(ui.TextPosition(offset: cursor));
      // A forced break ends its line with an empty fragment, as Chrome
      // lists the `<br>`.
      if (line.end <= cursor) {
        // A space written as a break to end its line is not one.
        final forced =
            paragraph is LaidParagraph &&
            paragraph.script.isForcedBreak(cursor);
        if (!forced) {
          switch (readsRight) {
            case true:
              segments.insert(lineFirst, _open(cursor, cursor));
            case false:
              segments.add(_open(cursor, cursor));
          }
        }
        cursor++;
        lineFirst = segments.length;
        continue;
      }
      lineFirst = segments.length;
      final lineEnd = math.min(line.end, to);
      final metrics = switch (paragraph.getLineNumberAt(cursor)) {
        final number? => paragraph.getLineMetricsAt(number),
        null => null,
      };
      final (left, right) = switch (metrics) {
        final known? when !known.hardBreak => (
          known.left,
          known.left + known.width,
        ),
        _ => (double.negativeInfinity, double.infinity),
      };
      // The zero-width space an empty line of text is written with is no
      // fragment of it: the new line that ends the line is.
      final blank =
          ofText &&
          paragraph is LaidParagraph &&
          _onlyZeroWidth(paragraph.text, cursor, lineEnd);
      switch (splitTabs) {
        case _ when blank:
          break;
        case true:
          _splitAtTabs(paragraph, segments, cursor, lineEnd, left, right);
        case false:
          segments.add((start: cursor, end: lineEnd, left: left, right: right));
      }
      cursor = lineEnd;
    }
    return segments;
  }

  /// Whether [text] from [start] to [end] is zero-width spaces alone.
  static bool _onlyZeroWidth(String text, int start, int end) {
    if (end <= start || end > text.length) return false;
    for (var index = start; index < end; index++) {
      if (text.codeUnitAt(index) != 0x200B) return false;
    }
    return true;
  }

  /// The zero-width space that lets a line break after a tab of
  /// `break-spaces` text, which belongs to the tab.
  static const String _zeroWidth = '\u200B';

  /// How wide the tabs of [segment] are together when it is nothing else but
  /// tabs written as spaces: those that hang at the end of a line the text
  /// engine puts all at its end, each as far across as the tab is wide, so
  /// the room they take is the sum of theirs. `null` for any other segment.
  double? _tabRunWidth(ui.Paragraph paragraph, _Segment segment) {
    if (paragraph is! LaidParagraph || segment.end <= segment.start) {
      return null;
    }
    final text = paragraph.text;
    if (segment.end > text.length) return null;
    var width = 0.0;
    for (var index = segment.start; index < segment.end; index++) {
      if (text.codeUnitAt(index) != 0x09) return null;
      final boxes = paragraph.getBoxesForRange(index, index + 1);
      if (boxes.isEmpty) return null;
      width += boxes.first.right - boxes.first.left;
    }
    return width;
  }

  static bool _isTabAt(String text, int index) {
    final unit = text.codeUnitAt(index);
    return unit == 0xFFFC || unit == 0x09;
  }

  /// Adds [from] to [to] to [segments], cut around the tabs in it, each run
  /// of which is a fragment of its own, as Chrome lists them. A tab is the
  /// room a paragraph keeps for one in the place of a character.
  void _splitAtTabs(
    ui.Paragraph paragraph,
    List<_Segment> segments,
    int from,
    int to,
    double left,
    double right,
  ) {
    if (paragraph is! LaidParagraph) {
      segments.add((start: from, end: to, left: left, right: right));
      return;
    }
    final text = paragraph.text;
    final last = math.min(to, text.length);
    var start = from;
    var index = from;
    while (index < last) {
      final unit = text.codeUnitAt(index);
      if (unit != 0xFFFC && unit != 0x09) {
        index++;
        continue;
      }
      if (index > start) {
        segments.add((start: start, end: index, left: left, right: right));
      }
      var run = index + 1;
      while (run < last && (_isTabAt(text, run) || text[run] == _zeroWidth)) {
        run++;
      }
      segments.add((start: index, end: run, left: left, right: right));
      start = run;
      index = run;
    }
    if (start < to) {
      segments.add((start: start, end: to, left: left, right: right));
    }
  }

  /// [line], the box of [segment], as thick across the line as the text is
  /// wide when [segment] is text of `text-combine-upright`, centred where it
  /// was: Chrome sizes the box of combined text by the text it sets across,
  /// not by the line it stands on.
  ui.Rect _combinedBox(ui.Paragraph paragraph, _Segment segment, ui.Rect line) {
    if (paragraph is! LaidParagraph) return line;
    for (final stretch in paragraph.script.uprights) {
      if (!stretch.combined || stretch.start != segment.start) continue;
      final thickness = engine.text.combined
          .fit(stretch.style, stretch.text)
          .thickness;
      final middle = (line.top + line.bottom) / 2;
      return ui.Rect.fromLTRB(
        line.left,
        middle - thickness / 2,
        line.right,
        middle + thickness / 2,
      );
    }
    return line;
  }

  /// The box of [segment] on its line: as wide as its glyphs, or a caret
  /// where it holds none, and as tall as [area] around the line's baseline,
  /// as Chrome sizes inline boxes and text whatever else the line holds.
  ui.Rect _onLine(
    ui.Paragraph paragraph,
    _Segment segment,
    ({double ascent, double descent}) area,
  ) {
    final caret = _caret(paragraph, segment.start);
    final lineNumber =
        paragraph.getLineNumberAt(segment.start) ??
        paragraph.getLineNumberAt(math.max(0, segment.start - 1)) ??
        0;
    final baseline = switch (paragraph.getLineMetricsAt(lineNumber)) {
      final metrics? => metrics.baseline,
      null => caret.bottom,
    };
    final (left, right) =
        _extentOf(paragraph, segment) ?? (caret.left, caret.left);
    return ui.Rect.fromLTRB(
      left,
      baseline - area.ascent,
      right,
      baseline + area.descent,
    );
  }

  /// The left and right of the glyphs of [segment], or `null` when it holds
  /// none.
  (double, double)? _extentOf(ui.Paragraph paragraph, _Segment segment) {
    double? left;
    double? right;
    // The spaces a soft break left at the end of the line are in no box of
    // it, where the line reads from the right as well as where it reads from
    // the left.
    var end = segment.end;
    final lastOffset = math.max(0, segment.end - 1);
    final lineNumber = paragraph.getLineNumberAt(lastOffset) ?? 0;
    final lineEnd = paragraph
        .getLineBoundary(ui.TextPosition(offset: lastOffset))
        .end;
    // The zero-width space a space before a mark is followed by, written
    // with the text after, ends the line the space ends.
    final markedEnd =
        paragraph is LaidParagraph &&
        lineEnd == segment.end + 1 &&
        segment.end < paragraph.text.length &&
        paragraph.text.codeUnitAt(segment.end) == 0x200B;
    final softBreak =
        lineNumber < paragraph.numberOfLines - 1 &&
        (lineEnd == segment.end || markedEnd);
    if (segment.right.isFinite && softBreak && paragraph is LaidParagraph) {
      final text = paragraph.text;
      var content = end;
      // The zero-width space after a space a line may wrap at goes with it.
      while (content > segment.start &&
          content <= text.length &&
          (text[content - 1] == ' ' || text[content - 1] == '\u200B')) {
        content--;
      }
      if (content > segment.start) end = content;
    }
    final boxes = paragraph.getBoxesForRange(segment.start, end);
    // The bidi controls around what a box holds take no room and stand
    // where the text engine read them, which the boxes ordered by their
    // levels may have left: they are no part of the box beside glyphs.
    final anyWide = boxes.any((box) => box.right > box.left);
    for (final box in boxes) {
      if (anyWide && box.right <= box.left) continue;
      // Spaces a soft break left at the end of a line hang past the edge
      // the content ends at, to the left of a line that reads from the right.
      final held = math.max(box.left, segment.left);
      left = math.min(left ?? held, held);
      final clipped = math.min(box.right, segment.right);
      right = math.max(right ?? clipped, clipped);
    }
    if (left == null || right == null) return null;
    return (left, math.max(left, right));
  }

  /// The left and right of each stretch of one direction in [segment], from
  /// left to right, or none when the segment reads one way: Skia boxes the
  /// text a run at a time, and runs of a direction that touch are one stretch.
  List<(double, double)> _directionRuns(
    ui.Paragraph paragraph,
    _Segment segment,
  ) {
    final boxes = paragraph.getBoxesForRange(segment.start, segment.end);
    if (boxes.length < 2) return const [];
    final first = boxes.first.direction;
    if (boxes.every((box) => box.direction == first)) return const [];
    final held = [
      for (final box in boxes)
        (
          left: math.max(box.left, segment.left),
          right: math.min(box.right, segment.right),
          direction: box.direction,
        ),
    ]..sort((a, b) => a.left.compareTo(b.left));
    final runs = <(double, double, ui.TextDirection)>[];
    for (final box in held) {
      // A box that hangs outside the content, such as a space at the end of
      // a line, is clipped to nothing and stands for no stretch.
      if (box.right <= box.left) continue;
      if (runs.isNotEmpty) {
        final (left, right, direction) = runs.last;
        final joins =
            direction == box.direction && box.left <= right + _hangSlack;
        if (joins) {
          runs[runs.length - 1] = (left, math.max(right, box.right), direction);
          continue;
        }
      }
      runs.add((box.left, box.right, box.direction));
    }
    return switch (runs.length < 2) {
      true => const [],
      false => [for (final (left, right, _) in runs) (left, right)],
    };
  }

  /// A caret before [offset]: its left edge, the line's top and height.
  ui.Rect _caret(ui.Paragraph paragraph, int offset) {
    final lineNumber =
        paragraph.getLineNumberAt(offset) ??
        paragraph.getLineNumberAt(math.max(0, offset - 1)) ??
        0;
    final line = paragraph.getLineMetricsAt(lineNumber);
    final x = _edgeAt(paragraph, offset, lineNumber) ?? line?.left ?? 0.0;
    if (line == null) return ui.Rect.fromLTWH(x, 0, 0, 0);
    return ui.Rect.fromLTWH(
      x,
      line.baseline - line.ascent,
      0,
      line.ascent + line.descent,
    );
  }

  /// How far text is looked through for a glyph that has a place, past
  /// those of a font of no size.
  static const int _reach = 4096;

  /// Where a caret before [offset] stands on line [lineNumber]: the edge
  /// the glyph at it is read from (its right where it reads from the
  /// right), or the edge the glyph before it is read to. Text
  /// in a font of no size has glyphs that stand nowhere, so the nearest
  /// glyph that has a place on the line says where it is.
  double? _edgeAt(ui.Paragraph paragraph, int offset, int lineNumber) {
    bool stands(ui.GlyphInfo? glyph) =>
        glyph != null &&
        glyph.graphemeClusterCodeUnitRange.end >
            glyph.graphemeClusterCodeUnitRange.start;
    final here = paragraph.getGlyphInfoAt(offset);
    if (here != null && stands(here)) return _startOf(here);
    for (var step = 1; step <= math.min(offset, _reach); step++) {
      final glyph = paragraph.getGlyphInfoAt(offset - step);
      if (!stands(glyph)) continue;
      final onLine = paragraph.getLineNumberAt(offset - step) == lineNumber;
      if (!onLine) break;
      if (glyph == null) break;
      return _endOf(glyph);
    }
    for (var step = 1; step < _reach; step++) {
      final glyph = paragraph.getGlyphInfoAt(offset + step);
      if (glyph == null) break;
      if (!stands(glyph)) continue;
      final onLine = paragraph.getLineNumberAt(offset + step) == lineNumber;
      if (!onLine) break;
      return _startOf(glyph);
    }
    return null;
  }

  /// The edge [glyph] is read from: its right where it reads from the right.
  static double _startOf(ui.GlyphInfo glyph) =>
      switch (glyph.writingDirection) {
        ui.TextDirection.rtl => glyph.graphemeClusterLayoutBounds.right,
        ui.TextDirection.ltr => glyph.graphemeClusterLayoutBounds.left,
      };

  /// The edge [glyph] is read to: its left where it reads from the right.
  static double _endOf(ui.GlyphInfo glyph) => switch (glyph.writingDirection) {
    ui.TextDirection.rtl => glyph.graphemeClusterLayoutBounds.left,
    ui.TextDirection.ltr => glyph.graphemeClusterLayoutBounds.right,
  };

  /// [rect] of [run]'s paragraph in the document.
  ui.Rect _inDocument(int block, InlineRun run, ui.Rect rect) {
    final inBlock = rect.translate(run.x, run.y);
    final writing = engine.writing;
    final flips = writing.inUse && writing.flipsLines(block);
    final scroll = _ownScroll(block);
    return engine
        .rectInDocument(
          block,
          switch (flips) {
            true => engine.flippedLines.flipRect(run, inBlock),
            false => inBlock,
          },
          inContent: true,
        )
        .translate(-scroll.dx, -scroll.dy);
  }

  /// How far [block] has scrolled what it holds: its lines move with it, as
  /// the boxes in it do (the root and the body scroll the view instead).
  ui.Offset _ownScroll(int block) => switch (engine.scrollOffsets.containsKey(
    block,
  )) {
    true => engine.scrollOf(block),
    false => ui.Offset.zero,
  };

  /// The content area of [element]'s font on the first line of [run], in
  /// the `::first-line` styles it takes there, or `null` when none reach
  /// it: Chrome sizes the text and boxes of that line in the line's font.
  ({double ascent, double descent})? _firstLineArea(
    InlineRun run,
    int element,
  ) {
    if (!engine.styles.hasFirstLines) return null;
    final restyle = FirstLineStyles.of(engine, run.block, run.items);
    if (restyle == null) return null;
    final style = engine.style(element);
    final onLine = restyle(style, element);
    if (identical(onLine, style)) return null;
    return engine.text.freshBoxes.contentArea(onLine);
  }

  /// [area], or [firstArea] for a [segment] on the first line of
  /// [paragraph].
  static ({double ascent, double descent}) _areaOnLine(
    ui.Paragraph paragraph,
    _Segment segment,
    ({double ascent, double descent}) area,
    ({double ascent, double descent})? firstArea,
  ) {
    if (firstArea == null) return area;
    final onFirst = (paragraph.getLineNumberAt(segment.start) ?? 0) == 0;
    return switch (onFirst) {
      true => firstArea,
      false => area,
    };
  }

  /// The content area of [node]'s font: its ascent and descent rounded to
  /// whole pixels, as Chrome sizes inline boxes and text.
  ({double ascent, double descent}) _contentArea(int node) =>
      engine.text.freshBoxes.contentArea(engine.style(node));

  /// Where [point], in document coordinates inside [node]'s box, is drawn
  /// once the transforms of [node] and of every ancestor move it.
  ui.Offset movedPoint(int node, ui.Offset point) {
    final [(x, y)] = _movedCorners([(point.dx, point.dy)], node);
    return ui.Offset(x, y);
  }

  /// [rect] of [node] mapped through the transforms of [node] and of every
  /// ancestor, as the bounds of the quad they make of it: through the
  /// perspective each parent gives, flattened into each plane that does not
  /// share its 3D space, and seen flat at the end.
  ui.Rect _transformed(ui.Rect rect, int node) => _transformedCorners([
    (rect.left, rect.top),
    (rect.right, rect.top),
    (rect.left, rect.bottom),
    (rect.right, rect.bottom),
  ], node);

  /// The bounds of the shape [points] make once moved by the transforms of
  /// [node] and the boxes it sits in.
  ui.Rect _transformedCorners(List<(double, double)> points, int node) {
    final flat = _movedCorners(points, node);
    return ui.Rect.fromLTRB(
      flat.map((corner) => corner.$1).reduce(math.min),
      flat.map((corner) => corner.$2).reduce(math.min),
      flat.map((corner) => corner.$1).reduce(math.max),
      flat.map((corner) => corner.$2).reduce(math.max),
    );
  }

  /// [points] moved by the transforms of [node] and the boxes it sits in,
  /// up to and without [stop].
  List<(double, double)> _movedCorners(
    List<(double, double)> points,
    int node, {
    int stop = DocumentArena.noNode,
  }) {
    final threeD = _space.inUse;
    var corners = [for (final (x, y) in points) (x, y, 0.0, 1.0)];
    var moved = false;
    var cursor = node;
    while (cursor != DocumentArena.noNode &&
        cursor != stop &&
        _arena.isElement(cursor)) {
      final style = engine.style(cursor);
      final animated = engine.animated.of(cursor)?.transform;
      final parent = _arena.flatParent(cursor);
      final matrix = switch (threeD) {
        true => _placed(cursor, style, parent, animated),
        false => switch (style.hasTransform || animated != null) {
          true => _ownTransform(cursor, style, animated),
          false => null,
        },
      };
      if (matrix != null) {
        moved = true;
        corners = [
          for (final (x, y, z, w) in corners) matrix.map(x, y, z, w),
        ];
      }
      // Depth carries on only into a parent that shares its 3D space.
      final keepsDepth = threeD && _space.sharesParentSpace(cursor);
      if (!keepsDepth && matrix != null) corners = corners.map(_flat).toList();
      // An element of the top layer is not moved by what it sits in.
      final atTop =
          _arena.topLayer.isNotEmpty && _arena.topLayer.contains(cursor);
      if (atTop) break;
      cursor = parent;
    }
    final flat = switch (moved) {
      true => corners.map(_flat).toList(),
      false => corners,
    };
    return [for (final (x, y, _, _) in flat) (x, y)];
  }

  late final ThreeDSpace _space = ThreeDSpace(engine);

  /// A point seen flat: divided by its depth weight, which behind the eye
  /// counts as just in front of it.
  static (double, double, double, double) _flat(
    (double, double, double, double) point,
  ) {
    final (x, y, _, w) = point;
    final weight = switch (w > 1e-6) {
      true => w,
      false => 1e-6,
    };
    return (x / weight, y / weight, 0, 1);
  }

  TransformMatrix? _ownTransform(
    int node,
    ComputedStyle style,
    TransformList? animated,
  ) {
    if (!engine.transformsBox(node, style)) return null;
    final box = engine.borderBoxInDocument(node);
    return engine.boxTransform(
      node,
      style,
      left: box.left,
      top: box.top,
      width: box.width,
      height: box.height,
      animated: animated,
    );
  }

  /// The transform of [node] with the perspective its [parent] gives it.
  TransformMatrix? _placed(
    int node,
    ComputedStyle style,
    int parent,
    TransformList? animated,
  ) {
    final parentIsElement =
        parent != DocumentArena.noNode && _arena.isElement(parent);
    final seen = parentIsElement && engine.style(parent).hasPerspective;
    if (!seen && !style.hasTransform && animated == null) return null;
    final box = engine.borderBoxInDocument(node);
    final parentBox = switch (parentIsElement) {
      true => engine.borderBoxInDocument(parent),
      false => ui.Rect.zero,
    };
    return _space.boxMatrix(
      node,
      style,
      left: box.left,
      top: box.top,
      width: box.width,
      height: box.height,
      parentLeft: parentBox.left,
      parentTop: parentBox.top,
      animated: animated,
    );
  }
}
