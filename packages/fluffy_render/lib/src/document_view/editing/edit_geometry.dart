import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/document_view/document_text.dart';
import 'package:fluffy_render/src/interaction/interaction.dart';
import 'package:fluffy_render/src/layout/layout.dart';

/// How a caret moves.
enum CaretMove {
  characterBack,
  characterForward,
  wordBack,
  wordForward,
  lineStart,
  lineEnd,
  lineUp,
  lineDown,
  documentStart,
  documentEnd,
}

/// The laid-out text of an editable document view read in offsets of the
/// text it is built from: where a caret at an offset shows, where a point
/// or a move puts it, and which characters a deletion takes.
///
/// Made per question from the layout at hand; it keeps nothing.
final class EditGeometry {
  EditGeometry({
    required this.document,
    required this.text,
    required this.source,
    required this.paragraphOf,
    required this.blockSlotRects,
    this.blockSlots = const [],
    this.blockSlotBoxes = const [],
  });

  final FluffyDocument document;
  final DocumentText text;
  final EditableSource source;
  final ui.Paragraph Function(InlineRun run) paragraphOf;
  final List<ui.Rect?> blockSlotRects;

  /// The elements widgets stand in for as blocks, and where each stands.
  final List<int> blockSlots;
  final List<ui.Rect?> blockSlotBoxes;

  /// The block widget a caret moving from [offset] to [target] passes on
  /// its way [down] the page or up it, the nearest; `null` when it passes
  /// none. A [target] of `null` goes to the end of the page that way.
  int? slotPassed(int offset, int? target, {required bool down}) {
    final from = caretRect(offset);
    if (from == null) return null;
    final to = switch (target) {
      final at? => caretRect(at),
      null => null,
    };
    int? found;
    var nearest = double.infinity;
    for (var index = 0; index < blockSlots.length; index++) {
      final box = blockSlotBoxes[index];
      if (box == null) continue;
      final passed = switch (down) {
        true =>
          box.top >= from.bottom - 1 &&
              (to == null || box.bottom <= to.top + 1),
        false =>
          box.bottom <= from.top + 1 &&
              (to == null || box.top >= to.bottom - 1),
      };
      if (!passed) continue;
      final distance = switch (down) {
        true => box.top - from.bottom,
        false => from.top - box.bottom,
      };
      if (distance >= nearest) continue;
      nearest = distance;
      found = blockSlots[index];
    }
    return found;
  }

  /// Where a caret leaving the block widget standing for [slot] goes: the
  /// first place in the text below it, [forward], or the last above it.
  int? besideSlot(int slot, {required bool forward}) {
    final index = blockSlots.indexOf(slot);
    if (index < 0) return null;
    final box = blockSlotBoxes[index];
    if (box == null) return null;
    final count = text.runs.length;
    for (var step = 0; step < count; step++) {
      final run = switch (forward) {
        true => step,
        false => count - 1 - step,
      };
      final bounds = text.runs[run].bounds;
      final beyond = switch (forward) {
        true => bounds.top >= box.bottom - 1,
        false => bounds.bottom <= box.top + 1,
      };
      if (!beyond) continue;
      final edge = switch (forward) {
        true => 0,
        false => text.runs[run].length,
      };
      final found = caretOffsetAt((run: run, offset: edge));
      if (found != null) return found;
    }
    return null;
  }

  DocumentArena get arena => document.arena;

  // From the text to the page.

  /// The place in the page's text a caret at [offset] stands, or `null`
  /// when it shows in no paragraph, as in an empty item or between blocks.
  TextPlace? placeOf(int offset) => switch (source.caretAt(offset)) {
    TextCaret(:final node, offset: final index) => _placeOfText(node, index),
    _ => _placeBesidePicture(offset),
  };

  TextPlace? _placeOfText(int node, int index) {
    final style = document.layout.style(node);
    final shown = shownOffsetIn(arena.textOf(node), index, style.whiteSpace);
    for (var run = 0; run < text.runs.length; run++) {
      for (final span in text.runs[run].run.spans) {
        if (span.node != node) continue;
        final at = span.paragraphAt(shown, end: true);
        if (at > span.end && _hasLaterSpan(run, span, node)) continue;
        return (run: run, offset: at.clamp(span.start, span.end));
      }
    }
    return null;
  }

  bool _hasLaterSpan(int run, InlineSpan span, int node) {
    var after = false;
    for (var index = run; index < text.runs.length; index++) {
      for (final other in text.runs[index].run.spans) {
        if (identical(other, span)) {
          after = true;
          continue;
        }
        if (after && other.node == node) return true;
      }
    }
    return false;
  }

  /// Where a caret at [offset] shows, in the view's frame.
  ui.Rect? caretRect(int offset) {
    if (placeOf(offset) case final place?) return caretRectAt(place);
    return switch (source.caretAt(offset)) {
      ElementCaret(:final node) => _emptyBlockCaret(node),
      GapCaret(:final after) => _gapCaret(after),
      TextCaret() => null,
    };
  }

  ui.Rect caretRectAt(TextPlace place) {
    final textRun = text.runs[place.run];
    final paragraph = paragraphOf(textRun.run);
    final offset = place.offset.clamp(0, textRun.length);
    return PageSelection.caretInParagraph(
      paragraph,
      offset,
    ).shift(textRun.origin);
  }

  ui.Rect? _emptyBlockCaret(int node) {
    final engine = document.layout;
    if (node < 0 || node >= arena.length) return null;
    final style = engine.style(node);
    final box = engine.borderBoxInDocument(node);
    final metrics = BoxMetrics(style, box.width, engine.units);
    return ui.Rect.fromLTWH(
      box.left + metrics.contentLeft,
      box.top + metrics.contentTop,
      1,
      _lineHeight(style),
    );
  }

  ui.Rect? _gapCaret(int after) {
    final engine = document.layout;
    if (after < 0 || after >= arena.length) {
      final root = engine.rootElement();
      if (root == DocumentArena.noNode) return null;
      final style = engine.style(root);
      return ui.Rect.fromLTWH(0, 0, 1, _lineHeight(style));
    }
    final style = engine.style(after);
    final box = engine.borderBoxInDocument(after);
    final metrics = BoxMetrics(style, box.width, engine.units);
    final height = _lineHeight(style);
    return ui.Rect.fromLTWH(
      box.left + metrics.contentLeft,
      box.bottom + math.max(metrics.marginBottom, height * 0.5),
      1,
      height,
    );
  }

  static double _lineHeight(ComputedStyle style) {
    final height = style.lineHeightPx;
    if (height.isFinite && height > 0) return height;
    return 16;
  }

  /// The rectangles a selection from [start] to [end] covers.
  List<ui.Rect> selectionRects(int start, int end) {
    final from = placeOf(math.min(start, end));
    final to = placeOf(math.max(start, end));
    if (from == null || to == null) return const [];
    final rects = <ui.Rect>[];
    for (var run = from.run; run <= to.run; run++) {
      final textRun = text.runs[run];
      final first = switch (run == from.run) {
        true => from.offset,
        false => 0,
      };
      final last = switch (run == to.run) {
        true => to.offset,
        false => textRun.length,
      };
      if (last <= first) continue;
      final paragraph = paragraphOf(textRun.run);
      for (final box in paragraph.getBoxesForRange(first, last)) {
        rects.add(box.toRect().shift(textRun.origin));
      }
    }
    return rects;
  }

  // From the page to the text.

  /// The offset of the text where a caret placed at [point] goes.
  int? offsetAt(ui.Offset point) {
    final place = text.placeAt(point, paragraphOf, blockSlotRects);
    return _editableNear(place);
  }

  /// The word at [point] as a range of the text.
  (int, int)? wordAt(ui.Offset point) {
    final place = text.placeAt(point, paragraphOf, blockSlotRects);
    if (place.run < 0 || place.run >= text.runs.length) return null;
    final runText = text.runs[place.run].text;
    final (start, end) = TextBoundaries.wordAt(runText, place.offset);
    final from = selectionEdge((run: place.run, offset: start), start: true);
    final to = selectionEdge((run: place.run, offset: end), start: false);
    if (from == null || to == null) return null;
    return (from, to);
  }

  /// The offset of the text a caret at [place] stands for, the nearest
  /// editable one in the same paragraph when it is in text not made from
  /// the text.
  int? _editableNear(TextPlace place) {
    if (place.run < 0 || place.run >= text.runs.length) return null;
    final offset = place.offset.clamp(0, text.runs[place.run].length);
    return caretOffsetAt((run: place.run, offset: offset));
  }

  /// The offset of the text a caret at [place] stands for: typed text goes
  /// there.
  int? caretOffsetAt(TextPlace place) {
    final run = text.runs[place.run].run;
    final candidates = [
      _spanAt(run, place.offset, before: true),
      _spanAt(run, place.offset, before: false),
      ...run.spans,
    ];
    for (final span in candidates) {
      if (span == null || arena.isElement(span.node)) continue;
      final index = _dataIndex(span, place.offset);
      final offset = source.caretOffset(span.node, index);
      if (offset != null) return offset;
    }
    if (_besidePicture(run, place.offset) case final offset?) return offset;
    // A line with no text of the source, such as an empty paragraph's,
    // types where its block's text would start.
    return source.caretOffset(run.block, 0);
  }

  /// Whether [node] is a picture, which a click places the caret beside.
  bool isPicture(int node) =>
      node >= 0 && node < arena.length && arena.tagAtom[node] == Atoms.img;

  /// Where a caret at paragraph [offset] of a line of pictures alone
  /// stands: before the picture after it, or after the one before it.
  int? _besidePicture(InlineRun run, int offset) {
    if (run.spans.isNotEmpty) return null;
    final atomics = run.atomics;
    final sides = [
      if (offset < atomics.length) (atomics[offset], false),
      if (offset > 0 && offset <= atomics.length) (atomics[offset - 1], true),
    ];
    for (final (node, after) in sides) {
      if (!isPicture(node)) continue;
      final range = source.characterRange(node, 0);
      if (range == null) continue;
      return switch (after) {
        true => range.$2,
        false => range.$1,
      };
    }
    return null;
  }

  /// The place beside a picture on a line of pictures alone a caret at
  /// [offset] stands, before or after it.
  TextPlace? _placeBesidePicture(int offset) {
    for (var index = 0; index < text.runs.length; index++) {
      final run = text.runs[index].run;
      if (run.spans.isNotEmpty) continue;
      final atomics = run.atomics;
      for (var at = 0; at < atomics.length; at++) {
        if (!isPicture(atomics[at])) continue;
        final range = source.characterRange(atomics[at], 0);
        if (range == null) continue;
        if (range.$1 == offset) return (run: index, offset: at);
        if (range.$2 == offset) return (run: index, offset: at + 1);
      }
    }
    return null;
  }

  /// The offset of the text an end of a selection at [place] stands for:
  /// the start of the character after it for a [start], the end of the one
  /// before it otherwise.
  int? selectionEdge(TextPlace place, {required bool start}) {
    if (!start) return caretOffsetAt(place);
    final range = characterAt(place);
    if (range != null) return range.$1;
    return caretOffsetAt(place);
  }

  /// The text the character after [place] comes from.
  (int, int)? characterAt(TextPlace place) {
    final run = text.runs[place.run].run;
    final span = _spanAt(run, place.offset, before: false);
    if (span == null) return null;
    if (arena.isElement(span.node)) return source.characterRange(span.node, 0);
    final index = _dataIndex(span, place.offset);
    return source.characterRange(span.node, index);
  }

  /// The span holding the character after paragraph [offset], or the one
  /// before it with [before].
  InlineSpan? _spanAt(InlineRun run, int offset, {required bool before}) {
    InlineSpan? found;
    for (final span in run.spans) {
      final holds = switch (before) {
        true => span.start < offset && offset <= span.end,
        false => span.start <= offset && offset < span.end,
      };
      if (holds) found = span;
      if (holds && !before) return span;
    }
    return found;
  }

  int _dataIndex(InlineSpan span, int offset) {
    final within = offset.clamp(span.start, span.end);
    final shown = span.shownAt(within);
    return PageSelection.dataOffsetIn(
      arena.textOf(span.node),
      shown,
      document.layout.style(span.node).whiteSpace,
    );
  }

  /// The text from the character before the caret at [offset] back to the
  /// last caret place, the characters a Backspace takes, or `null` at the
  /// start of a paragraph.
  (int, int)? deletionRange(int offset, CaretMove move) {
    final place = placeOf(offset);
    if (place == null) return null;
    final runText = text.runs[place.run].text;
    final target = switch (move) {
      CaretMove.characterBack => TextBoundaries.previousCharacter(
        runText,
        place.offset,
      ),
      CaretMove.characterForward => TextBoundaries.nextCharacter(
        runText,
        place.offset,
      ),
      CaretMove.wordBack => TextBoundaries.previousWordStart(
        runText,
        place.offset,
      ),
      CaretMove.wordForward => TextBoundaries.nextWordEnd(
        runText,
        place.offset,
      ),
      CaretMove.lineStart => _lineEdge(place, forward: false),
      CaretMove.lineEnd => _lineEdge(place, forward: true),
      _ => place.offset,
    };
    if (target == place.offset) return null;
    final from = math.min(target, place.offset);
    final to = math.max(target, place.offset);
    final start = characterAt((run: place.run, offset: from))?.$1;
    final end = switch (characterAt((run: place.run, offset: to - 1))) {
      (_, final last) => last,
      null => null,
    };
    if (start == null || end == null) return null;
    return (start, end);
  }

  /// Where a caret at [offset] goes for [move], with [x] the left the caret
  /// keeps from line to line; `null` when it cannot go further.
  int? moved(int offset, CaretMove move, {double? x}) {
    final place = placeOf(offset);
    if (place == null) return _movedFromBlock(offset, move);
    final runs = text.runs;
    final runText = runs[place.run].text;
    switch (move) {
      case CaretMove.lineUp || CaretMove.lineDown:
        return _vertical(place, down: move == CaretMove.lineDown, x: x);
      case CaretMove.documentStart:
        return _firstEditable(forward: true);
      case CaretMove.documentEnd:
        return _firstEditable(forward: false);
      case CaretMove.lineStart || CaretMove.lineEnd:
        final edge = _lineEdge(place, forward: move == CaretMove.lineEnd);
        return caretOffsetAt((run: place.run, offset: edge));
      default:
    }
    final forward =
        move == CaretMove.characterForward || move == CaretMove.wordForward;
    final atEdge = switch (forward) {
      true => place.offset >= runText.length,
      false => place.offset <= 0,
    };
    if (atEdge) return _nextRun(place.run, forward: forward);
    final target = switch (move) {
      CaretMove.characterBack => TextBoundaries.previousCharacter(
        runText,
        place.offset,
      ),
      CaretMove.characterForward => TextBoundaries.nextCharacter(
        runText,
        place.offset,
      ),
      CaretMove.wordBack => TextBoundaries.previousWordStart(
        runText,
        place.offset,
      ),
      _ => TextBoundaries.nextWordEnd(runText, place.offset),
    };
    final next = caretOffsetAt((run: place.run, offset: target));
    if (next == null || next != offset) return next;
    // Marks the caret steps over between two characters take no step of
    // their own.
    final further = switch (forward) {
      true => TextBoundaries.nextCharacter(runText, target),
      false => TextBoundaries.previousCharacter(runText, target),
    };
    if (further == target) return _nextRun(place.run, forward: forward);
    return caretOffsetAt((run: place.run, offset: further));
  }

  int? _movedFromBlock(int offset, CaretMove move) {
    final rect = caretRect(offset);
    if (rect == null) return null;
    final forward = switch (move) {
      CaretMove.characterForward ||
      CaretMove.wordForward ||
      CaretMove.lineEnd ||
      CaretMove.lineDown ||
      CaretMove.documentEnd => true,
      _ => false,
    };
    final probe = switch (forward) {
      true => ui.Offset(rect.left, rect.bottom + 1),
      false => ui.Offset(rect.left, rect.top - 1),
    };
    for (var run = 0; run < text.runs.length; run++) {
      final index = switch (forward) {
        true => run,
        false => text.runs.length - 1 - run,
      };
      final bounds = text.runs[index].bounds;
      final beyond = switch (forward) {
        true => bounds.top >= probe.dy - 1,
        false => bounds.bottom <= probe.dy + 1,
      };
      if (!beyond) continue;
      final edge = switch (forward) {
        true => 0,
        false => text.runs[index].length,
      };
      final found = caretOffsetAt((run: index, offset: edge));
      if (found != null) return found;
    }
    return null;
  }

  int _lineEdge(TextPlace place, {required bool forward}) {
    final textRun = text.runs[place.run];
    final paragraph = paragraphOf(textRun.run);
    final line = paragraph.getLineBoundary(
      ui.TextPosition(offset: place.offset.clamp(0, textRun.length)),
    );
    return switch (forward) {
      true => math.min(line.end, textRun.length),
      false => line.start,
    };
  }

  int? _vertical(TextPlace place, {required bool down, double? x}) {
    final rect = caretRectAt(place);
    final left = x ?? rect.left;
    var y = switch (down) {
      true => rect.bottom + 1,
      false => rect.top - 1,
    };
    for (var attempt = 0; attempt < 8; attempt++) {
      final target = text.placeAt(
        ui.Offset(left, y),
        paragraphOf,
        const [],
      );
      final moved =
          target.run != place.run || caretRectAt(target).top != rect.top;
      if (moved && target.run >= 0 && target.run < text.runs.length) {
        final offset = caretOffsetAt(target);
        if (offset != null) return offset;
      }
      y += switch (down) {
        true => rect.height,
        false => -rect.height,
      };
    }
    return switch (down) {
      true => _firstEditable(forward: false),
      false => _firstEditable(forward: true),
    };
  }

  int? _nextRun(int run, {required bool forward}) {
    var index = run;
    while (true) {
      index += switch (forward) {
        true => 1,
        false => -1,
      };
      if (index < 0 || index >= text.runs.length) return null;
      final edge = switch (forward) {
        true => 0,
        false => text.runs[index].length,
      };
      final offset = caretOffsetAt((run: index, offset: edge));
      if (offset != null) return offset;
    }
  }

  int? _firstEditable({required bool forward}) {
    final count = text.runs.length;
    for (var step = 0; step < count; step++) {
      final index = switch (forward) {
        true => step,
        false => count - 1 - step,
      };
      final edge = switch (forward) {
        true => 0,
        false => text.runs[index].length,
      };
      final offset = caretOffsetAt((run: index, offset: edge));
      if (offset != null) return offset;
    }
    return null;
  }

  /// Whether the caret at [offset] stands at the start of its paragraph,
  /// or at its end with [end].
  bool atParagraphEdge(int offset, {required bool end}) {
    final place = placeOf(offset);
    if (place == null) return true;
    final length = text.runs[place.run].length;
    return switch (end) {
      true => place.offset >= length,
      false => place.offset <= 0,
    };
  }

  /// The paragraph's text around the caret at [offset], with the caret's
  /// place in it, for an input method.
  (String, TextPlace)? paragraphAround(int offset) {
    final place = placeOf(offset);
    if (place == null) return null;
    return (text.runs[place.run].text, place);
  }

  /// The offset of the text place [place] stands for, for an input
  /// method's edit there.
  int? offsetOfPlace(TextPlace place) => caretOffsetAt(place);

  /// The undoing of the collapse of white space: the offset into the text
  /// shown for [raw] of [offset], under [whiteSpace].
  static int shownOffsetIn(String raw, int offset, int whiteSpace) {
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
}
