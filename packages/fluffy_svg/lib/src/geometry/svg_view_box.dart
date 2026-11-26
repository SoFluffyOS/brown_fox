import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_svg/src/geometry/svg_length_parts.dart';

/// The width and height of an `<svg>`'s `viewBox`, or `null` when it has none
/// or an empty one. Attribute names are lower-cased by the HTML parser.
(double, double)? svgViewBox(DocumentArena arena, int svg) {
  final raw = arena.attribute(svg, arena.atoms.intern('viewbox'));
  if (raw == null) return null;
  final parts = svgListParts(raw).map(double.tryParse).toList();
  if (parts.length != 4) return null;
  final width = parts[2];
  final height = parts[3];
  if (width == null || height == null || width <= 0 || height <= 0) return null;
  return (width, height);
}
