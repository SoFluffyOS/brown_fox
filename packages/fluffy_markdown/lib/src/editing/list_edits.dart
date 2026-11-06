import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_markdown/src/editing/edit_list.dart';
import 'package:fluffy_markdown/src/editing/editing_context.dart';

/// Edits of list items: in and out a level, out of the list, and their
/// task boxes.
final class ListEdits {
  const ListEdits(this.context);

  final EditingContext context;

  static const int _noNode = EditingContext.noNode;

  /// Moves the items from [start] to [end] a level in, under the item
  /// before each, or out a level with [outdent].
  SourceChange? indent(int start, int end, {required bool outdent}) {
    final items = _itemsBetween(start, end);
    if (items.isEmpty) return null;
    final edits = EditList();
    for (final item in items) {
      switch (outdent) {
        case true:
          _outdent(edits, item);
        case false:
          _indent(edits, item);
      }
    }
    if (edits.isEmpty) return null;
    return _keepingSelection(edits, start, end);
  }

  /// Backspace at the start of [item]: an unchecked box goes first, then
  /// the item moves out a level, and out of its list at the top.
  SourceChange? unwrap(int item, int caret) {
    final edits = EditList();
    final marker = context.prefixes.markerOf(item);
    if (marker == null) return null;
    if (marker.isTask) {
      edits.delete(marker.taskStart, _afterBox(marker.taskStart));
      return edits.changeWithCaret(caret);
    }
    if (_parentItem(item) != _noNode) {
      _outdent(edits, item);
      return edits.changeWithCaret(caret);
    }
    _leaveList(edits, item);
    return edits.changeWithCaret(caret);
  }

  /// Enter in the empty [item]: out a level, or out of the list on a line
  /// of its own, where text typed starts a paragraph.
  SourceChange? leave(int item) {
    final range = context.tree.rangeOf(item);
    if (range == null) return null;
    final edits = EditList();
    if (_parentItem(item) != _noNode) {
      _outdent(edits, item);
      return edits.changeWithCaret(context.carets.contentStart(item));
    }
    final tree = context.tree;
    final lineStart = tree.lineStart(range.$1);
    final lineEnd = tree.lineEnd(range.$2);
    final outside = context.prefixes.outside(item);
    final hasNext = context.siblingItem(item, after: true) != _noNode;
    // The item's line becomes a blank one and a line to type on.
    final replacement = switch (hasNext) {
      true => '${_blank(outside)}\n$outside\n${_blank(outside)}',
      false => '${_blank(outside)}\n$outside',
    };
    edits.replace(lineStart, lineEnd, replacement);
    final caret = lineStart + _blank(outside).length + 1 + outside.length;
    return SourceChange(edits.build(), selection: (base: caret, extent: caret));
  }

  /// Checks or unchecks the task item [item].
  SourceChange? toggle(int item) {
    final marker = context.prefixes.markerOf(item);
    if (marker == null || !marker.isTask) return null;
    final mark = switch (marker.checked) {
      true => ' ',
      false => 'x',
    };
    final at = marker.taskStart + 1;
    return SourceChange([SourceEdit(at, at + 1, mark)]);
  }

  int _afterBox(int boxStart) {
    final text = context.text;
    final end = boxStart + 3;
    final spaced = end < text.length && text.codeUnitAt(end) == 0x20;
    return switch (spaced) {
      true => end + 1,
      false => end,
    };
  }

  /// The list item around [item]'s list, or [_noNode] at the top.
  int _parentItem(int item) {
    final list = context.tree.parentOf(item);
    if (list == _noNode) return _noNode;
    final holder = context.tree.parentOf(list);
    if (holder == _noNode || !context.isItem(holder)) return _noNode;
    return holder;
  }

  void _indent(EditList edits, int item) {
    final previous = context.siblingItem(item, after: false);
    if (previous == _noNode) return;
    final marker = context.prefixes.markerOf(previous);
    final range = context.tree.rangeOf(item);
    if (marker == null || range == null) return;
    final column = context.prefixes.markerColumn(item);
    final target = context.prefixes.markerColumn(previous) + marker.width;
    final by = target - column;
    if (by <= 0) return;
    for (final line in context.lineStarts(range.$1, range.$2)) {
      if (_isEmptyLine(line)) continue;
      edits.insert(line + column, ' ' * by);
    }
  }

  void _outdent(EditList edits, int item) {
    final parent = _parentItem(item);
    final range = context.tree.rangeOf(item);
    if (parent == _noNode || range == null) return;
    final column = context.prefixes.markerColumn(item);
    final target = context.prefixes.markerColumn(parent);
    final by = column - target;
    if (by <= 0) return;
    for (final line in context.lineStarts(range.$1, range.$2)) {
      _removeSpaces(edits, line + target, by);
    }
  }

  /// Takes the top-level [item] out of its list: its marker goes, its lines
  /// lose the marker's indent, and blank lines part it from the items
  /// around it.
  void _leaveList(EditList edits, int item) {
    final range = context.tree.rangeOf(item);
    final marker = context.prefixes.markerOf(item);
    if (range == null || marker == null) return;
    final (start, end) = range;
    edits.delete(start, marker.end);
    final column = context.prefixes.markerColumn(item);
    final lines = context.lineStarts(start, end);
    for (final line in lines.skip(1)) {
      _removeSpaces(edits, line + column, marker.width);
    }
    final outside = _blank(context.prefixes.outside(item));
    if (context.siblingItem(item, after: false) != _noNode) {
      edits.insert(context.tree.lineStart(start), '$outside\n');
    }
    final next = context.siblingItem(item, after: true);
    if (next case final following when following != _noNode) {
      final nextRange = context.tree.rangeOf(following);
      if (nextRange != null) {
        edits.insert(context.tree.lineStart(nextRange.$1), '$outside\n');
      }
    }
  }

  void _removeSpaces(EditList edits, int from, int most) {
    final text = context.text;
    var cursor = from;
    while (cursor < text.length &&
        cursor - from < most &&
        text.codeUnitAt(cursor) == 0x20) {
      cursor++;
    }
    edits.delete(from, cursor);
  }

  bool _isEmptyLine(int line) {
    final tree = context.tree;
    return tree.lineEnd(line) == line;
  }

  /// The items whose first line is from [start]'s line to [end], without
  /// those inside another of them, which move with it.
  List<int> _itemsBetween(int start, int end) {
    final tree = context.tree;
    final first = tree.lineStart(start);
    final items = <int>[];
    for (final node in tree.blocksInOrder()) {
      if (tree.tagOf(node) != Atoms.li) continue;
      final range = tree.rangeOf(node);
      if (range == null) continue;
      final opens = range.$1 >= first && range.$1 <= end;
      final holdsStart = range.$1 <= start && start <= range.$2;
      if (!opens && !holdsStart) continue;
      items.add(node);
    }
    // Of an item holding the start and the items inside it, the innermost.
    final innermost = <int>[
      for (final item in items)
        if (!items.any(
          (other) =>
              other != item &&
              tree.holds(item, other) &&
              (tree.rangeOf(other)?.$1 ?? 0) <= start,
        ))
          item,
    ];
    return [
      for (final item in innermost)
        if (!innermost.any((other) => other != item && tree.holds(other, item)))
          item,
    ];
  }

  SourceChange _keepingSelection(EditList edits, int start, int end) {
    final built = edits.build();
    final change = SourceChange(built);
    return SourceChange(
      built,
      selection: (base: change.mapOffset(start), extent: change.mapOffset(end)),
    );
  }

  static String _blank(String prefix) => prefix.trimRight();
}
