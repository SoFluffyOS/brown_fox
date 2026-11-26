import 'package:fluffy_core/src/text/named_entities.dart';

/// Replaces character references (`&amp;`, `&eacute;`, `&#65;`, `&#x41;`)
/// with their text, as the HTML tokenizer reads them: every named reference
/// of HTML, the legacy ones also without a semicolon (`&copy 2024`), the
/// longest name that matches first (`&notit;` reads `¬it;`), and numeric
/// ones mapped as the tokenizer maps them. In an attribute
/// ([inAttribute]) a legacy reference without its semicolon followed by
/// `=` or a letter or digit stays as written, as in a URL's query.
/// Unknown references stay as written.
String decodeHtmlEntities(String text, {bool inAttribute = false}) {
  var ampersand = text.indexOf('&');
  if (ampersand < 0) return text;
  final output = StringBuffer();
  var index = 0;
  while (ampersand >= 0) {
    output.write(text.substring(index, ampersand));
    final (decoded, end) = switch (_referenceAt(
      text,
      ampersand,
      inAttribute,
    )) {
      (final value, final stop) => (value, stop),
      null => ('&', ampersand + 1),
    };
    output.write(decoded);
    index = end;
    ampersand = text.indexOf('&', index);
  }
  output.write(text.substring(index));
  return output.toString();
}

/// The text of the reference whose `&` stands at [at] in [text] and where
/// it ends, or `null` when none starts there.
(String, int)? _referenceAt(String text, int at, bool inAttribute) {
  final start = at + 1;
  if (start >= text.length) return null;
  if (text.codeUnitAt(start) == _hash) {
    return numericReferenceAt(text, start + 1);
  }
  var end = start;
  while (end < text.length &&
      end - start < _longestName &&
      _isAlphanumeric(text.codeUnitAt(end))) {
    end++;
  }
  if (end == start) return null;
  final terminated = end < text.length && text.codeUnitAt(end) == _semicolon;
  if (terminated) {
    if (namedEntities[text.substring(start, end)] case final value?) {
      return (value, end + 1);
    }
  }
  // Without a semicolon only a legacy name reads, the longest that starts
  // the run of letters.
  for (var stop = _lesser(end, start + _longestLegacy); stop > start; stop--) {
    final name = text.substring(start, stop);
    if (!legacyEntities.contains(name)) continue;
    final next = switch (stop < text.length) {
      true => text.codeUnitAt(stop),
      false => -1,
    };
    final keptInAttribute =
        inAttribute && (next == _equals || _isAlphanumeric(next));
    if (keptInAttribute) return null;
    if (namedEntities[name] case final value?) return (value, stop);
  }
  return null;
}

/// The text of the numeric reference whose digits start at [start], after
/// `&#`, as the HTML tokenizer maps it, and where it ends, or `null` when it
/// has no digits.
(String, int)? numericReferenceAt(String text, int start) {
  var cursor = start;
  final isHex =
      cursor < text.length && (text.codeUnitAt(cursor) | 0x20) == 0x78;
  if (isHex) cursor++;
  final digitsStart = cursor;
  var value = 0;
  while (cursor < text.length) {
    final digit = _digitValue(text.codeUnitAt(cursor), isHex);
    if (digit < 0) break;
    // Past the last code point the value only needs to stay out of range.
    if (value <= 0x10FFFF) {
      value =
          value *
              switch (isHex) {
                true => 16,
                false => 10,
              } +
          digit;
    }
    cursor++;
  }
  if (cursor == digitsStart) return null;
  if (cursor < text.length && text.codeUnitAt(cursor) == _semicolon) {
    cursor++;
  }
  return (_codePointText(value), cursor);
}

/// The text the tokenizer gives the code point [value] of a numeric
/// reference: the replacement character for none, a surrogate or past the
/// last code point, and the Windows-1252 character for the C1 controls it
/// stands for.
String _codePointText(int value) {
  final invalid =
      value == 0 || value > 0x10FFFF || (value >= 0xD800 && value <= 0xDFFF);
  if (invalid) return '�';
  if (value >= 0x80 && value <= 0x9F) {
    final mapped = _windows1252[value - 0x80];
    if (mapped != 0) return String.fromCharCode(mapped);
  }
  return String.fromCharCode(value);
}

int _digitValue(int unit, bool isHex) {
  if (unit >= 0x30 && unit <= 0x39) return unit - 0x30;
  if (!isHex) return -1;
  final lower = unit | 0x20;
  if (lower >= 0x61 && lower <= 0x66) return lower - 0x61 + 10;
  return -1;
}

bool _isAlphanumeric(int unit) =>
    (unit >= 0x30 && unit <= 0x39) ||
    (unit >= 0x41 && unit <= 0x5A) ||
    (unit >= 0x61 && unit <= 0x7A);

int _lesser(int a, int b) => switch (a < b) {
  true => a,
  false => b,
};

const int _hash = 0x23;
const int _semicolon = 0x3B;
const int _equals = 0x3D;

/// The longest name of a named reference, `CounterClockwiseContourIntegral`.
const int _longestName = 31;

/// The longest legacy name, as `frac12`.
const int _longestLegacy = 6;

/// What the tokenizer reads a numeric reference to 0x80 to 0x9F as, by
/// its value less 0x80; 0 keeps the control itself.
const List<int> _windows1252 = [
  0x20AC, 0, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, //
  0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0, 0x017D, 0, //
  0, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, //
  0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0, 0x017E, 0x0178, //
];
