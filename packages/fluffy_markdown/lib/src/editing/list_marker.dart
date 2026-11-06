import 'package:fluffy_markdown/src/text/text.dart';

/// A list item's marker as written at the start of its first line: a
/// bullet or a number with its delimiter, the spaces after it and a task
/// box.
final class ListMarker {
  const ListMarker({
    required this.start,
    required this.end,
    required this.bullet,
    required this.number,
    required this.delimiter,
    required this.taskStart,
    required this.checked,
  });

  /// Reads the marker at [start] of [text], or `null` when there is none.
  static ListMarker? read(String text, int start) {
    var cursor = start;
    if (cursor >= text.length) return null;
    final first = text.codeUnitAt(cursor);
    var bullet = 0;
    var number = -1;
    var delimiter = 0;
    if (first == Chars.dash || first == Chars.plus || first == Chars.star) {
      bullet = first;
      cursor++;
    }
    if (bullet == 0) {
      final digitsStart = cursor;
      while (cursor < text.length &&
          cursor - digitsStart < 9 &&
          Chars.isDigit(text.codeUnitAt(cursor))) {
        cursor++;
      }
      if (cursor == digitsStart || cursor >= text.length) return null;
      final unit = text.codeUnitAt(cursor);
      if (unit != Chars.dot && unit != Chars.closeParen) return null;
      number = int.parse(text.substring(digitsStart, cursor));
      delimiter = unit;
      cursor++;
    }
    final markEnd = cursor;
    while (cursor < text.length &&
        cursor - markEnd < 4 &&
        Chars.isSpaceOrTab(text.codeUnitAt(cursor))) {
      cursor++;
    }
    final atLineEnd =
        cursor >= text.length || Chars.isLineEnd(text.codeUnitAt(cursor));
    if (cursor == markEnd && !atLineEnd) return null;
    var taskStart = -1;
    var checked = false;
    final boxEnd = cursor + 3;
    final hasBox =
        boxEnd <= text.length &&
        text.codeUnitAt(cursor) == Chars.openBracket &&
        text.codeUnitAt(cursor + 2) == Chars.closeBracket;
    if (hasBox) {
      final mark = text.codeUnitAt(cursor + 1);
      final isTask = mark == Chars.space || mark == 0x78 || mark == 0x58;
      final followed =
          boxEnd >= text.length ||
          Chars.isSpaceOrTab(text.codeUnitAt(boxEnd)) ||
          Chars.isLineEnd(text.codeUnitAt(boxEnd));
      if (isTask && followed) {
        taskStart = cursor;
        checked = mark != Chars.space;
      }
    }
    return ListMarker(
      start: start,
      end: cursor,
      bullet: bullet,
      number: number,
      delimiter: delimiter,
      taskStart: taskStart,
      checked: checked,
    );
  }

  /// Where the marker starts.
  final int start;

  /// Where the item's content starts on the line, after the marker's
  /// spaces and before any task box.
  final int end;

  /// `-`, `+` or `*`, or 0 for a number.
  final int bullet;

  /// The number of an ordered item, or -1.
  final int number;

  /// `.` or `)` after a number, or 0.
  final int delimiter;

  /// Where a task box `[ ]` starts, or -1.
  final int taskStart;

  final bool checked;

  bool get isTask => taskStart >= 0;

  bool get isOrdered => number >= 0;

  /// How far the item's content stands in from the marker: the indent of
  /// the lines that go on in the item.
  int get width => switch (end - start) {
    final width when width > 0 => width,
    _ => 1,
  };

  /// The marker of the item after this one: the same bullet, the next
  /// number, an unchecked box for a task.
  String get next {
    final mark = switch (isOrdered) {
      true => '${number + 1}${String.fromCharCode(delimiter)}',
      false => String.fromCharCode(bullet),
    };
    final spaces = ' ' * (width - mark.length).clamp(1, 4);
    final box = switch (isTask) {
      true => '[ ] ',
      false => '',
    };
    return '$mark$spaces$box';
  }
}
