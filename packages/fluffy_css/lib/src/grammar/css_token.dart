import 'package:fluffy_core/fluffy_core.dart';

/// The kind of one component value of a declaration.
enum TokenKind {
  ident,
  number,
  percent,
  dimension,
  string,
  hash,
  function,
  delim,
  bracket,
  paren,
}

/// One component value: a word, a number with or without a unit, a string,
/// a function call kept whole, or a `,` or `/`.
final class CssToken {
  const CssToken(
    this.kind,
    this.text, {
    this.name = '',
    this.value = 0,
    this.isInteger = false,
    this.inner = '',
  });

  final TokenKind kind;

  /// The source of the token.
  final String text;

  /// The lower-case word of an identifier or function, the lower-case unit
  /// of a dimension, or the character of a delimiter.
  final String name;
  final double value;

  /// Whether a number has neither a point nor an exponent.
  final bool isInteger;

  /// What a function, parenthesis or bracket holds.
  final String inner;

  bool get isComma => kind == TokenKind.delim && name == ',';
  bool get isSlash => kind == TokenKind.delim && name == '/';
}

/// Splits a value into [CssToken]s.
abstract final class CssTokenizer {
  static final RegExp _numberPattern = RegExp(
    r'[+-]?(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?',
  );

  /// The tokens of [source], or `null` when it holds an open string or an
  /// unbalanced bracket, or more than [maxTokens] tokens.
  static List<CssToken>? tokenize(
    String source, {
    int maxTokens = PageLimits.cssTokensPerValue,
  }) {
    final tokens = <CssToken>[];
    var index = 0;
    var last = -1;
    final length = source.length;
    while (index < length) {
      // Every turn takes at least one character; a turn that took none would
      // add tokens for ever.
      if (index <= last || tokens.length >= maxTokens) return null;
      last = index;
      final unit = source.codeUnitAt(index);
      if (_isSpace(unit)) {
        index++;
        continue;
      }
      if (unit == 0x22 || unit == 0x27) {
        final end = _stringEnd(source, index);
        tokens.add(CssToken(TokenKind.string, source.substring(index, end)));
        index = end;
        continue;
      }
      if (unit == 0x28 || unit == 0x5B) {
        final close = _closing(source, index);
        if (close < 0) return null;
        final isOpen = close >= source.length;
        final end = switch (isOpen) {
          true => source.length,
          false => close,
        };
        tokens.add(
          CssToken(
            switch (unit) {
              0x28 => TokenKind.paren,
              _ => TokenKind.bracket,
            },
            source.substring(
              index,
              end +
                  switch (isOpen) {
                    true => 0,
                    false => 1,
                  },
            ),
            inner: source.substring(index + 1, end),
          ),
        );
        index =
            end +
            switch (isOpen) {
              true => 0,
              false => 1,
            };
        continue;
      }
      if (unit == 0x29 || unit == 0x5D || unit == 0x7B || unit == 0x7D) {
        return null;
      }
      if (_startsNumber(source, index)) {
        final match = _numberPattern.matchAsPrefix(source, index);
        if (match != null) {
          index = _number(source, match, tokens);
          continue;
        }
      }
      if (_isIdentStart(source, index)) {
        index = _word(source, index, tokens);
        if (index < 0) return null;
        continue;
      }
      if (unit == 0x23) {
        final (:end, name: _) = _identSequence(source, index + 1);
        tokens.add(CssToken(TokenKind.hash, source.substring(index, end)));
        index = end;
        continue;
      }
      final char = source[index];
      tokens.add(CssToken(TokenKind.delim, char, name: char));
      index++;
    }
    return tokens;
  }

  static int _number(String source, Match match, List<CssToken> tokens) {
    final text = match.group(0) ?? '';
    final value = double.tryParse(text) ?? 0;
    final isInteger = !text.contains(RegExp(r'[.eE]'));
    var end = match.end;
    if (end < source.length && source[end] == '%') {
      tokens.add(
        CssToken(
          TokenKind.percent,
          source.substring(match.start, end + 1),
          value: value,
        ),
      );
      return end + 1;
    }
    final unitStart = end;
    final (end: unitEnd, name: unit) = _identSequence(source, unitStart);
    end = unitEnd;
    if (end == unitStart) {
      tokens.add(
        CssToken(TokenKind.number, text, value: value, isInteger: isInteger),
      );
      return end;
    }
    tokens.add(
      CssToken(
        TokenKind.dimension,
        source.substring(match.start, end),
        name: unit.toLowerCase(),
        value: value,
      ),
    );
    return end;
  }

  static int _word(String source, int start, List<CssToken> tokens) {
    final (:end, name: written) = _identSequence(source, start);
    final name = written.toLowerCase();
    if (end < source.length && source[end] == '(') {
      final close = _closing(source, end);
      if (close < 0) return -1;
      final isOpen = close >= source.length;
      final stop = switch (isOpen) {
        true => source.length,
        false => close,
      };
      tokens.add(
        CssToken(
          TokenKind.function,
          source.substring(
            start,
            stop +
                switch (isOpen) {
                  true => 0,
                  false => 1,
                },
          ),
          name: name,
          inner: source.substring(end + 1, stop),
        ),
      );
      return stop +
          switch (isOpen) {
            true => 0,
            false => 1,
          };
    }
    tokens.add(
      CssToken(TokenKind.ident, source.substring(start, end), name: name),
    );
    return end;
  }

  static bool _startsNumber(String source, int index) {
    final unit = source.codeUnitAt(index);
    final next = switch (index + 1 < source.length) {
      true => source.codeUnitAt(index + 1),
      false => 0,
    };
    bool digit(int code) => code >= 0x30 && code <= 0x39;
    if (digit(unit)) return true;
    if (unit == 0x2E) return digit(next);
    if (unit == 0x2B || unit == 0x2D) {
      if (digit(next)) return true;
      final third = switch (index + 2 < source.length) {
        true => source.codeUnitAt(index + 2),
        false => 0,
      };
      return next == 0x2E && digit(third);
    }
    return false;
  }

  static bool _isIdentStart(String source, int index) {
    final unit = source.codeUnitAt(index);
    if (_isLetter(unit) || unit == 0x5F || unit >= 0x80) return true;
    if (unit == 0x5C) return _escapeLength(source, index) > 0;
    if (unit != 0x2D || index + 1 >= source.length) return false;
    final next = source.codeUnitAt(index + 1);
    if (next == 0x5C) return _escapeLength(source, index + 1) > 0;
    return _isLetter(next) || next == 0x2D || next == 0x5F || next >= 0x80;
  }

  /// The end of the name that starts at [start] and the name with its
  /// escapes read: `\75 nderline` is `underline`.
  static ({int end, String name}) _identSequence(String source, int start) {
    var end = start;
    StringBuffer? unescaped;
    while (end < source.length) {
      final unit = source.codeUnitAt(end);
      if (_isIdentPart(unit)) {
        unescaped?.writeCharCode(unit);
        end++;
        continue;
      }
      final escape = switch (unit) {
        0x5C => _escapeLength(source, end),
        _ => 0,
      };
      if (escape == 0) break;
      (unescaped ??= StringBuffer(source.substring(start, end))).writeCharCode(
        _escaped(source, end, escape),
      );
      end += escape;
    }
    final name = switch (unescaped) {
      final StringBuffer buffer => buffer.toString(),
      null => source.substring(start, end),
    };
    return (end: end, name: name);
  }

  /// How many characters the escape at [index] (a backslash) takes: up to
  /// six hex digits and one space after them, or one other character. Zero
  /// when the backslash escapes nothing, before a newline or at the end.
  static int _escapeLength(String source, int index) {
    if (index + 1 >= source.length) return 0;
    final next = source.codeUnitAt(index + 1);
    if (next == 0x0A || next == 0x0C || next == 0x0D) return 0;
    if (!_isHex(next)) return 2;
    var end = index + 1;
    while (end < source.length &&
        end - index <= 6 &&
        _isHex(source.codeUnitAt(end))) {
      end++;
    }
    if (end < source.length && _isSpace(source.codeUnitAt(end))) end++;
    return end - index;
  }

  /// The character the escape of [length] at [index] stands for; a code
  /// point of zero, a surrogate or one past Unicode is U+FFFD.
  static int _escaped(String source, int index, int length) {
    final next = source.codeUnitAt(index + 1);
    if (!_isHex(next)) return next;
    final digits = source.substring(index + 1, index + length).trim();
    final code = int.tryParse(digits, radix: 16) ?? 0;
    final isSurrogate = code >= 0xD800 && code <= 0xDFFF;
    if (code == 0 || isSurrogate || code > 0x10FFFF) return 0xFFFD;
    return code;
  }

  static bool _isHex(int unit) =>
      (unit >= 0x30 && unit <= 0x39) ||
      (unit >= 0x41 && unit <= 0x46) ||
      (unit >= 0x61 && unit <= 0x66);

  static bool _isLetter(int unit) =>
      (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x61 && unit <= 0x7A);

  static bool _isIdentPart(int unit) =>
      _isLetter(unit) ||
      (unit >= 0x30 && unit <= 0x39) ||
      unit == 0x2D ||
      unit == 0x5F ||
      unit >= 0x80;

  static bool _isSpace(int unit) =>
      unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0D;

  static int _stringEnd(String source, int start) {
    final quote = source.codeUnitAt(start);
    for (var index = start + 1; index < source.length; index++) {
      final unit = source.codeUnitAt(index);
      if (unit == 0x5C) {
        index++;
        continue;
      }
      if (unit == quote) return index + 1;
    }
    return source.length;
  }

  /// The index of the bracket that closes the one at [open].
  static int _closing(String source, int open) {
    final stack = <int>[];
    for (var index = open; index < source.length; index++) {
      final unit = source.codeUnitAt(index);
      switch (unit) {
        case 0x22 || 0x27:
          index = _stringEnd(source, index) - 1;
        case 0x5C:
          index++;
        case 0x28:
          stack.add(0x29);
        case 0x5B:
          stack.add(0x5D);
        case 0x7B:
          stack.add(0x7D);
        case 0x29 || 0x5D || 0x7D:
          if (stack.isEmpty || stack.removeLast() != unit) return -1;
          if (stack.isEmpty) return index;
      }
    }
    // The end of the text closes what is open.
    return source.length;
  }
}
