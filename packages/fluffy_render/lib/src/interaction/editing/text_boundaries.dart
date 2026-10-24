import 'package:flutter/services.dart';

/// Where the caret lands when it moves by a character or a word through a
/// text control's value. Characters are grapheme clusters, so an emoji or a
/// letter with its accents moves and deletes as one.
abstract final class TextBoundaries {
  static final RegExp _wordCharacter = RegExp(
    r'[\p{L}\p{N}\p{M}_]',
    unicode: true,
  );

  /// The start of the character before [offset].
  static int previousCharacter(String text, int offset) {
    if (offset <= 0) return 0;
    return CharacterBoundary(text).getLeadingTextBoundaryAt(offset - 1) ?? 0;
  }

  /// The end of the character after [offset].
  static int nextCharacter(String text, int offset) {
    if (offset >= text.length) return text.length;
    return CharacterBoundary(text).getTrailingTextBoundaryAt(offset) ??
        text.length;
  }

  static bool _isWord(String text, int index) {
    final unit = text.codeUnitAt(index);
    final isSurrogate = unit >= 0xD800 && unit <= 0xDFFF;
    if (isSurrogate) return true;
    return _wordCharacter.hasMatch(text[index]);
  }

  /// The start of the word before [offset]: spaces and punctuation are
  /// passed over first, as Alt+Left on macOS and Ctrl+Left elsewhere do.
  static int previousWordStart(String text, int offset) {
    var cursor = offset.clamp(0, text.length);
    while (cursor > 0 && !_isWord(text, cursor - 1)) {
      cursor--;
    }
    while (cursor > 0 && _isWord(text, cursor - 1)) {
      cursor--;
    }
    return cursor;
  }

  /// The end of the word after [offset], as Alt+Right on macOS and
  /// Ctrl+Right on Linux do.
  static int nextWordEnd(String text, int offset) {
    var cursor = offset.clamp(0, text.length);
    while (cursor < text.length && !_isWord(text, cursor)) {
      cursor++;
    }
    while (cursor < text.length && _isWord(text, cursor)) {
      cursor++;
    }
    return cursor;
  }

  /// The start of the next word after [offset], as Ctrl+Right on Windows
  /// does: past the rest of this word and the spaces after it.
  static int nextWordStart(String text, int offset) {
    var cursor = offset.clamp(0, text.length);
    while (cursor < text.length && _isWord(text, cursor)) {
      cursor++;
    }
    while (cursor < text.length && !_isWord(text, cursor)) {
      cursor++;
    }
    return cursor;
  }

  /// The word, run of spaces or single mark around [offset], which a double
  /// click selects.
  static (int, int) wordAt(String text, int offset) {
    if (text.isEmpty) return (0, 0);
    final at = switch (offset >= text.length) {
      true => text.length - 1,
      false => offset,
    };
    bool sameKind(int index) => switch (_isWord(text, at)) {
      true => _isWord(text, index),
      false => _isSpace(text, at) && _isSpace(text, index),
    };
    if (!_isWord(text, at) && !_isSpace(text, at)) {
      return (at, nextCharacter(text, at));
    }
    var start = at;
    while (start > 0 && sameKind(start - 1)) {
      start--;
    }
    var end = at;
    while (end < text.length && sameKind(end)) {
      end++;
    }
    return (start, end);
  }

  static bool _isSpace(String text, int index) {
    final unit = text.codeUnitAt(index);
    return unit == 0x20 || unit == 0x09 || unit == 0xA0 || unit == 0x3000;
  }

  /// The start of the line of [offset] in text broken by `\n`.
  static int lineStart(String text, int offset) {
    final at = offset.clamp(0, text.length);
    if (at == 0) return 0;
    return text.lastIndexOf('\n', at - 1) + 1;
  }

  /// The end of the line of [offset] in text broken by `\n`, before the
  /// break.
  static int lineEnd(String text, int offset) {
    final found = text.indexOf('\n', offset.clamp(0, text.length));
    return switch (found) {
      < 0 => text.length,
      final end => end,
    };
  }
}
