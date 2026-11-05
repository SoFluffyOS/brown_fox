import 'package:fluffy_markdown/src/text/text.dart';

/// Recognises the raw HTML Markdown lets through: open and closing tags,
/// comments, processing instructions, declarations and CDATA sections.
abstract final class HtmlTagScanner {
  /// The end of the raw HTML that starts with the `<` at [start], or `-1`.
  static int scan(String text, int start, int end) {
    final next = start + 1;
    if (next >= end) return -1;
    final unit = text.codeUnitAt(next);
    if (Chars.isAsciiLetter(unit)) return openTag(text, start, end);
    if (unit == Chars.slash) return closingTag(text, start, end);
    if (unit == Chars.question) return _processing(text, start, end);
    if (unit != Chars.bang) return -1;
    if (_startsWith(text, next, end, '!--')) return _comment(text, start, end);
    if (_startsWith(text, next, end, '![CDATA[')) {
      final close = text.indexOf(']]>', start + 9);
      return _found(close, end, 3);
    }
    if (next + 1 < end && Chars.isAsciiLetter(text.codeUnitAt(next + 1))) {
      final close = text.indexOf('>', next + 2);
      return _found(close, end, 1);
    }
    return -1;
  }

  static int _found(int at, int end, int length) {
    if (at < 0 || at + length > end) return -1;
    return at + length;
  }

  static bool _startsWith(String text, int index, int end, String prefix) {
    if (index + prefix.length > end) return false;
    return text.startsWith(prefix, index);
  }

  static int _comment(String text, int start, int end) {
    final contentStart = start + 4;
    if (_startsWith(text, contentStart, end, '>')) return contentStart + 1;
    if (_startsWith(text, contentStart, end, '->')) return contentStart + 2;
    final close = text.indexOf('-->', contentStart);
    return _found(close, end, 3);
  }

  static int _processing(String text, int start, int end) {
    final close = text.indexOf('?>', start + 2);
    return _found(close, end, 2);
  }

  /// The end of the open tag at [start], or `-1`.
  static int openTag(String text, int start, int end) {
    var cursor = _tagName(text, start + 1, end);
    if (cursor < 0) return -1;
    while (true) {
      final afterSpace = _whitespace(text, cursor, end);
      if (afterSpace >= end) return -1;
      final unit = text.codeUnitAt(afterSpace);
      if (unit == Chars.greaterThan) return afterSpace + 1;
      if (unit == Chars.slash) {
        final closes =
            afterSpace + 1 < end &&
            text.codeUnitAt(afterSpace + 1) == Chars.greaterThan;
        return switch (closes) {
          true => afterSpace + 2,
          false => -1,
        };
      }
      final hadSpace = afterSpace > cursor;
      if (!hadSpace) return -1;
      final attributeEnd = _attribute(text, afterSpace, end);
      if (attributeEnd < 0) return -1;
      cursor = attributeEnd;
    }
  }

  /// The end of the closing tag at [start], or `-1`.
  static int closingTag(String text, int start, int end) {
    final cursor = _tagName(text, start + 2, end);
    if (cursor < 0) return -1;
    final afterSpace = _whitespace(text, cursor, end);
    if (afterSpace >= end) return -1;
    if (text.codeUnitAt(afterSpace) != Chars.greaterThan) return -1;
    return afterSpace + 1;
  }

  static int _tagName(String text, int start, int end) {
    if (start >= end || !Chars.isAsciiLetter(text.codeUnitAt(start))) {
      return -1;
    }
    var cursor = start + 1;
    while (cursor < end) {
      final unit = text.codeUnitAt(cursor);
      if (!Chars.isAsciiAlphanumeric(unit) && unit != Chars.dash) break;
      cursor++;
    }
    return cursor;
  }

  /// Spaces, tabs and at most one line ending.
  static int _whitespace(String text, int start, int end) {
    var cursor = start;
    var lineEnds = 0;
    while (cursor < end) {
      final unit = text.codeUnitAt(cursor);
      if (Chars.isSpaceOrTab(unit)) {
        cursor++;
        continue;
      }
      if (unit == Chars.lineFeed || unit == Chars.carriageReturn) {
        if (lineEnds == 1) break;
        lineEnds++;
        final crlf =
            unit == Chars.carriageReturn &&
            cursor + 1 < end &&
            text.codeUnitAt(cursor + 1) == Chars.lineFeed;
        cursor += switch (crlf) {
          true => 2,
          false => 1,
        };
        continue;
      }
      break;
    }
    return cursor;
  }

  static int _attribute(String text, int start, int end) {
    final first = text.codeUnitAt(start);
    final startsName =
        Chars.isAsciiLetter(first) ||
        first == Chars.underscore ||
        first == Chars.colon;
    if (!startsName) return -1;
    var cursor = start + 1;
    while (cursor < end) {
      final unit = text.codeUnitAt(cursor);
      final inName =
          Chars.isAsciiAlphanumeric(unit) ||
          unit == Chars.underscore ||
          unit == Chars.dot ||
          unit == Chars.colon ||
          unit == Chars.dash;
      if (!inName) break;
      cursor++;
    }
    final beforeEquals = _whitespace(text, cursor, end);
    if (beforeEquals >= end || text.codeUnitAt(beforeEquals) != Chars.equals) {
      return cursor;
    }
    final valueStart = _whitespace(text, beforeEquals + 1, end);
    if (valueStart >= end) return -1;
    final quote = text.codeUnitAt(valueStart);
    if (quote == Chars.quote || quote == Chars.apostrophe) {
      final close = text.indexOf(String.fromCharCode(quote), valueStart + 1);
      if (close < 0 || close >= end) return -1;
      return close + 1;
    }
    var valueEnd = valueStart;
    while (valueEnd < end) {
      final unit = text.codeUnitAt(valueEnd);
      final stops =
          Chars.isAsciiSpace(unit) ||
          unit == Chars.quote ||
          unit == Chars.apostrophe ||
          unit == Chars.equals ||
          unit == Chars.lessThan ||
          unit == Chars.greaterThan ||
          unit == Chars.backtick;
      if (stops) break;
      valueEnd++;
    }
    if (valueEnd == valueStart) return -1;
    return valueEnd;
  }
}
