import 'package:fluffy_markdown/src/inline/inline.dart';
import 'package:fluffy_markdown/src/text/text.dart';

/// Recognises the markers that start and end blocks, on one line
/// `[at, end)` of the source, as cmark-gfm's scanners do. A length of `0`
/// means no match.
abstract final class BlockScanners {
  static bool _isSpaceChar(int unit) =>
      unit == Chars.space || unit == Chars.tab || unit == 0x0B || unit == 0x0C;

  static int _skipSpaceChars(String text, int at, int end) {
    var cursor = at;
    while (cursor < end && _isSpaceChar(text.codeUnitAt(cursor))) {
      cursor++;
    }
    return cursor;
  }

  /// `#` to `######` followed by spaces or the line end; the length
  /// includes the spaces.
  static int atxHeading(String text, int at, int end) {
    var cursor = at;
    while (cursor < end &&
        cursor - at < 7 &&
        text.codeUnitAt(cursor) == Chars.hash) {
      cursor++;
    }
    final level = cursor - at;
    if (level == 0 || level > 6) return 0;
    if (cursor == end) return level;
    if (!Chars.isSpaceOrTab(text.codeUnitAt(cursor))) return 0;
    while (cursor < end && Chars.isSpaceOrTab(text.codeUnitAt(cursor))) {
      cursor++;
    }
    return cursor - at;
  }

  /// Where an ATX heading's text ends on its line `[lineStart, end)`, past
  /// its closing sequence of `#`s, given that it starts at [contentStart].
  static int atxContentEnd(
    String text,
    int lineStart,
    int contentStart,
    int end,
  ) {
    var last = end;
    while (last > lineStart && Chars.isAsciiSpace(text.codeUnitAt(last - 1))) {
      last--;
    }
    var cursor = last - 1;
    while (cursor >= lineStart && text.codeUnitAt(cursor) == Chars.hash) {
      cursor--;
    }
    final chopped =
        cursor != last - 1 &&
        cursor >= lineStart &&
        Chars.isSpaceOrTab(text.codeUnitAt(cursor));
    if (chopped) {
      last = cursor;
      while (last > lineStart &&
          Chars.isAsciiSpace(text.codeUnitAt(last - 1))) {
        last--;
      }
    }
    if (last < contentStart) return contentStart;
    return last;
  }

  /// Three or more backticks with no backtick after them on the line, or
  /// three or more tildes; the length of the run.
  static int openingFence(String text, int at, int end) {
    if (at >= end) return 0;
    final fence = text.codeUnitAt(at);
    if (fence != Chars.backtick && fence != Chars.tilde) return 0;
    var cursor = at;
    while (cursor < end && text.codeUnitAt(cursor) == fence) {
      cursor++;
    }
    final length = cursor - at;
    if (length < 3) return 0;
    if (fence == Chars.backtick) {
      for (var index = cursor; index < end; index++) {
        if (text.codeUnitAt(index) == Chars.backtick) return 0;
      }
    }
    return length;
  }

  /// A run of three or more of the fence character at [at] followed only
  /// by spaces; the length of the run.
  static int closingFence(String text, int at, int end) {
    if (at >= end) return 0;
    final fence = text.codeUnitAt(at);
    if (fence != Chars.backtick && fence != Chars.tilde) return 0;
    var cursor = at;
    while (cursor < end && text.codeUnitAt(cursor) == fence) {
      cursor++;
    }
    final length = cursor - at;
    if (length < 3) return 0;
    if (_skipSpaceChars(text, cursor, end) != end) return 0;
    return length;
  }

  /// `=`s or `-`s followed only by spaces: 1 or 2, the heading level.
  static int setextUnderline(String text, int at, int end) {
    if (at >= end) return 0;
    final marker = text.codeUnitAt(at);
    if (marker != Chars.equals && marker != Chars.dash) return 0;
    var cursor = at;
    while (cursor < end && text.codeUnitAt(cursor) == marker) {
      cursor++;
    }
    if (_skipSpaceChars(text, cursor, end) != end) return 0;
    return switch (marker == Chars.equals) {
      true => 1,
      false => 2,
    };
  }

  /// Three or more `*`, `-` or `_` alike, with spaces between: 1 or 0.
  static int thematicBreak(String text, int at, int end) {
    if (at >= end) return 0;
    final marker = text.codeUnitAt(at);
    if (marker != Chars.star &&
        marker != Chars.dash &&
        marker != Chars.underscore) {
      return 0;
    }
    var count = 0;
    for (var index = at; index < end; index++) {
      final unit = text.codeUnitAt(index);
      if (unit == marker) {
        count++;
        continue;
      }
      if (!Chars.isSpaceOrTab(unit)) return 0;
    }
    return switch (count >= 3) {
      true => 1,
      false => 0,
    };
  }

  /// `[^label]:` and the spaces after it; the length.
  static int footnoteDefinition(String text, int at, int end) {
    if (at + 1 >= end || text.codeUnitAt(at) != Chars.openBracket) return 0;
    if (text.codeUnitAt(at + 1) != Chars.caret) return 0;
    var cursor = at + 2;
    while (cursor < end) {
      final unit = text.codeUnitAt(cursor);
      if (unit == Chars.closeBracket ||
          unit == Chars.space ||
          unit == Chars.tab ||
          unit == 0) {
        break;
      }
      cursor++;
    }
    if (cursor == at + 2) return 0;
    if (cursor >= end || text.codeUnitAt(cursor) != Chars.closeBracket) {
      return 0;
    }
    if (cursor + 1 >= end || text.codeUnitAt(cursor + 1) != Chars.colon) {
      return 0;
    }
    cursor = _skipSpaceChars(text, cursor + 2, end);
    return cursor - at;
  }

  /// A task list item's marker line: a list marker, spaces, `[ ]` or `[x]`
  /// and a space, read from the line's start; the length.
  static int taskMarker(String text, int lineStart, int end) {
    var cursor = _skipSpaceChars(text, lineStart, end);
    if (cursor >= end) return 0;
    final unit = text.codeUnitAt(cursor);
    if (unit == Chars.dash || unit == Chars.plus || unit == Chars.star) {
      cursor++;
    } else if (Chars.isDigit(unit)) {
      while (cursor < end && Chars.isDigit(text.codeUnitAt(cursor))) {
        cursor++;
      }
      // Any character but a line ending ends the number.
      if (cursor >= end) return 0;
      cursor++;
    } else {
      return 0;
    }
    final spaces = cursor;
    cursor = _skipSpaceChars(text, cursor, end);
    if (cursor == spaces || cursor + 3 > end) return 0;
    if (text.codeUnitAt(cursor) != Chars.openBracket) return 0;
    final mark = text.codeUnitAt(cursor + 1);
    if (mark != Chars.space && (mark | 0x20) != 0x78) return 0;
    if (text.codeUnitAt(cursor + 2) != Chars.closeBracket) return 0;
    cursor += 3;
    final after = _skipSpaceChars(text, cursor, end);
    if (after == cursor) return 0;
    return after - lineStart;
  }

  static const List<String> _rawTags = ['script', 'pre', 'style', 'textarea'];

  static const Set<String> _blockTags = {
    'address', 'article', 'aside', 'base', 'basefont', 'blockquote', 'body', //
    'caption', 'center', 'col', 'colgroup', 'dd', 'details', 'dialog', 'dir',
    'div', 'dl', 'dt', 'fieldset', 'figcaption', 'figure', 'footer', 'form',
    'frame', 'frameset', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'head', 'header',
    'hr', 'html', 'iframe', 'legend', 'li', 'link', 'main', 'menu',
    'menuitem', 'nav', 'noframes', 'ol', 'optgroup', 'option', 'p', 'param',
    'search', 'section', 'summary', 'table', 'tbody', 'td', 'tfoot', 'th',
    'thead', 'title', 'tr', 'track', 'ul',
  };

  /// The type, 1 to 6, of the HTML block the line starts, or `0`.
  static int htmlBlockStart(String text, int at, int end) {
    if (at + 1 >= end || text.codeUnitAt(at) != Chars.lessThan) return 0;
    final next = text.codeUnitAt(at + 1);
    if (next == Chars.bang) {
      if (_startsWith(text, at, end, '<!--')) return 2;
      if (_startsWith(text, at, end, '<![CDATA[')) return 5;
      if (at + 2 < end && Chars.isAsciiLetter(text.codeUnitAt(at + 2))) {
        return 4;
      }
      return 0;
    }
    if (next == Chars.question) return 3;
    final closing = next == Chars.slash;
    final nameStart = switch (closing) {
      true => at + 2,
      false => at + 1,
    };
    var cursor = nameStart;
    while (cursor < end && Chars.isAsciiAlphanumeric(text.codeUnitAt(cursor))) {
      cursor++;
    }
    if (cursor == nameStart) return 0;
    final name = text.substring(nameStart, cursor).toLowerCase();
    final after = switch (cursor < end) {
      true => text.codeUnitAt(cursor),
      false => Chars.lineFeed,
    };
    if (!closing && _rawTags.contains(name)) {
      final ends =
          Chars.isSpaceOrTab(after) ||
          Chars.isLineEnd(after) ||
          after == Chars.greaterThan;
      if (ends) return 1;
    }
    if (!_blockTags.contains(name)) return 0;
    final ends =
        Chars.isSpaceOrTab(after) ||
        Chars.isLineEnd(after) ||
        after == Chars.greaterThan ||
        (after == Chars.slash &&
            cursor + 1 < end &&
            text.codeUnitAt(cursor + 1) == Chars.greaterThan);
    return switch (ends) {
      true => 6,
      false => 0,
    };
  }

  /// Whether the line is a complete open tag (not of `pre`, `script`,
  /// `style` or `textarea`) or closing tag and spaces alone.
  static bool htmlBlockStart7(String text, int at, int end) {
    if (at + 1 >= end || text.codeUnitAt(at) != Chars.lessThan) return false;
    final closing = text.codeUnitAt(at + 1) == Chars.slash;
    final tagEnd = switch (closing) {
      true => HtmlTagScanner.closingTag(text, at, end),
      false => HtmlTagScanner.openTag(text, at, end),
    };
    if (tagEnd < 0) return false;
    if (!closing) {
      var cursor = at + 1;
      while (cursor < end &&
          (Chars.isAsciiAlphanumeric(text.codeUnitAt(cursor)) ||
              text.codeUnitAt(cursor) == Chars.dash)) {
        cursor++;
      }
      final name = text.substring(at + 1, cursor).toLowerCase();
      if (_rawTags.contains(name)) return false;
    }
    return _skipSpaceChars(text, tagEnd, end) == end;
  }

  /// Whether the line `[at, end)` holds the end of an HTML block of [type].
  static bool htmlBlockEnd(int type, String text, int at, int end) {
    final line = text.substring(at, end);
    return switch (type) {
      1 => _containsRawEnd(line.toLowerCase()),
      2 => line.contains('-->'),
      3 => line.contains('?>'),
      4 => line.contains('>'),
      5 => line.contains(']]>'),
      _ => false,
    };
  }

  static bool _containsRawEnd(String lower) =>
      lower.contains('</script>') ||
      lower.contains('</pre>') ||
      lower.contains('</style>') ||
      lower.contains('</textarea>');

  static bool _startsWith(String text, int at, int end, String prefix) =>
      at + prefix.length <= end && text.startsWith(prefix, at);

  /// The cells of a table delimiter row such as `| :-- | --: |`, or `0`.
  static int tableDelimiterRow(String text, int at, int end) {
    var cursor = at;
    if (cursor < end && text.codeUnitAt(cursor) == Chars.pipe) cursor++;
    var cells = 0;
    while (true) {
      cursor = _skipSpaceChars(text, cursor, end);
      if (cursor < end && text.codeUnitAt(cursor) == Chars.colon) cursor++;
      final dashes = cursor;
      while (cursor < end && text.codeUnitAt(cursor) == Chars.dash) {
        cursor++;
      }
      if (cursor == dashes) return 0;
      if (cursor < end && text.codeUnitAt(cursor) == Chars.colon) cursor++;
      cursor = _skipSpaceChars(text, cursor, end);
      cells++;
      if (cursor >= end) return cells;
      if (text.codeUnitAt(cursor) != Chars.pipe) return 0;
      cursor++;
      final rest = _skipSpaceChars(text, cursor, end);
      if (rest >= end) return cells;
    }
  }

  /// The cells of the table row `[at, end)`, or `0` when it is no row.
  static int tableRowCells(String text, int at, int end) =>
      tableRow(text, at, end, null);

  /// Splits the table row `[at, end)` into its cells, telling [cell] each
  /// one's range without the spaces around it, and returns how many there
  /// are, or `0` when the line is no row.
  static int tableRow(
    String text,
    int at,
    int end,
    void Function(int start, int end)? cell,
  ) {
    var cursor = at + _cellEnd(text, at, end);
    var cells = 0;
    var more = true;
    while (cursor < end && more) {
      final cellLength = _cellText(text, cursor, end);
      final pipeLength = _cellEnd(text, cursor + cellLength, end);
      if (cellLength > 0 || pipeLength > 0) {
        cells++;
        if (cell != null) {
          var from = cursor;
          var to = cursor + cellLength;
          while (from < to && Chars.isAsciiSpace(text.codeUnitAt(from))) {
            from++;
          }
          while (to > from && Chars.isAsciiSpace(text.codeUnitAt(to - 1))) {
            to--;
          }
          cell(from, to);
        }
      }
      cursor += cellLength + pipeLength;
      if (pipeLength > 0) continue;
      cursor = _skipSpaceChars(text, cursor, end);
      more = false;
    }
    if (cursor != end) return 0;
    return cells;
  }

  /// A cell's text: escaped characters and anything but a pipe.
  static int _cellText(String text, int at, int end) {
    var cursor = at;
    while (cursor < end) {
      final unit = text.codeUnitAt(cursor);
      if (unit == Chars.backslash &&
          cursor + 1 < end &&
          Chars.isAsciiPunctuation(text.codeUnitAt(cursor + 1))) {
        cursor += 2;
        continue;
      }
      if (unit == Chars.pipe) break;
      cursor++;
    }
    return cursor - at;
  }

  /// A pipe and the spaces after it.
  static int _cellEnd(String text, int at, int end) {
    if (at >= end || text.codeUnitAt(at) != Chars.pipe) return 0;
    return _skipSpaceChars(text, at + 1, end) - at;
  }
}
