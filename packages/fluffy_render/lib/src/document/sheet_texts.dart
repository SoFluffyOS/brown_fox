/// What a document made of each stylesheet text the last time it read it:
/// whether it imports others, and the text the cascade parses, with its
/// `url()`s made relative to the page and its media conditions around it.
///
/// Every change to a page's sheets reads all of them again, as a sheet that
/// arrives, one a script adds or a rule it inserts does; while a page
/// loads, that happens again and again. Scanning megabytes of CSS and
/// rewriting its `url()`s each time held the main isolate longer than
/// parsing it, and a rewritten copy is a new string the sheet cache has to
/// hash and compare again. A text read as before gets the same copy back.
final class SheetTexts {
  /// [keep] gives the copy of a text kept elsewhere, so that a text read
  /// again is held once: the parsed sheets of the process keep theirs.
  SheetTexts({String Function(String text) keep = _asItIs}) : _keep = keep;

  final String Function(String text) _keep;

  static String _asItIs(String text) => text;

  /// Entries kept at most; a page with more sheets than this reads the rest
  /// as before.
  static const maxEntries = 512;

  final Map<(String?, String, int), _SheetText> _texts = {};

  /// How many reads found the text they had made before, for tests.
  int hits = 0;

  /// Whether [css] has an `@import` rule. A text read for the first time
  /// is scanned once, and [prepared] keeps the answer with what it makes.
  bool importsOthers(String css, String? source, List<String> medias) {
    if (_known(css, source, medias) case final known?) {
      return known.importsOthers;
    }
    final imports = hasImport(css);
    _scanned = (css, imports);
    return imports;
  }

  /// The last text [importsOthers] scanned and its answer.
  (String, bool)? _scanned;

  /// The text [build] makes of [css] read from [source] under [medias],
  /// made once while the same text is read from the same place.
  String prepared(
    String css,
    String? source,
    List<String> medias,
    String Function() build,
  ) {
    if (_known(css, source, medias) case final known?) {
      hits++;
      return known.prepared;
    }
    final imports = switch (_scanned) {
      (final scanned, final answer) when identical(scanned, css) => answer,
      _ => hasImport(css),
    };
    _scanned = null;
    final made = build();
    final prepared = _keep(made);
    final text = switch (identical(made, css)) {
      true => prepared,
      false => css,
    };
    if (_texts.length >= maxEntries) _texts.clear();
    _texts[_keyOf(css, source, medias)] = _SheetText(text, imports, prepared);
    return prepared;
  }

  void clear() => _texts.clear();

  /// The texts held, read and prepared, for tests.
  Iterable<String> get held sync* {
    for (final entry in _texts.values) {
      yield entry.text;
      yield entry.prepared;
    }
  }

  /// Whether [css] holds `@import`, as `css.contains('@import')` answers,
  /// looking at whole words only where an `@` is: the generic search tried
  /// the pattern at every place in megabytes of github.com's sheets, 12 ms
  /// of its first frame.
  static bool hasImport(String css) {
    const at = 0x40;
    final last = css.length - '@import'.length;
    for (var index = 0; index <= last; index++) {
      if (css.codeUnitAt(index) != at) continue;
      if (css.startsWith('@import', index)) return true;
    }
    return false;
  }

  _SheetText? _known(String css, String? source, List<String> medias) {
    final known = _texts[_keyOf(css, source, medias)];
    if (known == null) return null;
    final same = identical(known.text, css) || known.text == css;
    if (!same) return null;
    return known;
  }

  static (String?, String, int) _keyOf(
    String css,
    String? source,
    List<String> medias,
  ) => (source, medias.join('\u0000'), css.hashCode);
}

final class _SheetText {
  const _SheetText(this.text, this.importsOthers, this.prepared);

  final String text;
  final bool importsOthers;
  final String prepared;
}
