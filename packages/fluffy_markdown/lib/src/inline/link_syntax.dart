import 'package:fluffy_markdown/src/text/text.dart';

/// The parts of links shared by inline links and link reference
/// definitions: labels, destinations and titles.
abstract final class LinkSyntax {
  /// The longest link label, in characters between its brackets.
  static const int maxLabelLength = 999;

  /// The end of the link label that starts with the `[` at [start] (past
  /// its `]`), or `-1`.
  static int scanLabel(String text, int start, int end) {
    if (start >= end || text.codeUnitAt(start) != Chars.openBracket) {
      return -1;
    }
    var cursor = start + 1;
    var length = 0;
    while (cursor < end) {
      final unit = text.codeUnitAt(cursor);
      if (unit == Chars.openBracket) return -1;
      if (unit == Chars.closeBracket) return cursor + 1;
      if (unit == Chars.backslash) {
        cursor++;
        length++;
        if (cursor < end && Chars.isAsciiPunctuation(text.codeUnitAt(cursor))) {
          cursor++;
          length++;
        }
      } else {
        cursor++;
        length++;
      }
      if (length > maxLabelLength) return -1;
    }
    return -1;
  }

  /// Whether the label text `[start, end)` holds more than whitespace.
  static bool hasContent(String text, int start, int end) {
    for (var index = start; index < end; index++) {
      if (!Chars.isAsciiSpace(text.codeUnitAt(index))) return true;
    }
    return false;
  }

  /// A link destination at [start]: where it ends, and the range of its
  /// text without angle brackets, or `null`.
  static (int, int, int)? scanDestination(String text, int start, int end) {
    if (start < end && text.codeUnitAt(start) == Chars.lessThan) {
      var cursor = start + 1;
      while (cursor < end) {
        final unit = text.codeUnitAt(cursor);
        if (unit == Chars.greaterThan) return (cursor + 1, start + 1, cursor);
        if (unit == Chars.backslash) {
          cursor += 2;
          continue;
        }
        if (unit == Chars.lessThan || Chars.isLineEnd(unit)) return null;
        cursor++;
      }
      return null;
    }
    var cursor = start;
    var depth = 0;
    while (cursor < end) {
      final unit = text.codeUnitAt(cursor);
      if (unit == Chars.backslash &&
          cursor + 1 < end &&
          Chars.isAsciiPunctuation(text.codeUnitAt(cursor + 1))) {
        cursor += 2;
        continue;
      }
      if (unit == Chars.openParen) {
        depth++;
        if (depth > 32) return null;
        cursor++;
        continue;
      }
      if (unit == Chars.closeParen) {
        if (depth == 0) break;
        depth--;
        cursor++;
        continue;
      }
      if (unit <= Chars.space || unit == 0x7F) break;
      cursor++;
    }
    if (cursor == start || depth != 0) return null;
    return (cursor, start, cursor);
  }

  /// The end of the link title at [start], or `-1`.
  static int scanTitle(String text, int start, int end) {
    if (start >= end) return -1;
    final open = text.codeUnitAt(start);
    final close = switch (open) {
      Chars.quote => Chars.quote,
      Chars.apostrophe => Chars.apostrophe,
      Chars.openParen => Chars.closeParen,
      _ => -1,
    };
    if (close < 0) return -1;
    var cursor = start + 1;
    while (cursor < end) {
      final unit = text.codeUnitAt(cursor);
      if (unit == Chars.backslash && cursor + 1 < end) {
        cursor += 2;
        continue;
      }
      if (unit == close) return cursor + 1;
      if (open == Chars.openParen && unit == Chars.openParen) return -1;
      cursor++;
    }
    return -1;
  }

  /// Past spaces and tabs from [start].
  static int skipSpaces(String text, int start, int end) {
    var cursor = start;
    while (cursor < end && Chars.isSpaceOrTab(text.codeUnitAt(cursor))) {
      cursor++;
    }
    return cursor;
  }

  /// Past a line ending at [start], or [start] when none is there.
  static int skipLineEnd(String text, int start, int end) {
    if (start >= end) return start;
    final unit = text.codeUnitAt(start);
    if (unit == Chars.lineFeed) return start + 1;
    if (unit != Chars.carriageReturn) return start;
    final crlf =
        start + 1 < end && text.codeUnitAt(start + 1) == Chars.lineFeed;
    return switch (crlf) {
      true => start + 2,
      false => start + 1,
    };
  }

  /// Past spaces and tabs with at most one line ending among them.
  static int skipSpacesAndLine(String text, int start, int end) {
    final afterSpaces = skipSpaces(text, start, end);
    final afterLine = skipLineEnd(text, afterSpaces, end);
    if (afterLine == afterSpaces) return afterSpaces;
    return skipSpaces(text, afterLine, end);
  }

  /// A label as definitions and references match it: trimmed, its runs of
  /// whitespace one space, and case folded.
  static String normalizeLabel(String text, int start, int end) {
    final buffer = StringBuffer();
    var pendingSpace = false;
    for (var index = start; index < end; index++) {
      final unit = text.codeUnitAt(index);
      if (Chars.isAsciiSpace(unit)) {
        pendingSpace = buffer.isNotEmpty;
        continue;
      }
      if (pendingSpace) {
        buffer.writeCharCode(Chars.space);
        pendingSpace = false;
      }
      buffer.writeCharCode(unit);
    }
    // Case folding: lower case, with the German sharp s folded to `ss` as
    // Unicode's full folding does.
    return buffer.toString().toLowerCase().replaceAll('ß', 'ss');
  }

  static const String _hex = '0123456789ABCDEF';

  /// [url] as a link's `href` holds it: what a URL may not hold
  /// percent-encoded as UTF-8, as cmark-gfm writes it.
  static String normalizeUrl(String url) {
    var safe = true;
    for (var index = 0; index < url.length; index++) {
      if (!_isHrefSafe(url.codeUnitAt(index))) {
        safe = false;
        break;
      }
    }
    if (safe) return url;
    final buffer = StringBuffer();
    final runes = url.runes;
    for (final rune in runes) {
      if (rune < 0x80 && _isHrefSafe(rune)) {
        buffer.writeCharCode(rune);
        continue;
      }
      for (final byte in _utf8(rune)) {
        buffer
          ..writeCharCode(Chars.percent)
          ..writeCharCode(_hex.codeUnitAt(byte >> 4))
          ..writeCharCode(_hex.codeUnitAt(byte & 0xF));
      }
    }
    return buffer.toString();
  }

  /// Whether a URL keeps [unit] as written: letters, digits and
  /// `-_.+!*'(),%#@?=;:/&$~`.
  static bool _isHrefSafe(int unit) {
    if (Chars.isAsciiAlphanumeric(unit)) return true;
    return switch (unit) {
      0x21 || 0x23 || 0x24 || 0x25 || 0x26 || 0x27 || 0x28 || 0x29 => true,
      0x2A || 0x2B || 0x2C || 0x2D || 0x2E || 0x2F || 0x3A || 0x3B => true,
      0x3D || 0x3F || 0x40 || 0x5F || 0x7E => true,
      _ => false,
    };
  }

  static List<int> _utf8(int rune) {
    if (rune < 0x80) return [rune];
    if (rune < 0x800) return [0xC0 | (rune >> 6), 0x80 | (rune & 0x3F)];
    if (rune < 0x10000) {
      return [
        0xE0 | (rune >> 12),
        0x80 | ((rune >> 6) & 0x3F),
        0x80 | (rune & 0x3F),
      ];
    }
    return [
      0xF0 | (rune >> 18),
      0x80 | ((rune >> 12) & 0x3F),
      0x80 | ((rune >> 6) & 0x3F),
      0x80 | (rune & 0x3F),
    ];
  }
}
