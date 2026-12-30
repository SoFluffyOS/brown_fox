import 'dart:typed_data';

import 'package:fluffy_pdf/src/filters/stream_decoder.dart';
import 'package:fluffy_pdf/src/fonts/character_maps.dart';
import 'package:fluffy_pdf/src/syntax/lexer.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

typedef _Range = ({int low, int high, int value});

/// Splits the strings of a composite font into codes, and maps codes to
/// character identifiers or to text.
final class CMap {
  CMap._();

  /// The CMap whose codes are two bytes that are the identifier itself.
  factory CMap.identity({bool isVertical = false}) {
    final map = CMap._()
      ..isVertical = isVertical
      .._isIdentity = true;
    map._spaces.add((bytes: 2, low: 0, high: 0xFFFF));
    return map;
  }

  /// The CMap whose codes are UTF-16 text.
  static final CMap unicode = CMap.identity()..isUnicode = true;

  /// One of the maps that files name without including them.
  factory CMap.predefined(
    CodeRanges ranges,
    List<({int bytes, int low, int high})> spaces, {
    required bool isVertical,
  }) {
    final map = CMap._()
      ..isVertical = isVertical
      ..ranges = ranges;
    map._spaces.addAll(spaces);
    return map;
  }

  /// Reads the `/Encoding` of a composite font. [find] looks up a predefined
  /// map by its name.
  factory CMap.of(Object? encoding, CMap? Function(String name) find) {
    if (encoding is PdfStream) return CMap.parse(encoding, find);
    if (encoding case PdfName(:final value)) {
      final known = find(value);
      if (known != null) return known;
    }
    final name = switch (encoding) {
      PdfName(:final value) => value,
      _ => 'Identity-H',
    };
    final map = CMap.identity(isVertical: name.endsWith('V'));
    // The codes of these are text already.
    if (name.contains('UCS2') || name.contains('UTF16')) map.isUnicode = true;
    return map;
  }

  /// Reads the CMap program in [stream].
  factory CMap.parse(PdfStream stream, [CMap? Function(String name)? find]) {
    final map = CMap._();
    switch (stream.dict['UseCMap']) {
      case final PdfStream base:
        map._copy(CMap.parse(base, find));
      case PdfName(:final value) when value.startsWith('Identity'):
        map._copy(CMap.identity());
      case PdfName(:final value):
        final base = find?.call(value);
        if (base != null) map._copy(base);
    }
    if (stream.dict.integer('WMode') == 1) map.isVertical = true;
    map._read(decodeStream(stream).bytes);
    return map;
  }

  bool isVertical = false;

  /// Whether codes are UTF-16 text.
  bool isUnicode = false;

  /// The codes of a predefined map.
  CodeRanges? ranges;
  bool _isIdentity = false;
  final List<({int bytes, int low, int high})> _spaces = [];
  final Map<int, int> _single = {};
  final List<_Range> _ranges = [];
  final Map<int, String> _text = {};
  final List<_Range> _textRanges = [];
  bool _isSorted = false;

  void _copy(CMap other) {
    _isIdentity = other._isIdentity;
    ranges = other.ranges;
    _spaces.addAll(other._spaces);
    _single.addAll(other._single);
    _ranges.addAll(other._ranges);
  }

  static int _value(Uint8List bytes) {
    var value = 0;
    for (final byte in bytes) {
      value = (value * 256 + byte) & 0xFFFFFFFF;
    }
    return value;
  }

  static String _utf16(Uint8List bytes) {
    if (bytes.length == 1) return String.fromCharCode(bytes[0]);
    return String.fromCharCodes([
      for (var i = 0; i + 1 < bytes.length; i += 2)
        (bytes[i] << 8) | bytes[i + 1],
    ]);
  }

  void _read(Uint8List bytes) {
    final lexer = Lexer(bytes);
    while (true) {
      final token = lexer.next();
      if (token == Token.end) return;
      if (token == Token.name && lexer.nameValue == 'WMode') {
        if (lexer.next() == Token.integer) {
          isVertical = lexer.numberValue == 1;
        }
        continue;
      }
      if (token != Token.keyword) continue;
      switch (lexer.keyword) {
        case 'begincodespacerange':
          while (lexer.next() == Token.string) {
            final low = lexer.stringValue;
            if (lexer.next() != Token.string) break;
            _spaces.add((
              bytes: low.length,
              low: _value(low),
              high: _value(lexer.stringValue),
            ));
          }
        case 'begincidchar':
          while (lexer.next() == Token.string) {
            final code = _value(lexer.stringValue);
            if (lexer.next() != Token.integer) break;
            _single[code] = lexer.numberValue.toInt();
          }
        case 'begincidrange':
          while (lexer.next() == Token.string) {
            final low = _value(lexer.stringValue);
            if (lexer.next() != Token.string) break;
            final high = _value(lexer.stringValue);
            if (lexer.next() != Token.integer) break;
            _ranges.add((
              low: low,
              high: high,
              value: lexer.numberValue.toInt(),
            ));
          }
        case 'beginbfchar':
          while (lexer.next() == Token.string) {
            final code = _value(lexer.stringValue);
            if (lexer.next() != Token.string) break;
            _text[code] = _utf16(lexer.stringValue);
          }
        case 'beginbfrange':
          _readTextRanges(lexer);
      }
    }
  }

  void _readTextRanges(Lexer lexer) {
    while (lexer.next() == Token.string) {
      final low = _value(lexer.stringValue);
      if (lexer.next() != Token.string) return;
      final high = _value(lexer.stringValue);
      final token = lexer.next();
      if (token == Token.arrayOpen) {
        for (var code = low; lexer.next() == Token.string; code++) {
          _text[code] = _utf16(lexer.stringValue);
        }
        continue;
      }
      if (token != Token.string) return;
      final target = lexer.stringValue;
      if (target.length <= 2) {
        _textRanges.add((low: low, high: high, value: _value(target)));
        continue;
      }
      // Only the last unit of a longer text counts up.
      final start = Uint8List.fromList(target);
      for (var code = low; code <= high && code - low < 256; code++) {
        _text[code] = _utf16(start);
        start[start.length - 1]++;
      }
    }
  }

  /// The number of bytes of the code that starts at [at].
  int codeLength(Uint8List bytes, int at) {
    if (_spaces.isEmpty) return 2;
    var value = 0;
    for (var n = 1; n <= 4 && at + n <= bytes.length; n++) {
      value = value * 256 + bytes[at + n - 1];
      for (final space in _spaces) {
        if (space.bytes != n) continue;
        var isInside = true;
        for (var shift = 0; shift < n * 8; shift += 8) {
          final part = (value >> shift) & 255;
          if (part < (space.low >> shift) & 255 ||
              part > (space.high >> shift) & 255) {
            isInside = false;
            break;
          }
        }
        if (isInside) return n;
      }
    }
    return _spaces.first.bytes.clamp(1, 4);
  }

  static int _find(List<_Range> ranges, int code) {
    var low = 0;
    var high = ranges.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (ranges[middle].high < code) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    if (low < ranges.length && ranges[low].low <= code) return low;
    return -1;
  }

  void _sort() {
    if (_isSorted) return;
    _isSorted = true;
    _ranges.sort((a, b) => a.low.compareTo(b.low));
    _textRanges.sort((a, b) => a.low.compareTo(b.low));
  }

  /// The character identifier of [code].
  int cid(int code) {
    final single = _single[code];
    if (single != null) return single;
    _sort();
    final at = _find(_ranges, code);
    if (at >= 0) return _ranges[at].value + code - _ranges[at].low;
    if (_isIdentity) return code;
    return ranges?[code] ?? 0;
  }

  /// The text that [code] stands for, or null.
  String? text(int code) {
    final single = _text[code];
    if (single != null) return single;
    if (isUnicode) return String.fromCharCode(code);
    _sort();
    final at = _find(_textRanges, code);
    if (at < 0) return null;
    final value = _textRanges[at].value + code - _textRanges[at].low;
    if (value > 0x10FFFF) return null;
    return String.fromCharCode(value);
  }
}
