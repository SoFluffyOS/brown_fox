/// A point of a page load that is worth timing.
enum LoadMilestone {
  /// `reload` was called: the markup is parsed and its files are requested.
  started,

  /// The files that hold back the first paint are in, or gave up: the page
  /// was styled and its scripts started.
  committed,

  /// The first frame with the page was painted.
  firstPaint,

  /// Every file the page asked for arrived and its scripts finished.
  settled,
}

/// Where the time of one page load went. Each span is the time spent in that
/// phase, and each `...At` is measured from the call to `reload`, so a host
/// that knows when it started the navigation can add its own offset.
final class LoadTrace {
  LoadTrace(this.address);

  /// The address the page was loaded from.
  final String address;

  /// Parsing the markup and finding the files it names.
  Duration parse = Duration.zero;

  /// The part of [parse] this isolate spent: all of it without a parse
  /// worker; adopting and scanning the parsed page with one.
  Duration parseHere = Duration.zero;

  /// Waiting for stylesheets and head scripts after the parse, with nothing
  /// else to do.
  Duration fetchWait = Duration.zero;

  /// The cascade, including restyles after late files.
  Duration style = Duration.zero;

  /// Running page scripts, including those that waited for their files.
  Duration script = Duration.zero;

  /// Layout, including relayouts after late images and fonts.
  Duration layout = Duration.zero;

  /// When the page was styled and its scripts started.
  Duration? committedAt;

  /// When the first frame with the page was painted.
  Duration? firstPaintAt;

  /// When the last file arrived and the last script ran.
  Duration? settledAt;

  /// Files asked for and files that came in, when the trace was last updated.
  int filesRequested = 0;
  int filesArrived = 0;

  /// The fields as a JSON map, in milliseconds.
  Map<String, Object?> toJson() => {
    'address': address,
    'parse_ms': _ms(parse),
    'parse_here_ms': _ms(parseHere),
    'fetch_wait_ms': _ms(fetchWait),
    'style_ms': _ms(style),
    'script_ms': _ms(script),
    'layout_ms': _ms(layout),
    'committed_ms': _msOrNull(committedAt),
    'first_paint_ms': _msOrNull(firstPaintAt),
    'settled_ms': _msOrNull(settledAt),
    'files_requested': filesRequested,
    'files_arrived': filesArrived,
  };

  static double _ms(Duration value) => value.inMicroseconds / 1000;

  static double? _msOrNull(Duration? value) => switch (value) {
    final Duration span => _ms(span),
    null => null,
  };
}

/// Told when a page load reaches a [LoadMilestone]. The trace is the same
/// object every time, filled in further as the load goes on.
typedef LoadTraceListener =
    void Function(
      LoadMilestone milestone,
      LoadTrace trace,
    );
