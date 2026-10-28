import 'package:fluffy_css/fluffy_css.dart';

/// How the preserved white space of `white-space: pre`, `pre-wrap` and
/// `break-spaces` text is written in a paragraph, and how many code units a
/// character of the text takes there.
///
/// A space of `break-spaces` text never hangs and a line may break after
/// each one, even inside a run of them. The text engine hangs a space
/// whatever follows it and breaks only after a run, so each such space is a
/// no-break space, which takes room, followed by a zero-width space, which
/// lets the line break.
abstract final class PreservedSpace {
  /// What stands for one space of `break-spaces` text.
  static const String breakable = ' ​';

  /// What stands for one space of text in [whiteSpace], given the [plain]
  /// space or no-break one a paragraph uses.
  static String spaceFor(int whiteSpace, String plain) => switch (whiteSpace) {
    Kw.breakSpaces => breakable,
    _ => plain,
  };

  /// The code units the paragraph spends on the preserved character
  /// [unit] of text in [whiteSpace]: a tab is the room of one, or of a space and
  /// a zero-width space in `break-spaces` text, and a carriage return is
  /// dropped.
  static int unitsOf(int whiteSpace, int unit) => switch ((unit, whiteSpace)) {
    (0x0D, _) => 0,
    (0x20 || 0x09, Kw.breakSpaces) => 2,
    _ => 1,
  };
}
