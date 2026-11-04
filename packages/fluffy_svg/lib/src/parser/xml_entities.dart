/// The general entities an XML document's DOCTYPE declares, expanded where
/// the document uses them.
abstract final class XmlEntities {
  /// The most characters expansion may add, so entities that nest into each
  /// other cannot grow a small file without end.
  static const int maxGrowth = 4 * 1024 * 1024;

  static final RegExp _declaration = RegExp(
    r'''<!ENTITY\s+([A-Za-z_:][\w.:-]*)\s+(?:"([^"]*)"|'([^']*)')\s*>''',
  );
  static final RegExp _reference = RegExp(r'&([A-Za-z_:][\w.:-]*);');

  /// [text] with the entities its internal DTD subset declares replaced by
  /// their values, or [text] itself when it declares none.
  static String expand(String text) {
    final doctype = text.indexOf('<!DOCTYPE');
    if (doctype < 0) return text;
    final firstElement = RegExp(r'<[A-Za-z_]').firstMatch(text)?.start ?? -1;
    if (firstElement >= 0 && firstElement < doctype) return text;
    final open = text.indexOf('[', doctype);
    final close = text.indexOf(']>', doctype);
    if (open < 0 || close < 0 || open > close) return text;
    final subset = text.substring(open + 1, close);
    final values = <String, String>{
      for (final match in _declaration.allMatches(subset))
        match.group(1) ?? '': match.group(2) ?? match.group(3) ?? '',
    };
    if (values.isEmpty) return text;
    var budget = maxGrowth;
    String replace(String input, int depth) => input.replaceAllMapped(
      _reference,
      (match) {
        final whole = match.group(0) ?? '';
        final value = values[match.group(1)];
        if (value == null || depth > 16 || budget <= 0) return whole;
        final expanded = replace(value, depth + 1);
        budget -= expanded.length;
        if (budget < 0) return '';
        return expanded;
      },
    );
    final body = text.substring(close + 2);
    return '${text.substring(0, close + 2)}${replace(body, 0)}';
  }
}
