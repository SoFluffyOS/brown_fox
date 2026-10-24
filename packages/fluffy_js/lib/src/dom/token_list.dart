/// Whether [unit] is ASCII whitespace as the DOM defines it.
bool _isSpace(int unit) =>
    unit == 0x20 ||
    unit == 0x09 ||
    unit == 0x0A ||
    unit == 0x0C ||
    unit == 0x0D;

/// The space-separated tokens of [text], in order and without empty ones.
List<String> splitTokens(String text) {
  final tokens = <String>[];
  final length = text.length;
  var index = 0;
  while (index < length) {
    while (index < length && _isSpace(text.codeUnitAt(index))) {
      index++;
    }
    final start = index;
    while (index < length && !_isSpace(text.codeUnitAt(index))) {
      index++;
    }
    if (index > start) tokens.add(text.substring(start, index));
  }
  return tokens;
}

/// Whether [text] holds [token] as a whole token, without building a list.
bool hasToken(String text, String token) {
  final length = text.length;
  final width = token.length;
  if (width == 0) return false;
  var from = text.indexOf(token);
  while (from >= 0) {
    final end = from + width;
    final startsToken = from == 0 || _isSpace(text.codeUnitAt(from - 1));
    final endsToken = end == length || _isSpace(text.codeUnitAt(end));
    if (startsToken && endsToken) return true;
    from = text.indexOf(token, from + 1);
  }
  return false;
}
