import 'package:fluffy_css/fluffy_css.dart';

/// The Unicode bidirectional formatting characters that stand for an inline
/// element's `unicode-bidi` in the text of its paragraph, so the paragraph's
/// ordering gives its content the embedding, isolation or override the
/// property asks for.
abstract final class BidiControls {
  /// The characters before and after the content of an inline element in
  /// [style], or `null` when its `unicode-bidi` is `normal`.
  static ({String open, String close})? around(ComputedStyle style) {
    final rtl = style.keywordOf(Prop.direction) == Kw.rtl;
    final embed = switch (rtl) {
      true => '\u202B',
      false => '\u202A',
    };
    final override = switch (rtl) {
      true => '\u202E',
      false => '\u202D',
    };
    final isolate = switch (rtl) {
      true => '\u2067',
      false => '\u2066',
    };
    return switch (style.keywordOf(Prop.unicodeBidi)) {
      Kw.embed => (open: embed, close: '\u202C'),
      Kw.bidiOverride => (open: override, close: '\u202C'),
      Kw.isolate => (open: isolate, close: '\u2069'),
      Kw.isolateOverride => (open: '$isolate$override', close: '\u202C\u2069'),
      Kw.plaintext => (open: '\u2068', close: '\u2069'),
      _ => null,
    };
  }
}
