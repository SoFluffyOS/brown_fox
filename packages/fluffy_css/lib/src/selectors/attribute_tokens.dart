/// The whitespace-separated words of an attribute value, as `[name~=word]`
/// reads them, found without splitting the value.
abstract final class AttributeTokens {
  static final RegExp _whitespace = RegExp(r'\s+');

  /// Whether [word] is one of the words of [value] separated by runs of
  /// what `\s` matches, as `value.split(RegExp(r'\s+')).contains(word)`.
  static bool contains(String value, String word) {
    if (word.isEmpty || _hasSpace(word)) {
      return value.split(_whitespace).contains(word);
    }
    var from = 0;
    while (true) {
      final at = value.indexOf(word, from);
      if (at < 0) return false;
      final end = at + word.length;
      final startsWord = at == 0 || isSpace(value.codeUnitAt(at - 1));
      final endsWord = end == value.length || isSpace(value.codeUnitAt(end));
      if (startsWord && endsWord) return true;
      from = at + 1;
    }
  }

  static bool _hasSpace(String text) {
    for (var index = 0; index < text.length; index++) {
      if (isSpace(text.codeUnitAt(index))) return true;
    }
    return false;
  }

  /// Whether [unit] is a character `\s` matches in a Dart regular
  /// expression.
  static bool isSpace(int unit) => switch (unit) {
    0x09 || 0x0A || 0x0B || 0x0C || 0x0D || 0x20 || 0xA0 || 0x1680 => true,
    >= 0x2000 && <= 0x200A => true,
    0x2028 || 0x2029 || 0x202F || 0x205F || 0x3000 || 0xFEFF => true,
    _ => false,
  };
}
