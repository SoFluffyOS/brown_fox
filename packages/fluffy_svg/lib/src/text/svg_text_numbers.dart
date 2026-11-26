import 'package:fluffy_css/fluffy_css.dart';

/// The sizes and spacings handed to the text engine, kept to numbers it can
/// hold.
///
/// Flutter's text engine keeps laid-out paragraphs in a cache keyed by
/// their styles, and lets the oldest go by looking its key up again. A key
/// holding a number that is no number (`NaN`) never equals itself, so that
/// lookup never ends and the app freezes, a hundred-odd paragraphs after the
/// one that held it. A size of `1e3864` is infinite, and the spacing taken
/// as a share of it is no number. Chrome holds the same values in range: a
/// font size to 10000 pixels, a spacing to its largest layout length.
///
/// A custom `SvgTextStyler` passes the numbers it reads from a computed
/// style through these too.
abstract final class SvgTextNumbers {
  /// The largest font size Chrome sets text in.
  static const double maxFontSize = 10000;

  /// The largest spacing Chrome keeps, its largest layout length.
  static const double maxSpacing = 33554432;

  /// [size] as a font size: no number is 0, and it lies within 0 and
  /// [maxFontSize].
  static double fontSize(double size) => switch (size.isNaN) {
    true => 0,
    false => size.clamp(0, maxFontSize),
  };

  /// [spacing] as letter or word spacing: no number is 0, and it lies within
  /// [maxSpacing] either way.
  static double spacing(double spacing) => switch (spacing.isNaN) {
    true => 0,
    false => spacing.clamp(-maxSpacing, maxSpacing),
  };
}

/// The font size and spacings of a computed style as text is set and placed
/// in them (see [SvgTextNumbers]).
extension SvgTextNumbersOf on ComputedStyle {
  /// The font size, at most Chrome's largest.
  double get textFontSize => SvgTextNumbers.fontSize(fontSize);

  /// The letter spacing, a number within Chrome's range.
  double get textLetterSpacing => SvgTextNumbers.spacing(letterSpacing);

  /// The word spacing, a number within Chrome's range.
  double get textWordSpacing => SvgTextNumbers.spacing(wordSpacing);
}
