import 'package:fluffy_css/fluffy_css.dart';

/// Which glyphs of vertical text stand upright rather than lie turned with
/// the line, as `text-orientation` and the Unicode vertical orientation of
/// each character (UAX #50) say, and how far each upright glyph advances
/// down the line.
abstract final class UprightText {
  /// Whether text in [style] is set in vertical lines whose glyphs may
  /// stand upright: `vertical-rl` and `vertical-lr`, unless
  /// `text-orientation: sideways` lays every glyph on its side.
  static bool inStyle(ComputedStyle style) {
    final mode = style.writingMode;
    final vertical = mode == Kw.verticalRl || mode == Kw.verticalLr;
    if (!vertical) return false;
    return style.keywordOf(Prop.textOrientation) != Kw.sideways;
  }

  /// Whether text in [style] sets every glyph upright.
  static bool allUpright(ComputedStyle style) =>
      style.keywordOf(Prop.textOrientation) == Kw.upright;

  /// Whether the code point [codePoint] stands upright under
  /// `text-orientation: mixed`: CJK ideographs, kana, Hangul, their
  /// punctuation and full-width forms, and the symbols UAX #50 sets upright.
  static bool uprightByDefault(int codePoint) {
    if (codePoint < 0xA7) return false;
    if (codePoint < 0x1100) {
      return switch (codePoint) {
        0xA7 || 0xA9 || 0xAE || 0xB1 || 0xBC || 0xBD || 0xBE => true,
        0xD7 || 0xF7 => true,
        _ => false,
      };
    }
    if (codePoint <= 0x11FF) return true;
    if (codePoint < 0x2016) return false;
    if (codePoint < 0x2E80) return _symbol(codePoint);
    if (codePoint <= 0xA4CF) return true;
    if (codePoint >= 0xA960 && codePoint <= 0xA97F) return true;
    if (codePoint >= 0xAC00 && codePoint <= 0xD7FF) return true;
    if (codePoint >= 0xE000 && codePoint <= 0xFAFF) return true;
    if (codePoint >= 0xFE10 && codePoint <= 0xFE1F) return true;
    if (codePoint >= 0xFE30 && codePoint <= 0xFE4F) return true;
    if (codePoint >= 0xFE50 && codePoint <= 0xFE6F) return true;
    if (codePoint >= 0xFF01 && codePoint <= 0xFF60) return true;
    if (codePoint >= 0xFFE0 && codePoint <= 0xFFE7) return true;
    if (codePoint >= 0x1F000 && codePoint <= 0x1FAFF) return true;
    return codePoint >= 0x20000 && codePoint <= 0x3FFFD;
  }

  static bool _symbol(int codePoint) => switch (codePoint) {
    0x2016 || 0x2020 || 0x2021 || 0x2030 || 0x2031 || 0x203B || 0x203C => true,
    0x2042 || 0x2047 || 0x2048 || 0x2049 || 0x2051 => true,
    >= 0x2100 && <= 0x2189 => true,
    >= 0x2460 && <= 0x24FF => true,
    >= 0x25A0 && <= 0x2767 => true,
    >= 0x2776 && <= 0x2793 => true,
    >= 0x2B50 && <= 0x2B59 => true,
    _ => false,
  };

  /// Whether the upright glyph of [codePoint] fills a square em, as CJK
  /// glyphs do, and so advances one em down the line in any font that has
  /// it.
  static bool fillsEm(int codePoint) =>
      codePoint >= 0x1100 && uprightByDefault(codePoint) && !_narrow(codePoint);

  /// Whether [codePoint] is a Hangul syllable, which a font may advance
  /// less than an em across the line, though an em down it.
  static bool isHangulSyllable(int codePoint) =>
      codePoint >= 0xAC00 && codePoint <= 0xD7A3;

  /// Upright characters of no CJK width, which advance as their font's
  /// vertical metrics say.
  static bool _narrow(int codePoint) =>
      (codePoint >= 0x2016 && codePoint < 0x2E80) ||
      (codePoint >= 0x1F000 && codePoint <= 0x1FAFF);

  /// Whether [codePoint] takes no room of its own, so it is never set as an
  /// upright glyph: line breaks, joiners and the like.
  static bool invisible(int codePoint) => switch (codePoint) {
    0x0A || 0x0D || 0x09 || 0xAD || 0x200B || 0x200C || 0x200D => true,
    0x2060 || 0xFEFF || 0xFFFC => true,
    _ => false,
  };
}
