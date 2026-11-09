/// What fontconfig answered, as the text of its commands: the installed
/// faces with the characters they have, the fallback order per language and
/// the font each pattern matched. Read once, live or from a recording.
final class FontconfigSnapshot {
  FontconfigSnapshot({
    required this.faces,
    Map<String, String>? sorts,
    Map<String, String>? matches,
  }) : sorts = sorts ?? {},
       matches = matches ?? {};

  /// What `fc-list` printed with [listArguments].
  final String faces;

  /// What `fc-match -s` printed with [sortArguments], by language.
  final Map<String, String> sorts;

  /// What `fc-match` printed with [matchArguments], by pattern.
  final Map<String, String> matches;

  static const String _fileFormat = r'%{file}\t%{index}\n';

  /// The `fc-list` arguments that list every scalable face.
  static const List<String> listArguments = [
    '--format',
    r'%{file}\t%{index}\t%{family}\t%{weight}\t%{slant}\t%{charset}\n',
    ':scalable=true',
  ];

  /// The `fc-match` arguments for the fonts in the order fontconfig sorts
  /// them for text in [lang], the list Chrome walks for a character.
  static List<String> sortArguments(String lang) => [
    '-s',
    '--format',
    _fileFormat,
    ':lang=$lang:scalable=true',
  ];

  /// The `fc-match` arguments for the font fontconfig matches [pattern] to.
  static List<String> matchArguments(String pattern) => [
    '--format',
    _fileFormat,
    pattern,
  ];

  /// The `fc-match` pattern of the family [name] alone, its lower-case
  /// letters, with the characters fontconfig's pattern syntax reads
  /// escaped: what fontconfig would give Chrome for a font a page names.
  static String namePattern(String name) {
    final out = StringBuffer();
    for (final unit in name.trim().toLowerCase().codeUnits) {
      switch (unit) {
        case 0x5C || 0x2D || 0x3A || 0x2C:
          out.writeCharCode(0x5C);
      }
      out.writeCharCode(unit);
    }
    return out.toString();
  }

  /// Adds what [other] knows.
  void addAll(FontconfigSnapshot other) {
    sorts.addAll(other.sorts);
    matches.addAll(other.matches);
  }

  static const String _facesHeader = '@@faces';
  static const String _sortHeader = '@@sort ';
  static const String _matchHeader = '@@match ';

  /// The snapshot as text, for recording.
  String toText() {
    final out = StringBuffer()
      ..writeln(_facesHeader)
      ..write(faces);
    for (final MapEntry(:key, :value) in sorts.entries) {
      out
        ..writeln('$_sortHeader$key')
        ..write(value);
    }
    for (final MapEntry(:key, :value) in matches.entries) {
      out
        ..writeln('$_matchHeader$key')
        ..write(value);
    }
    return out.toString();
  }

  /// Reads a snapshot written by [toText].
  static FontconfigSnapshot parse(String text) {
    final faces = StringBuffer();
    final sorts = <String, String>{};
    final matches = <String, String>{};
    StringBuffer? section;
    void close(String? header, StringBuffer? body) {
      if (header == null || body == null) return;
      if (header.startsWith(_sortHeader)) {
        sorts[header.substring(_sortHeader.length)] = body.toString();
        return;
      }
      if (header.startsWith(_matchHeader)) {
        matches[header.substring(_matchHeader.length)] = body.toString();
      }
    }

    String? header;
    for (final line in text.split('\n')) {
      if (line.startsWith('@@')) {
        close(header, section);
        header = line;
        section = switch (line == _facesHeader) {
          true => faces,
          false => StringBuffer(),
        };
        continue;
      }
      if (line.isEmpty) continue;
      section?.writeln(line);
    }
    close(header, section);
    return FontconfigSnapshot(
      faces: faces.toString(),
      sorts: sorts,
      matches: matches,
    );
  }
}
