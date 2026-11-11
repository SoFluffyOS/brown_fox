import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

/// Where the marker of a list item sits and how much room it takes. Markers
/// whose shape is drawn, not typeset, are the only ones that can be inside.
abstract final class ListMarker {
  /// The `list-style-type` keyword of [style], or `-1` for a string.
  static int typeOf(ComputedStyle style) =>
      switch (style.kindOf(Prop.listStyleType)) {
        ValueKind.atom => -1,
        _ => style.keywordOf(Prop.listStyleType),
      };

  /// The text of a string `list-style-type`, unquoted, or `null`.
  static String? stringOf(ComputedStyle style, AtomTable atoms) {
    final atom = style.rawAtom(Prop.listStyleType);
    if (atom < 0) return null;
    return unquote(atoms.resolve(atom));
  }

  /// The value of the CSS string [quoted], escapes read.
  static String unquote(String quoted) {
    if (quoted.length < 2) return quoted;
    final body = quoted.substring(1, quoted.length - 1);
    final buffer = StringBuffer();
    for (var index = 0; index < body.length; index++) {
      final char = body[index];
      if (char != r'\' || index + 1 >= body.length) {
        buffer.write(char);
        continue;
      }
      var end = index + 1;
      while (end < body.length && end - index <= 6 && _isHex(body[end])) {
        end++;
      }
      if (end == index + 1) {
        buffer.write(body[end]);
        index = end;
        continue;
      }
      final code = int.parse(body.substring(index + 1, end), radix: 16);
      buffer.writeCharCode(switch (code == 0 || code > 0x10FFFF) {
        true => 0xFFFD,
        false => code,
      });
      final spaceAfter = end < body.length && body[end] == ' ';
      index = switch (spaceAfter) {
        true => end,
        false => end - 1,
      };
    }
    return buffer.toString();
  }

  static bool _isHex(String char) {
    final unit = char.codeUnitAt(0);
    return (unit >= 0x30 && unit <= 0x39) ||
        (unit >= 0x41 && unit <= 0x46) ||
        (unit >= 0x61 && unit <= 0x66);
  }

  /// The address in the `list-style-image` of [style], or `null` for none
  /// or a picture that is not a `url()`.
  static String? imageOf(ComputedStyle style, AtomTable atoms) {
    final atom = style.rawAtom(Prop.listStyleImage);
    if (atom < 0) return null;
    final raw = atoms.resolve(atom).trim();
    if (!raw.toLowerCase().startsWith('url(') || !raw.endsWith(')')) {
      return null;
    }
    var inner = raw.substring(4, raw.length - 1).trim();
    final quoted =
        inner.length >= 2 && (inner.startsWith('"') || inner.startsWith("'"));
    if (quoted) inner = inner.substring(1, inner.length - 1);
    if (inner.isEmpty) return null;
    return inner;
  }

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
    return inside && isSymbol(typeOf(style));
  }

  /// The width an inside marker takes from the start of the first line.
  static double insideAdvance(ComputedStyle style) {
    final fontSize = style.fontSize;
    return switch (isDisclosure(typeOf(style))) {
      true => fontSize * 1.06,
      false => fontSize * 1.375,
    };
  }

  /// The width a disclosure triangle takes before its text, outside.
  static double outsideDisclosureAdvance(ComputedStyle style) =>
      style.fontSize * 1.06;
}
