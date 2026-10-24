import 'package:fluffy_css/fluffy_css.dart';

/// Where the marker of a list item sits and how much room it takes. Markers
/// whose shape is drawn, not typeset, are the only ones that can be inside.
abstract final class ListMarker {
  /// Whether a marker of [type] is a drawn symbol.
  static bool isSymbol(int type) => switch (type) {
    Kw.disc || Kw.circle || Kw.square => true,
    Kw.disclosureOpen || Kw.disclosureClosed => true,
    _ => false,
  };

  static bool isDisclosure(int type) =>
      type == Kw.disclosureOpen || type == Kw.disclosureClosed;

  /// Whether [style]'s marker is drawn inside the first line.
  static bool isInside(ComputedStyle style) {
    final inside = style.keywordOf(Prop.listStylePosition) == Kw.inside;
    return inside && isSymbol(style.keywordOf(Prop.listStyleType));
  }

  /// The width an inside marker takes from the start of the first line.
  static double insideAdvance(ComputedStyle style) {
    final fontSize = style.fontSize;
    return switch (isDisclosure(style.keywordOf(Prop.listStyleType))) {
      true => fontSize * 1.06,
      false => fontSize * 1.375,
    };
  }

  /// The width a disclosure triangle takes before its text, outside.
  static double outsideDisclosureAdvance(ComputedStyle style) =>
      style.fontSize * 1.06;
}
