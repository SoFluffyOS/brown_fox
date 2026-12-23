import 'dart:ui' as ui;

import 'package:fluffy_svg/engine.dart';

/// Where a document view's pictures come from: those of its `<img>`
/// elements and of the `url()`s in its style sheets.
///
/// Every answer is what is at hand now. Asking for a picture that is not
/// starts loading it, and the listeners are told its address once it is
/// there or has failed, never while they ask. Addresses are as the page
/// writes them.
abstract interface class DocumentImages {
  /// The natural size of the bitmap at [url], once loaded.
  ui.Size? sizeOf(String url);

  /// The bitmap at [url], once loaded.
  ui.Image? bitmapOf(String url);

  /// The SVG picture at [url], once loaded.
  SvgImage? vectorOf(String url);

  /// Whether the picture at [url] could not be had, so the page shows its
  /// `alt` text.
  bool hasFailed(String url);

  /// Calls [listener] with the address of each picture that arrives or
  /// fails.
  void addListener(void Function(String url) listener);

  void removeListener(void Function(String url) listener);
}
