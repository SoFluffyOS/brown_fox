import 'package:fluffy_css/fluffy_css.dart';

/// The `align-content` of a block container: where its content stands in
/// the room a set height leaves, as Chrome aligns it.
abstract final class BlockContentAlignment {
  /// Whether [style] aligns the content of its block: any `align-content`
  /// but `normal`, which also gives the block a formatting context of its
  /// own.
  static bool aligns(ComputedStyle style) =>
      style.keywordOf(Prop.alignContent) != Kw.normal;

  /// How far down the content of a block styled [style] moves in [room]:
  /// `center` and the spacings, which fall back to it with one subject,
  /// put it in the middle; `end` at the bottom; the others leave it at the
  /// top. Content that overflows stays at the top, as `safe` keeps it.
  static double drop(ComputedStyle style, double room) {
    if (room <= 0) return 0;
    return switch (style.keywordOf(Prop.alignContent)) {
      Kw.center || Kw.spaceAround || Kw.spaceEvenly => room / 2,
      Kw.end || Kw.flexEnd => room,
      _ => 0,
    };
  }
}
