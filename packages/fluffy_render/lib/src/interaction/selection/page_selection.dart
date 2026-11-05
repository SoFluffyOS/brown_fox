import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/interaction/editing/text_boundaries.dart';
import 'package:fluffy_render/src/interaction/editing/text_unit.dart';
import 'package:fluffy_render/src/interaction/hit_tester.dart';
import 'package:fluffy_render/src/interaction/selection/text_point.dart';
import 'package:fluffy_render/src/layout/layout.dart';

/// The text the user selected on the page, outside form fields: from an
/// anchor where the press began to a focus where the pointer is, each a
/// [TextPoint] in a text node, so the selection outlives a relayout.
///
/// The painter asks [rangeIn] for each run it draws; the answer comes from
/// a table built once per selection and layout, so painting an unselected
/// page costs one check per run.
final class PageSelection {
  PageSelection._(this.document);

  /// The selection of [document].
  static PageSelection of(FluffyDocument document) =>
      _byDocument[document] ??= PageSelection._(document);

  static final Expando<PageSelection> _byDocument = Expando('PageSelection');

  final FluffyDocument document;

  TextPoint? _anchor;
  TextPoint? _focus;
  var _version = 0;

  /// Called after every change, for a host that mirrors the selection, such
  /// as the script engine's `getSelection()`.
  void Function(TextPoint? anchor, TextPoint? focus)? onChanged;

  TextPoint? get anchor => _anchor;
  TextPoint? get focus => _focus;

  /// Whether a collapsed selection is drawn as a caret, as it is while an
  /// element with `contenteditable` has focus.
  var showsCaret = false;

  /// How many times the selection changed, for a host that waits for it to.
  int get version => _version;

  /// Whether nothing is selected: no selection, or just a caret.
  bool get isEmpty {
    final from = _anchor;
    final to = _focus;
    return from == null || to == null || from == to;
  }

  LayoutEngine get _engine => document.layout;

  void select(TextPoint anchor, TextPoint focus) {
    if (anchor == _anchor && focus == _focus) return;
    final wasEmpty = isEmpty;
    _anchor = anchor;
    _focus = focus;
    _changed(repaints: !(wasEmpty && isEmpty));
  }

  /// Moves the focus, keeping the anchor, as a drag or a shift click does.
  void extendTo(TextPoint focus) {
    final anchor = _anchor;
    if (anchor == null) {
      select(focus, focus);
      return;
    }
    select(anchor, focus);
  }

  void clear() {
    if (_anchor == null && _focus == null) return;
    final wasEmpty = isEmpty;
    _anchor = null;
    _focus = null;
    _changed(repaints: !wasEmpty);
  }

  /// A caret placed or moved where nothing was highlighted paints nothing
  /// new, so it does not make the page draw again.
  void _changed({required bool repaints}) {
    _version++;
    if (repaints || showsCaret) document.notifyChanged();
    onChanged?.call(_anchor, _focus);
  }

  /// Selects every piece of text on the page.
  void selectAll() {
    final table = _table();
    final runs = table.runs;
    if (runs.isEmpty) return;
    final first = _pointIn(runs.first, 0);
    final last = _pointIn(runs.last, _length(runs.last));
    if (first == null || last == null) return;
    select(first, last);
  }

  /// The point of text under ([x], [y]) in view coordinates of a page
  /// scrolled by [scrollY], or the nearest one when [nearest] and no text is
  /// there, as a drag past the text still selects up to it.
  TextPoint? pointAt(
    double x,
    double y,
    double scrollY, {
    bool nearest = false,
  }) {
    final hit = HitTester(_engine).textAt(x, y, scrollY: scrollY);
    if (hit != null) return _pointInRunAt(hit.run, hit.x, hit.y);
    if (!nearest) return null;
    return _nearestPoint(x, y + scrollY);
  }

  TextPoint? _pointInRunAt(InlineRun run, double x, double y) {
    final paragraph = _engine.inline.paragraphFor(run);
    final offset = paragraph.getPositionForOffset(ui.Offset(x, y)).offset;
    return _pointIn(run, offset);
  }

  /// The text point at paragraph [offset] of [run]: in the span holding it,
  /// or the closest span.
  TextPoint? _pointIn(InlineRun run, int offset) {
    InlineSpan? best;
    var bestDistance = 1 << 30;
    for (final span in run.spans) {
      if (offset >= span.start && offset <= span.end) {
        return TextPoint(span.node, span.shownAt(offset));
      }
      final distance = math.min(
        (offset - span.start).abs(),
        (offset - span.end).abs(),
      );
      if (distance < bestDistance) {
        bestDistance = distance;
        best = span;
      }
    }
    if (best == null) return null;
    final clamped = offset.clamp(best.start, best.end);
    return TextPoint(best.node, best.shownAt(clamped));
  }

  TextPoint? _nearestPoint(double x, double documentY) {
    final table = _table();
    InlineRun? best;
    var bestDistance = double.infinity;
    var bestOrigin = ui.Offset.zero;
    for (final run in table.runs) {
      final origin = table.origins[run.id] ?? ui.Offset.zero;
      final top = origin.dy;
      final bottom = top + run.height;
      final vertical = switch (documentY) {
        final y when y < top => top - y,
        final y when y > bottom => y - bottom,
        _ => 0.0,
      };
      final left = origin.dx;
      final right = left + run.layoutWidth;
      final horizontal = switch (x) {
        final px when px < left => left - px,
        final px when px > right => px - right,
        _ => 0.0,
      };
      final distance = vertical * 1000 + horizontal;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = run;
        bestOrigin = origin;
      }
    }
    if (best == null) return null;
    final localY = (documentY - bestOrigin.dy).clamp(0.0, best.height);
    return _pointInRunAt(best, x - bestOrigin.dx, localY);
  }

  /// Selects the word around [point], as a double click does.
  void selectWordAt(TextPoint point) {
    final located = _locate(point);
    if (located == null) return;
    final (run, offset) = located;
    final text = _runText(run);
    final (start, end) = TextBoundaries.wordAt(text, offset);
    final from = _pointIn(run, start);
    final to = _pointIn(run, end);
    if (from == null || to == null) return;
    select(from, to);
  }

  /// Selects the paragraph around [point], as a triple click does.
  void selectParagraphAt(TextPoint point) {
    final located = _locate(point);
    if (located == null) return;
    final (run, _) = located;
    final from = _pointIn(run, 0);
    final to = _pointIn(run, _length(run));
    if (from == null || to == null) return;
    select(from, to);
  }

  /// The part of [run]'s paragraph that is selected, or `null`.
  (int, int)? rangeIn(InlineRun run) {
    if (isEmpty) return null;
    return _table().ranges[run.id];
  }

  /// Whether the selection goes on past the end of [run], into a run after
  /// it.
  bool continuesPast(InlineRun run) {
    if (isEmpty) return false;
    return _table().continuing.contains(run.id);
  }

  /// The paragraph offset of the caret in [run], when the selection is a
  /// caret drawn there.
  int? caretIn(InlineRun run) {
    final point = _focus;
    if (!showsCaret || point == null || point != _anchor) return null;
    final located = _locateIndex(point);
    if (located == null) return null;
    final (index, offset) = located;
    final table = _table();
    if (!identical(table.runs[index], run)) return null;
    return offset;
  }

  /// Where a caret at [point] is drawn, in document coordinates.
  ui.Rect? caretRect(TextPoint point) {
    final located = _locateIndex(point);
    if (located == null) return null;
    final (index, offset) = located;
    final table = _table();
    final run = table.runs[index];
    final origin = table.origins[run.id] ?? ui.Offset.zero;
    return caretInParagraph(
      _engine.inline.paragraphFor(run),
      offset,
    ).shift(origin);
  }

  /// The caret before paragraph [offset], one pixel wide and a line tall.
  static ui.Rect caretInParagraph(ui.Paragraph paragraph, int offset) {
    final line = paragraph.getLineMetricsAt(
      paragraph.getLineNumberAt(offset) ??
          paragraph.getLineNumberAt(math.max(0, offset - 1)) ??
          0,
    );
    final glyph = paragraph.getGlyphInfoAt(offset);
    final before = switch (offset > 0) {
      true => paragraph.getGlyphInfoAt(offset - 1),
      false => null,
    };
    final x = switch ((glyph, before)) {
      (final info?, _) => info.graphemeClusterLayoutBounds.left,
      (null, final previous?) => previous.graphemeClusterLayoutBounds.right,
      _ => 0.0,
    };
    final top = switch (line) {
      final metrics? => metrics.baseline - metrics.ascent,
      null => 0.0,
    };
    final height = switch (line) {
      final metrics? => metrics.ascent + metrics.descent,
      null => paragraph.height,
    };
    return ui.Rect.fromLTWH(x, top, 1, height);
  }

  /// The point a caret at [point] moves to by [unit]: within its paragraph,
  /// on to the next or previous one at its ends. `null` when there is no
  /// text that way.
  TextPoint? step(TextPoint point, TextUnit unit, {required bool forward}) {
    final located = _locateIndex(point);
    if (located == null) return null;
    final (index, offset) = located;
    final table = _table();
    final run = table.runs[index];
    final text = _runText(run);
    final length = _length(run);
    final atEnd = switch (forward) {
      true => offset >= length,
      false => offset <= 0,
    };
    if (atEnd && unit != TextUnit.line) {
      final next =
          index +
          switch (forward) {
            true => 1,
            false => -1,
          };
      if (next < 0 || next >= table.runs.length) return null;
      final neighbour = table.runs[next];
      return _pointIn(neighbour, switch (forward) {
        true => 0,
        false => _length(neighbour),
      });
    }
    final target = switch ((unit, forward)) {
      (TextUnit.character, true) => TextBoundaries.nextCharacter(text, offset),
      (TextUnit.character, false) => TextBoundaries.previousCharacter(
        text,
        offset,
      ),
      (TextUnit.word, true) => TextBoundaries.nextWordEnd(text, offset),
      (TextUnit.windowsWord, true) => TextBoundaries.nextWordStart(
        text,
        offset,
      ),
      (TextUnit.word || TextUnit.windowsWord, false) =>
        TextBoundaries.previousWordStart(text, offset),
      (TextUnit.line, _) => _lineEdge(run, offset, forward: forward),
      (TextUnit.document, true) => length,
      (TextUnit.document, false) => 0,
    };
    return _pointIn(run, target);
  }

  int _lineEdge(InlineRun run, int offset, {required bool forward}) {
    final paragraph = _engine.inline.paragraphFor(run);
    final line = paragraph.getLineBoundary(ui.TextPosition(offset: offset));
    return switch (forward) {
      true => math.min(line.end, _length(run)),
      false => line.start,
    };
  }

  (int, int)? _locateIndex(TextPoint point) {
    final runs = _table().runs;
    for (var index = 0; index < runs.length; index++) {
      for (final span in runs[index].spans) {
        if (span.node == point.node) {
          return (index, span.paragraphAt(point.offset));
        }
      }
    }
    return null;
  }

  /// The selected text, lines of different blocks on lines of their own.
  String get text {
    if (isEmpty) return '';
    final table = _table();
    final buffer = StringBuffer();
    int? lastBlock;
    for (final run in table.runs) {
      final range = table.ranges[run.id];
      if (range == null) continue;
      final (start, end) = range;
      if (lastBlock != null) buffer.write('\n');
      lastBlock = run.block;
      buffer.write(_visible(_runText(run).substring(start, end)));
    }
    return buffer.toString();
  }

  static String _visible(String text) => text.replaceAll(RegExp('[​⁠­]'), '');

  /// Whether the text node [node] is laid in a line, where a point of the
  /// selection may stand: text that is not drawn, or white space that
  /// collapsed away between blocks, is in none.
  bool holds(int node) {
    for (final run in _table().runs) {
      for (final span in run.spans) {
        if (span.node == node) return true;
      }
    }
    return false;
  }

  /// Whether the text of [node] may be selected: not under `user-select:
  /// none`.
  bool isSelectable(int node) =>
      _engine.style(node).keywordOf(Prop.userSelect) != Kw.none;

  /// The offset into [point]'s text node data that [point] stands for,
  /// undoing the collapse of white space the paragraph made.
  int dataOffset(TextPoint point) => dataOffsetIn(
    document.arena.textOf(point.node),
    point.offset,
    _engine.style(point.node).whiteSpace,
  );

  /// The offset into [raw], a text node's data, of [shown], an offset into
  /// the text shown for it under [whiteSpace], undoing the collapse of
  /// white space.
  static int dataOffsetIn(String raw, int shown, int whiteSpace) {
    final preserves =
        whiteSpace == Kw.pre ||
        whiteSpace == Kw.preWrap ||
        whiteSpace == Kw.breakSpaces;
    var counted = 0;
    var afterSpace = false;
    for (var index = 0; index < raw.length; index++) {
      final unit = raw.codeUnitAt(index);
      final isSpace =
          unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0C;
      // Spaces that collapsed into the one shown belong before the point.
      final collapsed = !preserves && isSpace && afterSpace;
      if (counted >= shown && !collapsed) return index;
      if (preserves) {
        counted += PreservedSpace.unitsOf(whiteSpace, unit);
        continue;
      }
      if (isSpace && afterSpace) continue;
      afterSpace = isSpace;
      counted++;
    }
    return raw.length;
  }

  /// The offset into the text shown for [node] that its data offset
  /// [offset] stands for: the other way from [dataOffset].
  int shownOffset(int node, int offset) {
    final raw = document.arena.textOf(node);
    final whiteSpace = _engine.style(node).whiteSpace;
    final preserves =
        whiteSpace == Kw.pre ||
        whiteSpace == Kw.preWrap ||
        whiteSpace == Kw.breakSpaces;
    var shown = 0;
    var afterSpace = false;
    final end = offset.clamp(0, raw.length);
    for (var index = 0; index < end; index++) {
      final unit = raw.codeUnitAt(index);
      final isSpace =
          unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0C;
      if (preserves) {
        shown += PreservedSpace.unitsOf(whiteSpace, unit);
        continue;
      }
      if (isSpace && afterSpace) continue;
      afterSpace = isSpace;
      shown++;
    }
    return shown;
  }

  // ───────────── the table ─────────────

  _Table? _cached;
  var _cachedVersion = -1;
  var _cachedPass = -1;

  _Table _table() {
    final cached = _cached;
    final pass = _engine.pass;
    if (cached != null && _cachedVersion == _version && _cachedPass == pass) {
      return cached;
    }
    final built = _build();
    _cached = built;
    _cachedVersion = _version;
    _cachedPass = pass;
    return built;
  }

  _Table _build() {
    final runs = <InlineRun>[];
    final origins = <int, ui.Offset>{};
    final where = <int, (int, int)>{};
    for (final block in _blocksInOrder()) {
      final blockRuns = _engine.store.runs[block];
      if (blockRuns == null) continue;
      final box = _engine.borderBoxInDocument(block);
      for (final run in blockRuns) {
        if (run.spans.isEmpty) continue;
        origins[run.id] = ui.Offset(box.left + run.x, box.top + run.y);
        for (final span in run.spans) {
          where.putIfAbsent(span.node, () => (runs.length, span.start));
        }
        runs.add(run);
      }
    }
    final ranges = <int, (int, int)>{};
    final continuing = <int>{};
    final anchor = _anchor;
    final focus = _focus;
    if (anchor != null && focus != null) {
      final from = _position(anchor, where, runs);
      final to = _position(focus, where, runs);
      if (from != null && to != null) {
        final forward =
            from.$1 < to.$1 || (from.$1 == to.$1 && from.$2 <= to.$2);
        final (start, end) = switch (forward) {
          true => (from, to),
          false => (to, from),
        };
        for (var index = start.$1; index <= end.$1; index++) {
          final run = runs[index];
          final first = switch (index == start.$1) {
            true => start.$2,
            false => 0,
          };
          final last = switch (index == end.$1) {
            true => end.$2,
            false => _length(run),
          };
          if (last > first && isSelectable(run.spans.first.node)) {
            ranges[run.id] = (first, last);
            if (index < end.$1) continuing.add(run.id);
          }
        }
      }
    }
    return _Table(runs, origins, ranges, continuing);
  }

  (int, int)? _position(
    TextPoint point,
    Map<int, (int, int)> where,
    List<InlineRun> runs,
  ) {
    final found = where[point.node];
    if (found == null) return null;
    final (index, start) = found;
    final run = runs[index];
    return (index, (start + point.offset).clamp(0, _length(run)));
  }

  (InlineRun, int)? _locate(TextPoint point) {
    final table = _table();
    for (final run in table.runs) {
      for (final span in run.spans) {
        if (span.node == point.node) {
          return (run, span.paragraphAt(point.offset));
        }
      }
    }
    return null;
  }

  /// Block containers with runs, in the order their text reads.
  Iterable<int> _blocksInOrder() {
    final arena = document.arena;
    final blocks = _engine.store.runs.keys.toList();
    final linear = arena.isLinear && arena.shadow.isEmpty;
    if (linear) {
      blocks.sort();
      return blocks;
    }
    final order = <int, int>{};
    var counter = 0;
    final pending = <int>[0];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      order[node] = counter++;
      final children = <int>[];
      var child = arena.flatFirstChild(node);
      while (child != DocumentArena.noNode) {
        children.add(child);
        child = arena.flatNextSibling(child);
      }
      pending.addAll(children.reversed);
    }
    blocks.sort((a, b) => (order[a] ?? 0).compareTo(order[b] ?? 0));
    return blocks;
  }

  static int _length(InlineRun run) =>
      run.spans.fold<int>(0, (end, span) => math.max(end, span.end));

  /// The text of [run]'s paragraph as it reads, a space where an inline box
  /// or a gap holds no text.
  static String _runText(InlineRun run) {
    final length = _length(run);
    final units = List<String>.filled(length, ' ');
    for (final span in run.spans) {
      final text = span.text;
      for (var index = 0; index < text.length; index++) {
        final at = span.start + index;
        if (at < length) units[at] = text[index];
      }
    }
    return units.join();
  }
}

final class _Table {
  const _Table(this.runs, this.origins, this.ranges, this.continuing);

  final List<InlineRun> runs;
  final Map<int, ui.Offset> origins;
  final Map<int, (int, int)> ranges;

  /// The runs the selection goes on past.
  final Set<int> continuing;
}
