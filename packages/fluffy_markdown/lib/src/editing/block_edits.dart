import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/src/editing/edit_list.dart';
import 'package:fluffy_markdown/src/editing/editing_context.dart';
import 'package:fluffy_markdown/src/editing/list_edits.dart';

/// Enter, Shift+Enter, and Backspace and Delete at a block's edge.
final class BlockEdits {
  BlockEdits(this.context) : lists = ListEdits(context);

  final EditingContext context;
  final ListEdits lists;

  static const int _noNode = EditingContext.noNode;

  /// Enter: the block goes on in a new one of its kind after the caret, a
  /// list item in a new item, a heading in a paragraph; an empty item or
  /// an empty line of a quote leaves it.
  SourceChange? split(int start, int end) {
    final edits = EditList();
    context.removeRange(edits, start, end, keep: start);
    final caret = context.carets.caretAt(start);
    if (caret case GapCaret()) {
      if (!edits.isEmpty) return edits.changeWithCaret(start);
      return _leaveQuote(start);
    }
    final block = switch (caret) {
      ElementCaret(:final node) => node,
      _ => context.blockAt(start),
    };
    if (block == _noNode) return null;
    if (context.isCell(block)) return null;
    if (context.isCode(block)) {
      final prefix = context.prefixes.within(block);
      edits.insert(start, '\n$prefix');
      return edits.changeWithCaret(start);
    }
    final item = context.itemOpenedBy(block);
    if (item != _noNode) return _splitItem(edits, item, block, start);
    final prefix = context.prefixes.outside(block);
    final heading = context.tree.isHeading(block);
    final contentEnd = context.carets.contentEnd(block);
    if (heading && start >= contentEnd) {
      final range = context.tree.rangeOf(block);
      final after = context.tree.lineEnd(range?.$2 ?? start);
      edits.insert(after, '\n${_blank(prefix)}\n$prefix');
      return edits.changeWithCaret(after);
    }
    return _splitInline(
      edits,
      block,
      start,
      '\n${_blank(prefix)}\n$prefix',
    );
  }

  /// Shift+Enter: a hard line break inside the block.
  SourceChange? breakLine(int start, int end) {
    final edits = EditList();
    context.removeRange(edits, start, end, keep: start);
    final caret = context.carets.caretAt(start);
    if (caret case GapCaret()) return null;
    final block = switch (caret) {
      ElementCaret(:final node) => node,
      _ => context.blockAt(start),
    };
    if (block == _noNode || context.tree.isHeading(block)) return null;
    final inserted = switch ((context.isCode(block), context.isCell(block))) {
      (true, _) => '\n${context.prefixes.within(block)}',
      (_, true) => '<br>',
      _ => '\\\n${context.prefixes.within(block)}',
    };
    edits.insert(start, inserted);
    return edits.changeWithCaret(start);
  }

  /// Backspace at the start of a block, or Delete at its end.
  SourceChange? join(int offset, {required bool backward}) {
    final caret = context.carets.caretAt(offset);
    if (caret case GapCaret(:final after)) {
      return _joinGap(offset, after, backward: backward);
    }
    final block = switch (caret) {
      ElementCaret(:final node) => node,
      _ => context.blockAt(offset),
    };
    if (block == _noNode) return null;
    return switch (backward) {
      true => _joinBackward(block, offset),
      false => _joinForward(block),
    };
  }

  SourceChange? _joinBackward(int block, int offset) {
    final tree = context.tree;
    if (tree.isHeading(block)) return _unheading(block, offset);
    final item = context.itemOpenedBy(block);
    if (item != _noNode) return lists.unwrap(item, offset);
    if (context.opensQuote(block)) return _unquote(block, offset);
    final previous = context.leafBefore(block);
    if (previous == _noNode) return null;
    if (tree.tagOf(previous) == Atoms.hr) return _removeRule(previous, offset);
    final previousEnd = context.carets.contentEnd(previous);
    final apart =
        context.isCode(previous) ||
        context.isCell(previous) ||
        context.isCell(block) ||
        context.isCode(block);
    if (apart) {
      return SourceChange.select((base: previousEnd, extent: previousEnd));
    }
    final edits = EditList()
      ..delete(previousEnd, context.carets.contentStart(block));
    return edits.changeWithCaret(previousEnd);
  }

  SourceChange? _joinForward(int block) {
    final tree = context.tree;
    final next = context.leafAfter(block);
    if (next == _noNode) return null;
    final end = context.carets.contentEnd(block);
    if (tree.tagOf(next) == Atoms.hr) return _removeRule(next, end);
    final apart =
        context.isCode(next) ||
        context.isCell(next) ||
        context.isCell(block) ||
        context.isCode(block);
    if (apart) return null;
    final edits = EditList()..delete(end, context.carets.contentStart(next));
    return edits.changeWithCaret(end);
  }

  /// Backspace or Delete on a line of its own between blocks: the line goes,
  /// the caret going back to the end of the block before, or on to the
  /// start of the block after.
  SourceChange? _joinGap(int offset, int after, {required bool backward}) {
    final tree = context.tree;
    if (backward) {
      if (after == _noNode) return null;
      final end = switch (tree.tagOf(after)) {
        Atoms.hr => tree.rangeOf(after)?.$2 ?? offset,
        _ => context.carets.contentEnd(_lastLeafOf(after)),
      };
      final edits = EditList()..delete(end, offset);
      return edits.changeWithCaret(end);
    }
    final lineEnd = tree.lineEnd(offset);
    final restOfLine = context.text.substring(offset, lineEnd).trim();
    if (restOfLine.isNotEmpty) return null;
    var next = tree.nextLineStart(lineEnd);
    while (next < context.text.length && tree.showsNothing(next)) {
      final following = tree.nextLineStart(next);
      if (following <= next) break;
      next = following;
    }
    if (next <= offset) return null;
    final edits = EditList()..delete(offset, next);
    return edits.changeWithCaret(offset);
  }

  int _lastLeafOf(int block) {
    final tree = context.tree;
    if (tree.isLeafBlock(block) || tree.tagOf(block) == Atoms.hr) {
      return block;
    }
    var last = block;
    for (final leaf in tree.leavesInOrder()) {
      if (tree.holds(block, leaf)) last = leaf;
    }
    return last;
  }

  SourceChange? _unheading(int heading, int offset) {
    final tree = context.tree;
    final range = tree.rangeOf(heading);
    if (range == null) return null;
    final (start, end) = range;
    final atx = context.text.codeUnitAt(start) == 0x23;
    final edits = EditList();
    switch (atx) {
      case true:
        edits.delete(start, context.carets.contentStart(heading));
      case false:
        final contentEnd = context.carets.contentEnd(heading);
        edits.delete(tree.lineEnd(contentEnd), tree.lineEnd(end));
    }
    return edits.changeWithCaret(offset);
  }

  /// Takes the first paragraph of a quote out of it: its lines lose their
  /// innermost `>`.
  SourceChange? _unquote(int block, int offset) {
    final tree = context.tree;
    final range = tree.rangeOf(block);
    if (range == null) return null;
    final edits = EditList();
    for (final line in context.lineStarts(range.$1, range.$2)) {
      final mark = _lastQuoteMark(line);
      if (mark < 0) continue;
      final spaced =
          mark + 1 < context.text.length &&
          context.text.codeUnitAt(mark + 1) == 0x20;
      edits.delete(
        mark,
        mark +
            switch (spaced) {
              true => 2,
              false => 1,
            },
      );
    }
    if (edits.isEmpty) return null;
    return edits.changeWithCaret(offset);
  }

  /// The last `>` of the marks a line starts with, or -1.
  int _lastQuoteMark(int line) {
    final text = context.text;
    var last = -1;
    for (var cursor = line; cursor < text.length; cursor++) {
      final unit = text.codeUnitAt(cursor);
      if (unit == 0x3E) {
        last = cursor;
        continue;
      }
      if (unit == 0x20 || unit == 0x09) continue;
      break;
    }
    return last;
  }

  SourceChange _removeRule(int rule, int caret) {
    final tree = context.tree;
    final range = tree.rangeOf(rule);
    final start = tree.lineStart(range?.$1 ?? caret);
    final end = tree.nextLineStart(range?.$2 ?? caret);
    final edits = EditList()..delete(start, end);
    return edits.changeWithCaret(caret);
  }

  /// Enter on an empty line of a quote: the line leaves the quote, and the
  /// quote's empty line before it with it.
  SourceChange? _leaveQuote(int offset) {
    final tree = context.tree;
    final line = tree.lineStart(offset);
    final mark = _lastQuoteMark(line);
    final restOfLine = context.text.substring(offset, tree.lineEnd(offset));
    if (mark < 0 || restOfLine.trim().isNotEmpty) return null;
    final edits = EditList()..delete(mark, offset);
    final previous = switch (line) {
      0 => -1,
      _ => tree.lineStart(line - 1),
    };
    if (previous >= 0 && tree.showsNothing(previous)) {
      final previousMark = _lastQuoteMark(previous);
      if (previousMark >= 0) {
        edits.delete(previousMark, tree.lineEnd(previous));
      }
    }
    return edits.changeWithCaret(offset);
  }

  SourceChange _splitItem(EditList edits, int item, int block, int start) {
    final hasText = context.tree.inlineRange(block) != null;
    final nested = context.tree.blocksInOrder().any(
      (node) => node != item && node != block && context.tree.holds(item, node),
    );
    if (!hasText && !nested && edits.isEmpty) {
      return lists.leave(item) ?? edits.changeWithCaret(start);
    }
    final marker = context.prefixes.markerOf(item);
    final outside = context.prefixes.outside(item);
    final loose = block != item;
    final next = marker?.next ?? '- ';
    final separator = switch (loose) {
      true => '\n${_blank(outside)}\n$outside$next',
      false => '\n$outside$next',
    };
    return _splitInline(edits, block, start, separator);
  }

  /// Breaks [block]'s text at [start] with [separator], closing the marks
  /// open there before it and opening them again after it, and dropping
  /// the spaces around the break.
  SourceChange _splitInline(
    EditList edits,
    int block,
    int start,
    String separator,
  ) {
    final (at, closers, openers) = _marksAt(block, start);
    final text = context.text;
    var before = at;
    while (before > 0 && _isSpace(text.codeUnitAt(before - 1))) {
      before--;
    }
    if (before < context.carets.contentStart(block)) before = at;
    var after = at;
    while (after < text.length && _isSpace(text.codeUnitAt(after))) {
      after++;
    }
    final from = before;
    edits.replace(from, after, '$closers$separator$openers');
    final change = edits.build();
    final caret = EditList.mapAfter(change, from);
    return SourceChange(change, selection: (base: caret, extent: caret));
  }

  /// Where a break at [offset] of [block] goes and the marks it closes and
  /// opens again: a break at the edge of emphasis moves out of it, one
  /// inside closes it and opens it again.
  (int, String, String) _marksAt(int block, int offset) {
    final tree = context.tree;
    final caret = context.carets.caretAt(offset);
    if (caret is! TextCaret) return (offset, '', '');
    var at = offset;
    final closers = StringBuffer();
    final openers = <String>[];
    for (final mark in tree.markupAround(caret.node, block)) {
      final range = tree.rangeOf(mark);
      final inner = tree.inlineRange(mark);
      if (range == null || inner == null) continue;
      final (start, end) = range;
      final (innerStart, innerEnd) = inner;
      if (closers.isEmpty && at >= innerEnd) {
        at = end;
        continue;
      }
      if (closers.isEmpty && at <= innerStart) {
        at = start;
        continue;
      }
      closers.write(context.text.substring(innerEnd, end));
      openers.insert(0, context.text.substring(start, innerStart));
    }
    return (at, closers.toString(), openers.join());
  }

  static bool _isSpace(int unit) => unit == 0x20 || unit == 0x09;

  static String _blank(String prefix) => prefix.trimRight();
}
