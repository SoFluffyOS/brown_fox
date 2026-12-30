/// Finds a text in others, whatever spaces and quotes they use.
final class TextSearch {
  TextSearch(String query, {this.matchesCase = false, this.isWholeWord = false})
    : _query = _plain(query.trim(), matchesCase);

  final bool matchesCase;
  final bool isWholeWord;
  final String _query;

  static final RegExp _wordPart = RegExp(r'[\p{L}\p{N}_]', unicode: true);

  /// [text] in a form to compare, with as many units.
  static String _plain(String text, bool matchesCase) {
    final units = [
      for (final unit in text.codeUnits)
        switch (unit) {
          10 || 13 || 0xA0 => 32,
          0x2018 || 0x2019 => 39,
          0x201C || 0x201D => 34,
          0x2010 || 0x2011 || 0xAD => 45,
          _ => unit,
        },
    ];
    final plain = String.fromCharCodes(units);
    if (matchesCase) return plain;
    final lower = plain.toLowerCase();
    if (lower.length == plain.length) return lower;
    // A few letters become two. Those stay as they are.
    return [
      for (final unit in units)
        switch (String.fromCharCode(unit).toLowerCase()) {
          final letter when letter.length == 1 => letter,
          _ => String.fromCharCode(unit),
        },
    ].join();
  }

  /// Where [text] has the query: starts, each followed by its end.
  List<int> matches(String text) {
    if (_query.isEmpty) return const [];
    final plain = _plain(text, matchesCase);
    final found = <int>[];
    for (var at = plain.indexOf(_query); at >= 0;) {
      final end = at + _query.length;
      if (!isWholeWord || _isWord(plain, at, end)) found.addAll([at, end]);
      at = plain.indexOf(_query, end);
    }
    return found;
  }

  static bool _isWord(String text, int start, int end) {
    final hasBefore = start > 0 && _wordPart.hasMatch(text[start - 1]);
    final hasAfter = end < text.length && _wordPart.hasMatch(text[end]);
    return !hasBefore && !hasAfter;
  }
}
