import 'package:fluffy_markdown/src/inline/inline.dart';
import 'package:fluffy_markdown/src/text/text.dart';

/// Reads entity and numeric character references, and backslash escapes,
/// as Markdown does.
abstract final class Entities {
  /// The text of the character reference that starts with the `&` at
  /// [index] of [text] and its length, or `null` when none starts there.
  static (String, int)? decodeAt(String text, int index, int end) {
    var cursor = index + 1;
    if (cursor >= end) return null;
    if (text.codeUnitAt(cursor) == Chars.hash) {
      cursor++;
      if (cursor >= end) return null;
      final isHex = (text.codeUnitAt(cursor) | 0x20) == 0x78;
      if (isHex) cursor++;
      final digitsStart = cursor;
      var value = 0;
      final (most, radix) = switch (isHex) {
        true => (6, 16),
        false => (7, 10),
      };
      while (cursor < end && cursor - digitsStart < most) {
        final unit = text.codeUnitAt(cursor);
        final digit = switch (isHex) {
          true => _hexValue(unit),
          false => switch (Chars.isDigit(unit)) {
            true => unit - 0x30,
            false => -1,
          },
        };
        if (digit < 0) break;
        value = value * radix + digit;
        cursor++;
      }
      final noDigits = cursor == digitsStart;
      if (noDigits || cursor >= end) return null;
      if (text.codeUnitAt(cursor) != 0x3B) return null;
      return (_codePointText(value), cursor + 1 - index);
    }
    final nameStart = cursor;
    while (cursor < end &&
        cursor - nameStart < 32 &&
        Chars.isAsciiAlphanumeric(text.codeUnitAt(cursor))) {
      cursor++;
    }
    if (cursor == nameStart || cursor >= end) return null;
    if (text.codeUnitAt(cursor) != 0x3B) return null;
    final decoded = namedEntities[text.substring(nameStart, cursor)];
    if (decoded == null) return null;
    return (decoded, cursor + 1 - index);
  }

  static int _hexValue(int unit) {
    if (Chars.isDigit(unit)) return unit - 0x30;
    final lower = unit | 0x20;
    if (lower >= 0x61 && lower <= 0x66) return lower - 0x61 + 10;
    return -1;
  }

  static String _codePointText(int value) {
    final invalid =
        value == 0 || value > 0x10FFFF || (value >= 0xD800 && value <= 0xDFFF);
    if (invalid) return '�';
    return String.fromCharCode(value);
  }

  /// [text] in `[start, end)` with backslash escapes and character
  /// references read, as link destinations, titles and info strings are.
  static String unescape(String text, int start, int end) {
    var plain = true;
    for (var index = start; index < end; index++) {
      final unit = text.codeUnitAt(index);
      if (unit == Chars.backslash || unit == Chars.ampersand) {
        plain = false;
        break;
      }
    }
    if (plain) return text.substring(start, end);
    final buffer = StringBuffer();
    var index = start;
    var runStart = start;
    while (index < end) {
      final unit = text.codeUnitAt(index);
      if (unit == Chars.backslash &&
          index + 1 < end &&
          Chars.isAsciiPunctuation(text.codeUnitAt(index + 1))) {
        buffer.write(text.substring(runStart, index));
        runStart = index + 1;
        index += 2;
        continue;
      }
      if (unit == Chars.ampersand) {
        final reference = decodeAt(text, index, end);
        if (reference != null) {
          final (decoded, length) = reference;
          buffer
            ..write(text.substring(runStart, index))
            ..write(decoded);
          index += length;
          runStart = index;
          continue;
        }
      }
      index++;
    }
    buffer.write(text.substring(runStart, end));
    return buffer.toString();
  }

  /// [text] with its character references read, its backslashes kept.
  static String decodeAll(String text) {
    if (!text.contains('&')) return text;
    final buffer = StringBuffer();
    var index = 0;
    var runStart = 0;
    while (index < text.length) {
      if (text.codeUnitAt(index) == Chars.ampersand) {
        final reference = decodeAt(text, index, text.length);
        if (reference != null) {
          final (decoded, length) = reference;
          buffer
            ..write(text.substring(runStart, index))
            ..write(decoded);
          index += length;
          runStart = index;
          continue;
        }
      }
      index++;
    }
    buffer.write(text.substring(runStart));
    return buffer.toString();
  }
}
