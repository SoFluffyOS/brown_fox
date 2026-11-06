import 'package:fluffy_css/fluffy_css.dart';

/// The text a `text-transform` keyword shows, for a control's value or
/// label, which is one text of its own.
abstract final class TextTransform {
  /// [text] as [transform] (`Kw.uppercase`, `Kw.lowercase`,
  /// `Kw.capitalize`) shows it; any other keyword leaves it as it is.
  static String apply(String text, int transform) {
    switch (transform) {
      case Kw.uppercase:
        return text.toUpperCase();
      case Kw.lowercase:
        return text.toLowerCase();
      case Kw.capitalize:
        final out = StringBuffer();
        var startsWord = true;
        for (var index = 0; index < text.length; index++) {
          final char = text[index];
          final isWordChar = char.trim().isNotEmpty;
          out.write(switch (startsWord && isWordChar) {
            true => char.toUpperCase(),
            false => char,
          });
          startsWord = !isWordChar;
        }
        return out.toString();
    }
    return text;
  }
}
