import 'package:fluffy_svg/engine.dart';
import 'package:flutter/services.dart';

/// Loads the file of a picture at [uri], a bitmap or an SVG; `null` when it
/// cannot be had or should not be shown, and the page shows its `alt` text.
///
/// Pictures are kept by the loader and their address: give a top-level or
/// static function, so views share what they loaded.
typedef HtmlImageLoader = Future<Uint8List?> Function(Uri uri);

/// Loads `http` and `https` addresses, and `asset:images/cat.png` from the
/// app's assets. Files on disk are left out, as a page from elsewhere
/// should not read them.
Future<Uint8List?> loadHtmlImage(Uri uri) async {
  switch (uri.scheme.toLowerCase()) {
    case 'http' || 'https':
      return fetchAbsoluteResource('$uri', const {});
    case 'asset':
      final data = await rootBundle.load(Uri.decodeComponent(uri.path));
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
  return null;
}
