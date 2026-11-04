import 'dart:async';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/session/load_ticket.dart';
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
    required this.ticket,
  });

  final FluffyDocument document;
  final PreviewImages images;
  final String baseUrl;
  final String entryPath;

  /// Addresses of the scripts in `<head>` the parser would stop at.
  final List<String> blockingScripts;

  /// The load the page belongs to: where to scroll and what it is named by.
  final LoadTicket ticket;

  /// Fires when waiting for files has gone on too long.
  Timer? timeout;

  /// Stylesheets of the page parsed somewhere else as they arrived and not
  /// back yet: the page is styled once they are.
  var sheetsParsing = 0;

  /// Drops a page that was replaced or abandoned before it was shown.
  void dispose() {
    timeout?.cancel();
    images.dispose();
    document.dispose();
  }
}
