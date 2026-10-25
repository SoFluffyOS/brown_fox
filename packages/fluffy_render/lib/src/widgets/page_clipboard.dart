import 'package:flutter/services.dart';

/// Where the page's copies go.
abstract interface class PageClipboard {
  /// Whether [write] keeps an HTML version, so the page builds one only
  /// when it is used.
  bool get acceptsHtml;

  /// Puts [text], and [html] alongside it when given, on the clipboard.
  Future<void> write(String text, {String? html});
}

/// Flutter's [Clipboard]. Its `Clipboard.setData` channel carries only
/// `text/plain` on Linux, macOS and Windows, so the HTML is left out there;
/// a host with a native clipboard that takes `text/html` gives [HtmlView]
/// its own [PageClipboard].
final class PlainTextClipboard implements PageClipboard {
  const PlainTextClipboard();

  @override
  bool get acceptsHtml => false;

  @override
  Future<void> write(String text, {String? html}) =>
      Clipboard.setData(ClipboardData(text: text));
}
