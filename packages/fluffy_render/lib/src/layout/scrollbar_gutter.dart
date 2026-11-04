import 'package:fluffy_css/fluffy_css.dart';

/// The room `scrollbar-gutter: stable` keeps for a vertical scrollbar that
/// is never drawn: Chrome with its scrollbars hidden still keeps it, as
/// thick as a classic scrollbar, 15px, or 10px when `scrollbar-width: thin`.
abstract final class ScrollbarGutter {
  static const double _thickness = 15;
  static const double _thin = 10;

  /// The gutter of a box styled [style] at its inline end, inside its
  /// border: none unless it scrolls or clips its block axis.
  static double end(ComputedStyle style) {
    final gutter = style.keywordOf(Prop.scrollbarGutter);
    if (gutter == Kw.auto) return 0;
    // A block axis left visible beside an inline axis that scrolls
    // computes to auto.
    final overflow = switch (style.overflowY) {
      Kw.visible when _scrolls(style.overflowX) => Kw.auto,
      final value => value,
    };
    if (!_scrolls(overflow)) return 0;
    return thickness(style);
  }

  /// The gutter at the inline start, there only for `both-edges`.
  static double start(ComputedStyle style) =>
      switch (style.keywordOf(Prop.scrollbarGutter) == Kw.stableBothEdges) {
        true => end(style),
        false => 0,
      };

  /// The gutter the root keeps across the view: the view scrolls whatever
  /// the root's own overflow, short of `clip`.
  static double ofView(ComputedStyle root) {
    final gutter = root.keywordOf(Prop.scrollbarGutter);
    if (gutter == Kw.auto || root.overflowY == Kw.clip) return 0;
    final edges = switch (gutter == Kw.stableBothEdges) {
      true => 2,
      false => 1,
    };
    return thickness(root) * edges;
  }

  static bool _scrolls(int overflow) =>
      overflow == Kw.auto || overflow == Kw.scroll || overflow == Kw.hidden;

  static double thickness(ComputedStyle style) =>
      switch (style.keywordOf(Prop.scrollbarWidth)) {
        Kw.none => 0,
        Kw.thin => _thin,
        _ => _thickness,
      };
}
