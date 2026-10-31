import 'package:fluffy_css/src/values/value_parser.dart';

/// The keywords `text-indent` takes beside its length, kept as bits of a
/// longhand of their own ([Prop.textIndentMode]).
abstract final class TextIndentMode {
  /// The name of the longhand: pages cannot write it, as Chrome keeps its
  /// own `-internal-` properties from them.
  static const String property = '-internal-text-indent-mode';

  /// Every line but the first is indented instead of the first.
  static const int hanging = 1;

  /// The lines after a forced break are indented as the first is.
  static const int eachLine = 2;

  /// The length and the bits of `text-indent: [value]`, or `null` when it
  /// is not one length with each keyword at most once.
  static (String, int)? split(String value) {
    var bits = 0;
    final kept = <String>[];
    for (final word in ValueParser.tokens(value)) {
      final bit = switch (word.toLowerCase()) {
        'hanging' => hanging,
        'each-line' => eachLine,
        _ => 0,
      };
      if (bit == 0) {
        kept.add(word);
        continue;
      }
      if (bits & bit != 0) return null;
      bits |= bit;
    }
    if (kept.length != 1) return null;
    return (kept.single, bits);
  }

  /// [length] as `text-indent` writes it with the keywords of [bits].
  static String write(String length, int bits) => [
    length,
    if (bits & hanging != 0) 'hanging',
    if (bits & eachLine != 0) 'each-line',
  ].join(' ');
}
