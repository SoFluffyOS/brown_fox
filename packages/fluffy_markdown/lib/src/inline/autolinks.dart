import 'package:fluffy_markdown/src/text/text.dart';

/// Autolinks: `<scheme:...>` and `<user@host>`, and GitHub's extended ones,
/// `www.` and `http://` links and e-mail addresses found in plain text, as
/// cmark-gfm finds them.
abstract final class Autolinks {
  /// The end (past `>`) of an absolute URI autolink whose scheme starts at
  /// [start], just after its `<`, or `-1`.
  static int scanUri(String text, int start, int end) {
    var cursor = start;
    if (cursor >= end || !Chars.isAsciiLetter(text.codeUnitAt(cursor))) {
      return -1;
    }
    cursor++;
    while (cursor < end) {
      final unit = text.codeUnitAt(cursor);
      final inScheme =
          Chars.isAsciiAlphanumeric(unit) ||
          unit == Chars.plus ||
          unit == Chars.dot ||
          unit == Chars.dash;
      if (!inScheme) break;
      cursor++;
    }
    final schemeLength = cursor - start;
    if (schemeLength < 2 || schemeLength > 32) return -1;
    if (cursor >= end || text.codeUnitAt(cursor) != Chars.colon) return -1;
    cursor++;
    while (cursor < end) {
      final unit = text.codeUnitAt(cursor);
      if (unit == Chars.greaterThan) return cursor + 1;
      if (unit <= Chars.space || unit == Chars.lessThan) return -1;
      cursor++;
    }
    return -1;
  }

  /// The end (past `>`) of an e-mail autolink starting at [start], just
  /// after its `<`, or `-1`.
  static int scanEmail(String text, int start, int end) {
    var cursor = start;
    while (cursor < end && _isEmailLocal(text.codeUnitAt(cursor))) {
      cursor++;
    }
    if (cursor == start || cursor >= end) return -1;
    if (text.codeUnitAt(cursor) != Chars.at) return -1;
    cursor++;
    while (true) {
      final labelStart = cursor;
      while (cursor < end &&
          cursor - labelStart < 63 &&
          (Chars.isAsciiAlphanumeric(text.codeUnitAt(cursor)) ||
              text.codeUnitAt(cursor) == Chars.dash)) {
        cursor++;
      }
      final length = cursor - labelStart;
      if (length == 0) return -1;
      final first = text.codeUnitAt(labelStart);
      final last = text.codeUnitAt(cursor - 1);
      if (!Chars.isAsciiAlphanumeric(first) ||
          !Chars.isAsciiAlphanumeric(last)) {
        return -1;
      }
      if (cursor >= end) return -1;
      final unit = text.codeUnitAt(cursor);
      if (unit == Chars.greaterThan) return cursor + 1;
      if (unit != Chars.dot) return -1;
      cursor++;
    }
  }

  static bool _isEmailLocal(int unit) {
    if (Chars.isAsciiAlphanumeric(unit)) return true;
    return switch (unit) {
      0x2E || 0x21 || 0x23 || 0x24 || 0x25 || 0x26 || 0x27 || 0x2A => true,
      0x2B || 0x2F || 0x3D || 0x3F || 0x5E || 0x5F || 0x60 || 0x7B => true,
      0x7C || 0x7D || 0x7E || 0x2D => true,
      _ => false,
    };
  }

  static bool _isSpace(int unit) =>
      unit == Chars.space ||
      (unit >= Chars.tab && unit <= Chars.carriageReturn);

  /// Whether the code point at [index] may be part of a host name: neither
  /// whitespace nor punctuation.
  static bool _isHostChar(String text, int index, int end) {
    final codePoint = Chars.codePointAt(text, index, end);
    return !Chars.isUnicodeWhitespace(codePoint) && !_isPunctuation(codePoint);
  }

  /// Punctuation as cmark-gfm's autolinker reads it: any ASCII
  /// punctuation, and past ASCII the Unicode punctuation alone.
  static bool _isPunctuation(int codePoint) =>
      Chars.isPunctuationNoSymbols(codePoint);

  /// How much of `[start, end)` makes a domain, or `0`; without
  /// [allowShort] it needs a dot.
  static int _checkDomain(
    String text,
    int start,
    int end, {
    required bool allowShort,
  }) {
    var underscoresLast = 0;
    var underscoresBefore = 0;
    var dots = 0;
    var index = start + 1;
    while (index < end - 1) {
      final unit = text.codeUnitAt(index);
      if (unit == Chars.backslash && index < end - 2) {
        index++;
      }
      final current = text.codeUnitAt(index);
      if (current == Chars.underscore) {
        underscoresLast++;
      } else if (current == Chars.dot) {
        underscoresBefore = underscoresLast;
        underscoresLast = 0;
        dots++;
      } else if (!_isHostChar(text, index, end) && current != Chars.dash) {
        break;
      }
      index++;
    }
    if ((underscoresBefore > 0 || underscoresLast > 0) && dots <= 10) {
      return 0;
    }
    if (allowShort) return index - start;
    return switch (dots > 0) {
      true => index - start,
      false => 0,
    };
  }

  /// Trims what may not end an autolink from `[start, start + length)`:
  /// trailing punctuation, an unbalanced `)`, an entity-like `&...;`.
  static int trimEnd(String text, int start, int initialLength) {
    var length = initialLength;
    var opening = 0;
    var closing = 0;
    for (var index = 0; index < length; index++) {
      final unit = text.codeUnitAt(start + index);
      if (unit == Chars.lessThan) {
        length = index;
        break;
      }
      if (unit == Chars.openParen) opening++;
      if (unit == Chars.closeParen) closing++;
    }
    while (length > 0) {
      final unit = text.codeUnitAt(start + length - 1);
      switch (unit) {
        case Chars.closeParen:
          if (closing <= opening) return length;
          closing--;
          length--;
        case 0x3F || 0x21 || 0x2E || 0x2C || 0x3A || 0x2A || 0x5F || 0x7E:
          length--;
        case 0x27 || 0x22:
          length--;
        case 0x3B:
          var cursor = length - 2;
          while (cursor > 0 &&
              Chars.isAsciiLetter(text.codeUnitAt(start + cursor))) {
            cursor--;
          }
          final isEntity =
              cursor >= 0 &&
              cursor < length - 2 &&
              text.codeUnitAt(start + cursor) == Chars.ampersand;
          length = switch (isEntity) {
            true => cursor,
            false => length - 1,
          };
        default:
          return length;
      }
    }
    return length;
  }

  /// [end], or where [stop] is first met from [at] on before it.
  static int _endBefore(String text, int at, int end, int stop) {
    if (stop < 0) return end;
    for (var index = at; index < end; index++) {
      if (text.codeUnitAt(index) == stop) return index;
    }
    return end;
  }

  /// A `www.` link at [at]: its range and URL, or `null`. The link ends
  /// before [stop], a host's mark.
  static (int, int, String)? matchWww(
    String text,
    int start,
    int at,
    int end, {
    int stop = -1,
  }) {
    end = _endBefore(text, at, end, stop);
    if (at > start) {
      final before = text.codeUnitAt(at - 1);
      final allowed =
          before == Chars.star ||
          before == Chars.underscore ||
          before == Chars.tilde ||
          before == Chars.openParen ||
          _isSpace(before);
      if (!allowed) return null;
    }
    if (end - at < 4 || !text.startsWith('www.', at)) return null;
    var linkEnd = _checkDomain(text, at, end, allowShort: false);
    if (linkEnd == 0) return null;
    while (at + linkEnd < end) {
      final unit = text.codeUnitAt(at + linkEnd);
      if (_isSpace(unit) || unit == Chars.lessThan) break;
      linkEnd++;
    }
    linkEnd = trimEnd(text, at, linkEnd);
    if (linkEnd == 0) return null;
    return (at, at + linkEnd, 'http://${text.substring(at, at + linkEnd)}');
  }

  /// A `scheme://` link whose `:` is at [at]: its range and URL, or `null`.
  /// The link ends before [stop], a host's mark.
  static (int, int, String)? matchUrl(
    String text,
    int start,
    int at,
    int end, {
    int stop = -1,
  }) {
    end = _endBefore(text, at, end, stop);
    if (end - at < 4) return null;
    if (text.codeUnitAt(at + 1) != Chars.slash ||
        text.codeUnitAt(at + 2) != Chars.slash) {
      return null;
    }
    var rewind = 0;
    while (at - rewind > start &&
        Chars.isAsciiLetter(text.codeUnitAt(at - rewind - 1))) {
      rewind++;
    }
    final from = at - rewind;
    final scheme = text.substring(from, at).toLowerCase();
    final safe = scheme == 'http' || scheme == 'https' || scheme == 'ftp';
    if (!safe) return null;
    if (at + 3 >= end || !_isHostChar(text, at + 3, end)) return null;
    var linkEnd = 3;
    final domain = _checkDomain(text, at + 3, end, allowShort: true);
    if (domain == 0) return null;
    linkEnd += domain;
    while (at + linkEnd < end) {
      final unit = text.codeUnitAt(at + linkEnd);
      if (_isSpace(unit) || unit == Chars.lessThan) break;
      linkEnd++;
    }
    linkEnd = trimEnd(text, at, linkEnd);
    if (linkEnd == 0) return null;
    return (from, at + linkEnd, text.substring(from, at + linkEnd));
  }

  /// The e-mail addresses in [text], as cmark-gfm links them in plain
  /// text: each as its range and URL.
  static List<(int, int, String)> findEmails(String text) {
    final found = <(int, int, String)>[];
    final length = text.length;
    var start = 0;
    var offset = 0;
    while (start + offset < length) {
      final at = text.indexOf('@', start + offset);
      if (at < 0) break;
      var maxRewind = at - (start + offset);
      var mailto = true;
      var isXmpp = false;
      var dots = 0;
      // The `@` found, or one found after it while reading the domain.
      while (true) {
        final atIndex = start + offset + maxRewind;
        var rewind = 0;
        for (; rewind < maxRewind; rewind++) {
          final unit = text.codeUnitAt(atIndex - rewind - 1);
          if (Chars.isAsciiAlphanumeric(unit)) continue;
          if (unit == Chars.dot ||
              unit == Chars.plus ||
              unit == Chars.dash ||
              unit == Chars.underscore) {
            continue;
          }
          if (unit == Chars.colon) {
            if (_validProtocol('mailto:', text, atIndex, rewind, maxRewind)) {
              mailto = false;
              continue;
            }
            if (_validProtocol('xmpp:', text, atIndex, rewind, maxRewind)) {
              mailto = false;
              isXmpp = true;
              continue;
            }
          }
          break;
        }
        if (rewind == 0) {
          offset += maxRewind + 1;
          break;
        }
        final remaining = length - atIndex;
        var linkEnd = 1;
        var anotherAt = false;
        for (; linkEnd < remaining; linkEnd++) {
          final unit = text.codeUnitAt(atIndex + linkEnd);
          if (Chars.isAsciiAlphanumeric(unit)) continue;
          if (unit == Chars.at) {
            anotherAt = true;
            break;
          }
          final dotBeforeAlphanumeric =
              unit == Chars.dot &&
              linkEnd < remaining - 1 &&
              Chars.isAsciiAlphanumeric(text.codeUnitAt(atIndex + linkEnd + 1));
          if (dotBeforeAlphanumeric) {
            dots++;
            continue;
          }
          if (unit == Chars.slash && isXmpp) continue;
          if (unit != Chars.dash && unit != Chars.underscore) break;
        }
        if (anotherAt) {
          offset += maxRewind + 1;
          maxRewind = linkEnd - 1;
          continue;
        }
        final lastUnit = text.codeUnitAt(atIndex + linkEnd - 1);
        final rejected =
            linkEnd < 2 ||
            dots == 0 ||
            (!Chars.isAsciiLetter(lastUnit) && lastUnit != Chars.dot);
        if (rejected) {
          offset += maxRewind + linkEnd;
          break;
        }
        linkEnd = trimEnd(text, atIndex, linkEnd);
        if (linkEnd == 0) {
          offset += maxRewind + 1;
          break;
        }
        final from = atIndex - rewind;
        final to = atIndex + linkEnd;
        final address = text.substring(from, to);
        found.add((
          from,
          to,
          switch (mailto) {
            true => 'mailto:$address',
            false => address,
          },
        ));
        start = to;
        offset = 0;
        break;
      }
    }
    return found;
  }

  static bool _validProtocol(
    String protocol,
    String text,
    int atIndex,
    int rewind,
    int maxRewind,
  ) {
    final length = protocol.length;
    if (length > maxRewind - rewind) return false;
    final protocolStart = atIndex - rewind - length;
    if (!text.startsWith(protocol, protocolStart)) return false;
    if (length == maxRewind - rewind) return true;
    final before = text.codeUnitAt(protocolStart - 1);
    return !Chars.isAsciiAlphanumeric(before);
  }
}
