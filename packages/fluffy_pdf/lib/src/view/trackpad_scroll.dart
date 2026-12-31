import 'package:flutter/widgets.dart';

/// Makes what scrolls a view for a trackpad. It calls [move] to move the
/// pages, and animates with [vsync].
typedef PdfTrackpadScrollBuilder =
    PdfTrackpadScroll Function(
      TickerProvider vsync,
      void Function(Offset delta) move,
    );

/// Scrolls a `PdfView` for two fingers on a trackpad, so that its pages move
/// and glide like the rest of an app.
abstract interface class PdfTrackpadScroll {
  /// The fingers moved. The pages are to go on by about [delta], in logical
  /// pixels.
  void scroll(Offset delta);

  /// The fingers let go, so the pages can glide on. Calls [onRest] when they
  /// come to rest, at once if they don't glide, but not after [stop].
  void release(VoidCallback onRest);

  /// The fingers are back, or something else moves the pages.
  void stop();

  void dispose();
}
