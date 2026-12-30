import 'dart:typed_data';

import 'package:fluffy_pdf/src/syntax/objects.dart';

/// What [Lexer.next] found.
enum Token {
  end,
  integer,
  real,
  name,
  string,
  arrayOpen,
  arrayClose,
  dictOpen,
  dictClose,
  keyword,
}

const int _regular = 0;
const int _space = 1;
const int _delimiter = 2;

final Uint8List _kinds = () {
  final kinds = Uint8List(256);
  for (final byte in const [0, 9, 10, 12, 13, 32]) {
    kinds[byte] = _space;
  }
  for (final byte in '()<>[]{}/%'.codeUnits) {
    kinds[byte] = _delimiter;
  }
  return kinds;
}();

/// Whether [byte] is PDF white space.
bool isPdfSpace(int byte) => _kinds[byte] == _space;

final Map<int, String> _nameCache = {};

const List<double> _tenths = [
  1, 1e-1, 1e-2, 1e-3, 1e-4, 1e-5, 1e-6, 1e-7, 1e-8, 1e-9, 1e-10, 1e-11, //
  1e-12, 1e-13, 1e-14, 1e-15,
];

/// Splits PDF syntax into tokens.
///
/// Reading a number allocates nothing: it lands in [numberValue]. Content
/// streams are mostly numbers, so this is what drawing speed starts with.
final class Lexer {
  Lexer(this.bytes, [this.position = 0, int? end]) : end = end ?? bytes.length;

  final Uint8List bytes;
  final int end;
  int position;

  /// Where the last token started.
  int tokenStart = 0;

  /// The value of the last [Token.integer] or [Token.real].
  double numberValue = 0;

  /// The value of the last [Token.name].
  String nameValue = '';

  /// The value of the last [Token.string].
  Uint8List stringValue = Uint8List(0);

  /// The first bytes of the last [Token.keyword], up to four of them, with
  /// the first one lowest: `BT` is `0x5442`.
  int keywordCode = 0;

  int get keywordLength => position - tokenStart;

  String get keyword => String.fromCharCodes(bytes, tokenStart, position);

  /// Whether the last token ran into the end, so more input could change it.
  bool get isAtEnd => position >= end;

  void skipSpace() {
    final bytes = this.bytes;
    final end = this.end;
    var at = position;
    while (at < end) {
      final byte = bytes[at];
      if (_kinds[byte] == _space) {
        at++;
        continue;
      }
      if (byte != 0x25) break;
      while (at < end && bytes[at] != 10 && bytes[at] != 13) {
        at++;
      }
    }
    position = at;
  }

  Token next() {
    skipSpace();
    tokenStart = position;
    if (position >= end) return Token.end;
    final byte = bytes[position];
    if (byte <= 0x39 && byte >= 0x2B && byte != 0x2C && byte != 0x2F) {
      return _number();
    }
    switch (byte) {
      case 0x2F:
        position++;
        return _name();
      case 0x28:
        position++;
        return _literalString();
      case 0x3C:
        position++;
        if (position < end && bytes[position] == 0x3C) {
          position++;
          return Token.dictOpen;
        }
        return _hexString();
      case 0x3E:
        position++;
        if (position < end && bytes[position] == 0x3E) {
          position++;
          return Token.dictClose;
        }
        return next();
      case 0x5B:
        position++;
        return Token.arrayOpen;
      case 0x5D:
        position++;
        return Token.arrayClose;
      case 0x7B || 0x7D:
        position++;
        keywordCode = byte;
        return Token.keyword;
      case 0x29:
        position++;
        return next();
    }
    return _keyword();
  }

  Token _keyword() {
    final bytes = this.bytes;
    var at = position;
    var code = 0;
    var shift = 0;
    while (at < end && _kinds[bytes[at]] == _regular) {
      if (shift < 32) code |= bytes[at] << shift;
      shift += 8;
      at++;
    }
    keywordCode = code;
    position = at;
    return Token.keyword;
  }

  Token _number() {
    final bytes = this.bytes;
    final end = this.end;
    var at = position;
    var isNegative = false;
    var byte = bytes[at];
    while (byte == 0x2D || byte == 0x2B) {
      if (byte == 0x2D) isNegative = true;
      at++;
      if (at >= end) break;
      byte = bytes[at];
    }
    var value = 0.0;
    final digitsStart = at;
    var whole = 0;
    while (at < end) {
      final digit = bytes[at] - 0x30;
      if (digit < 0 || digit > 9) break;
      if (at - digitsStart < 15) {
        whole = whole * 10 + digit;
      } else {
        value = value * 10;
      }
      at++;
    }
    value += whole;
    var isReal = false;
    if (at < end && bytes[at] == 0x2E) {
      isReal = true;
      at++;
      var fraction = 0;
      var places = 0;
      while (at < end) {
        final digit = bytes[at] - 0x30;
        if (digit < 0 || digit > 9) break;
        if (places < 15) {
          fraction = fraction * 10 + digit;
          places++;
        }
        at++;
      }
      value += fraction * _tenths[places];
    }
    // Some writers leave a stray minus or letters inside a number.
    while (at < end && bytes[at] == 0x2D) {
      at++;
      while (at < end && bytes[at] >= 0x30 && bytes[at] <= 0x39) {
        at++;
      }
    }
    position = at;
    if (isNegative) value = -value;
    numberValue = value;
    if (isReal) return Token.real;
    return Token.integer;
  }

  Token _name() {
    final bytes = this.bytes;
    final start = position;
    var at = start;
    var hash = 0;
    var hasEscape = false;
    while (at < end) {
      final byte = bytes[at];
      if (_kinds[byte] != _regular) break;
      if (byte == 0x23) hasEscape = true;
      hash = (hash * 31 + byte) & 0x3FFFFFFF;
      at++;
    }
    position = at;
    if (hasEscape) {
      nameValue = _escapedName(start, at);
      return Token.name;
    }
    final length = at - start;
    final cached = _nameCache[hash];
    if (cached != null && _isSame(cached, start, length)) {
      nameValue = cached;
      return Token.name;
    }
    final name = String.fromCharCodes(bytes, start, at);
    if (_nameCache.length < 4096) _nameCache[hash] = name;
    nameValue = name;
    return Token.name;
  }

  bool _isSame(String name, int start, int length) {
    if (name.length != length) return false;
    for (var i = 0; i < length; i++) {
      if (name.codeUnitAt(i) != bytes[start + i]) return false;
    }
    return true;
  }

  String _escapedName(int start, int stop) {
    final codes = <int>[];
    for (var i = start; i < stop; i++) {
      if (bytes[i] == 0x23 && i + 2 < stop) {
        final high = hexDigit(bytes[i + 1]);
        final low = hexDigit(bytes[i + 2]);
        if (high >= 0 && low >= 0) {
          codes.add((high << 4) | low);
          i += 2;
          continue;
        }
      }
      codes.add(bytes[i]);
    }
    return String.fromCharCodes(codes);
  }

  Token _literalString() {
    final bytes = this.bytes;
    final start = position;
    // Most strings have neither escapes nor nested parentheses.
    var at = start;
    while (at < end) {
      final byte = bytes[at];
      if (byte == 0x29) {
        stringValue = Uint8List.sublistView(bytes, start, at);
        position = at + 1;
        return Token.string;
      }
      if (byte == 0x5C || byte == 0x28 || byte == 13) break;
      at++;
    }
    final out = BytesBuilder(copy: false);
    var depth = 1;
    at = start;
    while (at < end) {
      final byte = bytes[at++];
      if (byte == 0x28) depth++;
      if (byte == 0x29) {
        depth--;
        if (depth == 0) break;
      }
      if (byte == 13) {
        if (at < end && bytes[at] == 10) at++;
        out.addByte(10);
        continue;
      }
      if (byte != 0x5C) {
        out.addByte(byte);
        continue;
      }
      if (at >= end) break;
      final escape = bytes[at++];
      switch (escape) {
        case 0x6E:
          out.addByte(10);
        case 0x72:
          out.addByte(13);
        case 0x74:
          out.addByte(9);
        case 0x62:
          out.addByte(8);
        case 0x66:
          out.addByte(12);
        case 13:
          if (at < end && bytes[at] == 10) at++;
        case 10:
          break;
        case >= 0x30 && <= 0x37:
          var code = escape - 0x30;
          for (var n = 0; n < 2 && at < end; n++) {
            final digit = bytes[at] - 0x30;
            if (digit < 0 || digit > 7) break;
            code = code * 8 + digit;
            at++;
          }
          out.addByte(code & 255);
        default:
          out.addByte(escape);
      }
    }
    position = at;
    stringValue = out.takeBytes();
    return Token.string;
  }

  Token _hexString() {
    final bytes = this.bytes;
    final out = BytesBuilder(copy: false);
    var high = -1;
    var at = position;
    while (at < end) {
      final byte = bytes[at++];
      if (byte == 0x3E) break;
      final digit = hexDigit(byte);
      if (digit < 0) continue;
      if (high < 0) {
        high = digit;
        continue;
      }
      out.addByte((high << 4) | digit);
      high = -1;
    }
    if (high >= 0) out.addByte(high << 4);
    position = at;
    stringValue = out.takeBytes();
    return Token.string;
  }
}

/// The value of a hexadecimal digit, or -1.
int hexDigit(int byte) => switch (byte) {
  >= 0x30 && <= 0x39 => byte - 0x30,
  >= 0x41 && <= 0x46 => byte - 0x37,
  >= 0x61 && <= 0x66 => byte - 0x57,
  _ => -1,
};

/// Builds objects out of the tokens of [lexer].
final class ObjectParser {
  ObjectParser(this.lexer, this.resolver, {this.decryptString});

  final Lexer lexer;
  final PdfResolver resolver;

  /// Decrypts the strings of an encrypted file.
  final Uint8List Function(Uint8List bytes)? decryptString;

  static const int _maxDepth = 200;

  /// The next object. A word that is not part of any object comes back as a
  /// [PdfKeyword], the end as a [PdfKeyword] with an empty value.
  Object? read() => _object(lexer.next(), 0);

  /// Reads the object whose first token, [token], was read already.
  Object? readFrom(Token token) => _object(token, 0);

  Object? _object(Token token, int depth) {
    switch (token) {
      case Token.integer:
        return _integerOrRef();
      case Token.real:
        return lexer.numberValue;
      case Token.name:
        return PdfName(lexer.nameValue);
      case Token.string:
        final decrypt = decryptString;
        if (decrypt == null) return PdfString(lexer.stringValue);
        return PdfString(decrypt(lexer.stringValue));
      case Token.arrayOpen:
        return _array(depth);
      case Token.dictOpen:
        return _dict(depth);
      case Token.keyword:
        return switch (lexer.keyword) {
          'true' => true,
          'false' => false,
          'null' => null,
          final word => PdfKeyword(word),
        };
      case Token.end || Token.arrayClose || Token.dictClose:
        return const PdfKeyword('');
    }
  }

  Object? _integerOrRef() {
    final value = lexer.numberValue;
    final number = value.toInt();
    if (number < 0) return number;
    // `12 0 R` starts like two numbers, so look ahead.
    final bytes = lexer.bytes;
    var at = lexer.position;
    final end = lexer.end;
    if (at >= end || _kinds[bytes[at]] != _space) return number;
    while (at < end && _kinds[bytes[at]] == _space) {
      at++;
    }
    final digits = at;
    var generation = 0;
    while (at < end && bytes[at] >= 0x30 && bytes[at] <= 0x39) {
      generation = generation * 10 + bytes[at] - 0x30;
      at++;
      if (at - digits > 5) return number;
    }
    if (at == digits || at >= end || _kinds[bytes[at]] != _space) return number;
    while (at < end && _kinds[bytes[at]] == _space) {
      at++;
    }
    if (at >= end || bytes[at] != 0x52) return number;
    if (at + 1 < end && _kinds[bytes[at + 1]] == _regular) return number;
    lexer.position = at + 1;
    return PdfRef(number, generation);
  }

  List<Object?> _array(int depth) {
    final items = <Object?>[];
    if (depth > _maxDepth) return items;
    while (true) {
      final token = lexer.next();
      if (token == Token.end || token == Token.arrayClose) return items;
      if (token == Token.dictClose) continue;
      final item = _object(token, depth + 1);
      if (item is PdfKeyword) {
        // The array was never closed.
        if (item.value == 'endobj' || item.value == 'stream') return items;
        continue;
      }
      items.add(item);
    }
  }

  PdfDict _dict(int depth) {
    final entries = <String, Object?>{};
    final dict = PdfDict(entries, resolver);
    if (depth > _maxDepth) return dict;
    while (true) {
      final token = lexer.next();
      if (token == Token.end || token == Token.dictClose) return dict;
      if (token != Token.name) {
        if (token == Token.keyword) {
          final word = lexer.keyword;
          if (word == 'endobj' || word == 'stream') {
            lexer.position = lexer.tokenStart;
            return dict;
          }
        }
        continue;
      }
      final key = lexer.nameValue;
      final first = lexer.next();
      if (first == Token.dictClose || first == Token.end) return dict;
      final value = _object(first, depth + 1);
      if (value is PdfKeyword) continue;
      if (value != null) entries[key] = value;
    }
  }
}
