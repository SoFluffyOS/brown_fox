import 'dart:async';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/session/load_trace.dart';
import 'package:lumide_html_preview/src/session/preview_images.dart';

/// A page that is parsed and has asked for its files but is not shown yet:
/// the page on screen stays until the stylesheets and head scripts of this
/// one are in, as in a browser, so the first paint is styled.
final class StagedPage {
  StagedPage({
    required this.document,
    required this.images,
    required this.baseUrl,
    required this.entryPath,
    required this.blockingScripts,
    required this.trace,
    required this.clock,
    required this.parsedAt,
    this.resetScroll = false,
    this.scroll,
    this.key,
    this.leavingIdle = false,
  });

  /// What the host names the page by, handed back with it when it is frozen.
  final Object? key;

  /// Whether the page on screen had nothing on its way when this one was
  /// asked for, so it can be frozen when this one replaces it.
  final bool leavingIdle;

  final FluffyDocument document;
  final PreviewImages images;
  final String baseUrl;
  final String entryPath;

  /// Addresses of the scripts in `<head>` the parser would stop at.
  final List<String> blockingScripts;
  final LoadTrace trace;

  /// Runs from the call to `reload`.
  final Stopwatch clock;

  /// When the parse and scan ended, on [clock].
  final Duration parsedAt;
  final bool resetScroll;

  /// Where to scroll to once the page is tall enough, for a page the host
  /// restores from history.
  final double? scroll;

  /// Fires when waiting for files has gone on too long.
  Timer? timeout;

  /// Stylesheets of the page parsed on an isolate of their own as they
  /// arrived and not back yet: the page is styled once they are.
  var sheetsParsing = 0;

  /// Drops a page that was replaced or abandoned before it was shown.
  void dispose() {
    timeout?.cancel();
    images.dispose();
    document.dispose();
  }
}
