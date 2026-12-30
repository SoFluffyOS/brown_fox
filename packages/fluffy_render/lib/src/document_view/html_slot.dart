import 'package:flutter/widgets.dart';

/// How a widget put in place of an element stands in the page.
enum HtmlSlotPlacement {
  /// Across the whole width of the line the element is on, as tall as the
  /// widget is at that width.
  block,

  /// On a line of text, as wide as the widget wants up to the width of the
  /// page, standing on the baseline of its text if it has one. The `width`
  /// and `max-width` CSS gives the element hold for the widget too.
  inline,
}

/// A widget a host draws in place of an element and everything in it.
@immutable
final class HtmlSlot {
  const HtmlSlot.block(this.child) : placement = HtmlSlotPlacement.block;

  const HtmlSlot.inline(this.child) : placement = HtmlSlotPlacement.inline;

  final Widget child;
  final HtmlSlotPlacement placement;
}
