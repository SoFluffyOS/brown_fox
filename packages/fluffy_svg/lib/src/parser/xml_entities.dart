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

  /// Where the DOCTYPE of [text] starts, or -1 when the prolog before its
  /// first element has none: only the prolog is read, not the whole
  /// document, which may be large.
  static int _doctypeOf(String text) {
    var index = 0;
    final length = text.length;
    while (index < length) {
      final open = text.indexOf('<', index);
      if (open < 0 || open + 1 >= length) return -1;
      final next = text.codeUnitAt(open + 1);
      final isName =
          (next >= 0x41 && next <= 0x5A) ||
          (next >= 0x61 && next <= 0x7A) ||
          next == 0x5F;
      if (isName) return -1;
      if (text.startsWith('<!DOCTYPE', open)) return open;
      final end = switch (text.startsWith('<!--', open)) {
        true => text.indexOf('-->', open + 4),
        false => text.indexOf('>', open + 1),
      };
      if (end < 0) return -1;
      index = end + 1;
    }
    return -1;
  }

  /// [text] with the entities its internal DTD subset declares replaced by
  /// their values, or [text] itself when it declares none.
  static String expand(String text) {
    final doctype = _doctypeOf(text);
    if (doctype < 0) return text;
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
