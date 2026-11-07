import 'package:fluffy_render/src/text/script_runs/unicode_script_data.dart';

/// The scripts of characters as Chrome reads them from ICU, numbered as ICU
/// numbers them: a character's own script, its script extensions, its
/// paired bracket and the script its Unicode block suggests.
abstract final class UnicodeScripts {
  static const int common = 0;
  static const int inherited = 1;
  static const int arabic = 2;
  static const int armenian = 3;
  static const int bopomofo = 5;
  static const int coptic = 7;
  static const int devanagari = 10;
  static const int georgian = 12;
  static const int gothic = 13;
  static const int greek = 14;
  static const int han = 17;
  static const int hiragana = 20;
  static const int kannada = 21;
  static const int katakana = 22;
  static const int latin = 25;
  static const int thai = 38;
  static const int katakanaOrHiragana = 54;

  /// The script of [codePoint], Common for one none claims.
  static int scriptOf(int codePoint) {
    final at = _find(scriptRanges, codePoint);
    return switch (at) {
      < 0 => common,
      _ => scriptRanges[at + 2],
    };
  }

  /// The scripts Chrome takes [codePoint] to be of, its preferred one
  /// first, as its script run iterator asks: kana are one script, and a
  /// character of Common with extensions is of those.
  static List<int> scriptsOf(int codePoint) {
    final primary = switch (scriptOf(codePoint)) {
      katakana || katakanaOrHiragana => hiragana,
      final script => script,
    };
    if (primary == hiragana) return const [hiragana];
    final at = _find(extensionRanges, codePoint);
    if (at < 0) return _single[primary] ??= List.unmodifiable([primary]);
    final scripts = [...extensionSets[extensionRanges[at + 2]]];
    if (scripts.first == primary) return scripts;
    if (primary != common && primary != inherited) {
      final index = scripts.indexOf(primary);
      if (index < 0) {
        scripts.add(primary);
        _swap(scripts, 0, scripts.length - 1);
        return scripts;
      }
      _swap(scripts, 0, index);
      return scripts;
    }
    if (primary == common) {
      if (scripts.length == 1) return [common, ...scripts];
      for (var index = 1; index < scripts.length; index++) {
        if (scripts[0] == latin || scripts[index] < scripts[0]) {
          _swap(scripts, 0, index);
        }
      }
      return scripts;
    }
    scripts
      ..add(scripts[0])
      ..[0] = inherited;
    for (var index = 2; index < scripts.length; index++) {
      if (scripts[1] == latin || scripts[index] < scripts[1]) {
        _swap(scripts, 1, index);
      }
    }
    return scripts;
  }

  static final Map<int, List<int>> _single = {};

  /// Whether the script of [codePoint] is Common or Inherited.
  static bool isCommonOrInherited(int codePoint) {
    final script = scriptOf(codePoint);
    return script == common || script == inherited;
  }

  /// Whether [codePoint] has a script, or one its block suggests, as Chrome
  /// picks the character to find a fallback font for.
  static bool hasLikelyScript(int codePoint) {
    final script = switch (scriptOf(codePoint)) {
      common || inherited => _blockScript(codePoint),
      final own => own,
    };
    return script != common && script != inherited;
  }

  /// The script Chrome takes the Unicode block of [codePoint] to suggest.
  static int _blockScript(int codePoint) => switch (codePoint) {
    >= 0x3000 && < 0x3040 => han,
    >= 0x3040 && < 0x3100 => katakanaOrHiragana,
    >= 0x0600 && < 0x0700 => arabic,
    >= 0x0E00 && < 0x0E80 => thai,
    >= 0x0370 && < 0x0400 => greek,
    >= 0x0900 && < 0x0980 => devanagari,
    >= 0x0530 && < 0x0590 => armenian,
    >= 0x10A0 && < 0x1100 => georgian,
    >= 0x0C80 && < 0x0D00 => kannada,
    >= 0x10330 && < 0x10350 => gothic,
    _ => common,
  };

  /// 1 when [codePoint] is an opening paired bracket, 2 for a closing one,
  /// else 0.
  static int bracketTypeOf(int codePoint) => _brackets[codePoint]?.$2 ?? 0;

  /// The bracket [codePoint] pairs with, or 0.
  static int pairOf(int codePoint) => _brackets[codePoint]?.$1 ?? 0;

  static final Map<int, (int, int)> _brackets = {
    for (var index = 0; index < pairedBrackets.length; index += 3)
      pairedBrackets[index]: (
        pairedBrackets[index + 1],
        pairedBrackets[index + 2],
      ),
  };

  /// Whether the opening bracket [codePoint] is wide, fullwidth or
  /// halfwidth.
  static bool isWideOpening(int codePoint) => _wide.contains(codePoint);

  static final Set<int> _wide = {...wideOpenBrackets};

  /// The scripts of U+300C LEFT CORNER BRACKET, which Chrome gives a wide
  /// opening bracket of Common.
  static List<int> get hanScripts => scriptsOf(0x300C);

  static void _swap(List<int> list, int a, int b) {
    final kept = list[a];
    list[a] = list[b];
    list[b] = kept;
  }

  /// The index in [ranges], three numbers a range, of the range that holds
  /// [codePoint], or -1.
  static int _find(List<int> ranges, int codePoint) {
    var low = 0;
    var high = ranges.length ~/ 3 - 1;
    while (low <= high) {
      final middle = (low + high) >> 1;
      final at = middle * 3;
      if (codePoint < ranges[at]) {
        high = middle - 1;
        continue;
      }
      if (codePoint > ranges[at + 1]) {
        low = middle + 1;
        continue;
      }
      return at;
    }
    return -1;
  }
}
