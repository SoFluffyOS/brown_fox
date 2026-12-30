import 'package:fluffy_pdf/src/graphics/path_buffer.dart';

/// The outlines of a font file.
abstract interface class FontProgram {
  /// How many glyphs there are. Glyph 0 stands for a missing one.
  int get glyphCount;

  /// Adds the outline of [glyph] to [path], one unit to the em and y up.
  void outline(int glyph, PathBuffer path);

  /// The width the font file gives [glyph], in thousandths of an em, or null
  /// if it gives none.
  double? advance(int glyph);

  /// The glyph called [name], or 0.
  int glyphNamed(String name);
}
