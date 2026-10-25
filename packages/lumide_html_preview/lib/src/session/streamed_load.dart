import 'dart:async';
import 'dart:typed_data';

import 'package:fluffy_html/fluffy_html.dart';
import 'package:lumide_html_preview/src/session/staged_page.dart';

/// A page loading while its body downloads: the bytes so far, the parse on
/// the worker once the page is large or slow enough to be worth it, the
/// chunks that came back before the page could be staged, and the staged
/// page they are added to.
final class StreamedLoad {
  StreamedLoad({
    required this.generation,
    required this.clock,
    required this.decoder,
    required this.decodeWhole,
    required this.resetScroll,
    required this.leavingIdle,
    this.scroll,
    this.key,
  });

  /// The session's reload generation this load belongs to.
  final int generation;

  /// Runs from the call that started the load.
  final Stopwatch clock;
  final HtmlChunkDecoderFactory decoder;

  /// Decodes the whole body, for a page small or quick enough to be loaded
  /// in one piece, or one the worker could not parse.
  final HtmlDecoder decodeWhole;
  final bool resetScroll;
  final bool leavingIdle;
  final double? scroll;
  final Object? key;

  /// The body as it arrived, kept until the parse is complete so a failed
  /// parse can start over from it.
  final BytesBuilder received = BytesBuilder(copy: false);
  StreamSubscription<List<int>>? body;

  /// Starts the worker parse when the body is slow to reach the size that
  /// would.
  Timer? decide;

  /// The parse on the worker, once the load switched to one.
  HtmlParseStream? parse;

  /// Whether the whole body arrived.
  var ended = false;

  /// Chunks that came back before the head was complete, and their text.
  final List<ParsedChunk> early = [];
  final StringBuffer head = StringBuffer();

  /// Files the head names that its first paint waits for: stylesheets and
  /// the classic scripts the parser stops at.
  final List<String> blockingFiles = [];

  /// The page being put together, from the moment it is staged.
  StagedPage? staged;
  StreamedHtml? streamed;

  /// Whether a staged page reached a script the parser waits for, which
  /// runs only once the page is shown.
  var stoppedAtScript = false;
  var advancing = false;
  var finished = false;

  /// Whether the page has its title, so later chunks need not be searched.
  var titled = false;

  /// Runs out once no piece came for a moment, and once the staged page
  /// waited long enough for more, so it is shown.
  Timer? quiet;
  Timer? holdLimit;
  var quietReached = false;
  var holdOver = false;

  /// Stops the download and the parse; nothing more arrives.
  void cancel() {
    decide?.cancel();
    quiet?.cancel();
    holdLimit?.cancel();
    unawaited(body?.cancel());
    parse?.cancel();
    received.clear();
  }
}
