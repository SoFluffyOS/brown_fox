/// The number and unit of a length as SVG attributes write it, such as
/// `12.5px` or ` 50% `: what `^\s*(number)\s*([a-zA-Z%]*)\s*$` takes,
/// with a number as CSS writes it (a sign, digits with a point, an
/// exponent); `null` when [raw] is not one. Read by hand: a regular
/// expression costs a match object and its groups for each attribute.
({String number, String unit})? svgLengthParts(String raw) {
  final length = raw.length;
  var index = 0;
  while (index < length && isSvgSpace(raw.codeUnitAt(index))) {
    index++;
  }
  final numberStart = index;
  if (index < length && _isSign(raw.codeUnitAt(index))) index++;
  final integerStart = index;
  while (index < length && _isDigit(raw.codeUnitAt(index))) {
    index++;
  }
  final integerDigits = index - integerStart;
  var fractionDigits = 0;
  if (index < length && raw.codeUnitAt(index) == 0x2E) {
    final point = index;
    index++;
    while (index < length && _isDigit(raw.codeUnitAt(index))) {
      index++;
      fractionDigits++;
    }
    // A point after no digit needs digits after it.
    if (integerDigits == 0 && fractionDigits == 0) index = point;
  }
  if (integerDigits == 0 && fractionDigits == 0) return null;
  // An exponent needs a digit; without one the letter starts the unit.
  if (index < length && (raw.codeUnitAt(index) | 0x20) == 0x65) {
    var at = index + 1;
    if (at < length && _isSign(raw.codeUnitAt(at))) at++;
    if (at < length && _isDigit(raw.codeUnitAt(at))) {
      while (at < length && _isDigit(raw.codeUnitAt(at))) {
        at++;
      }
      index = at;
    }
  }
  final numberEnd = index;
  while (index < length && isSvgSpace(raw.codeUnitAt(index))) {
    index++;
  }
  final unitStart = index;
  while (index < length && _isUnitLetter(raw.codeUnitAt(index))) {
    index++;
  }
  final unitEnd = index;
  while (index < length) {
    if (!isSvgSpace(raw.codeUnitAt(index))) return null;
    index++;
  }
  return (
    number: raw.substring(numberStart, numberEnd),
    unit: raw.substring(unitStart, unitEnd),
  );
}

/// Whether [unit] is a space as `\s` in a regular expression takes one:
/// ASCII's, and Unicode's spaces and line breaks.
bool isSvgSpace(int unit) {
  if (unit <= 0x20) return unit == 0x20 || (unit >= 0x09 && unit <= 0x0D);
  if (unit < 0xA0) return false;
  return unit == 0xA0 ||
      unit == 0x1680 ||
      (unit >= 0x2000 && unit <= 0x200A) ||
      unit == 0x2028 ||
      unit == 0x2029 ||
      unit == 0x202F ||
      unit == 0x205F ||
      unit == 0x3000 ||
      unit == 0xFEFF;
}

bool _isSign(int unit) => unit == 0x2B || unit == 0x2D;

bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

bool _isUnitLetter(int unit) =>
    unit == 0x25 || ((unit | 0x20) >= 0x61 && (unit | 0x20) <= 0x7A);

/// [raw] trimmed and split at each run of spaces and commas, as
/// `raw.trim().split(RegExp(r'[\s,]+'))` splits it, without the match the
/// expression makes for each separator: a `viewBox`, a list of points.
List<String> svgListParts(String raw) {
  final text = raw.trim();
  final parts = <String>[];
  var start = 0;
  var index = 0;
  while (index < text.length) {
    final unit = text.codeUnitAt(index);
    if (unit != 0x2C && !isSvgSpace(unit)) {
      index++;
      continue;
    }
    parts.add(text.substring(start, index));
    while (index < text.length &&
        (text.codeUnitAt(index) == 0x2C ||
            isSvgSpace(text.codeUnitAt(index)))) {
      index++;
    }
    start = index;
  }
  parts.add(text.substring(start));
  return parts;
}
