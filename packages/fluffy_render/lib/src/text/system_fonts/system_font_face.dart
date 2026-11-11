import 'package:fluffy_render/src/text/system_fonts/codepoint_coverage.dart';

/// One face of a font installed on the system: a file, the face in it and
/// the family names it answers to.
final class SystemFontFace {
  SystemFontFace({
    required this.path,
    required this.index,
    required this.families,
    required this.coverage,
    this.bold = false,
    this.italic = false,
    double? weight,
  }) : weight =
           weight ??
           switch (bold) {
             true => 700,
             false => 400,
           };

  final String path;

  /// The face in a font collection, 0 for a plain font file.
  final int index;

  /// Every name of the family, the first the one it goes by.
  final List<String> families;
  final CodepointCoverage coverage;

  /// Whether the face is bold or italic rather than the family's upright
  /// regular one.
  final bool bold;
  final bool italic;

  /// The CSS weight of the face: 400 for regular, 700 for bold, unless the
  /// system says otherwise.
  final double weight;

  String get family => families.first;

  /// The family name the text engine knows the face's family by.
  String get engineFamily => engineFamilyOf(family);

  /// The family name the text engine knows [family] by: its name without
  /// spaces, kept apart from the names of a page's own fonts.
  static String engineFamilyOf(String family) => family.replaceAll(' ', '');
}
