import 'dart:async';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/session/loader_session.dart';

/// The rest of a page parsed where it is shown, after the first script the
/// parser waits for: the page was staged with the nodes up to that script,
/// and once it is on screen the parse goes on each time the scripts it
/// waits for have run, so each script sees the nodes before it and none
/// after, as in a browser. The parse runs in pieces of [slice], each
/// followed by a task of its own, so a long page does not hold the isolate
/// in one block; without a slice it goes as far as it can at once.
final class InPlaceParse {
  InPlaceParse({
    required this.session,
    required this.document,
    required this.parse,
    required this.slice,
  });

  final LoaderSession session;
  final FluffyDocument document;
  final SlicedHtml parse;
  final Duration? slice;

  var _advancing = false;
  var _cancelled = false;
  var _titled = false;
  Timer? _next;

  /// Whether the whole page is in the tree and its end was told.
  var finished = false;

  /// What brings the parser of [page] back after a script, while the page
  /// is still parsed here.
  void Function()? resumerOf(FluffyDocument page) => switch (identical(
    page,
    document,
  )) {
    true when !finished && !_cancelled => advance,
    _ => null,
  };

  /// The page is on screen: its parse goes on as far as its scripts let it.
  void shown(FluffyDocument page) {
    if (identical(page, document)) advance();
  }

  /// Stops the parse; nothing more is added.
  void cancel() {
    _cancelled = true;
    _next?.cancel();
    _next = null;
  }

  /// Adds the next nodes to the page on screen, up to a script the parser
  /// waits for, which the script engine runs and brings the parser back
  /// here after, or until the slice is used, when a timer goes on.
  void advance() {
    if (finished || _cancelled || _advancing) return;
    if (!session.isShown(document)) return;
    _next?.cancel();
    _next = null;
    _advancing = true;
    final clock = Stopwatch()..start();
    try {
      while (!parse.isComplete) {
        if (session.shownRuntime?.blocksParser ?? false) break;
        final budget = switch (slice) {
          final Duration whole => whole - clock.elapsed,
          null => null,
        };
        final result = parse.result;
        final scriptsBefore = result.scriptNodes.length;
        final stylesBefore = result.styleNodes.length;
        final linksBefore = result.linkNodes.length;
        final (:first, :blockingScript) = parse.advance(budget: budget);
        if (!_titled) _titled = session.retitle(document);
        session.grew(
          document,
          first: first,
          scripts: result.scriptNodes.sublist(scriptsBefore),
          sheets: [
            ...result.styleNodes.sublist(stylesBefore),
            ...result.linkNodes.sublist(linksBefore),
          ]..sort(),
        );
        if (_cancelled) return;
        final outOfTime =
            blockingScript == DocumentArena.noNode && !parse.isComplete;
        if (outOfTime) {
          _next = Timer(Duration.zero, advance);
          break;
        }
      }
    } finally {
      _advancing = false;
    }
    if (parse.isComplete && !finished) {
      finished = true;
      session.parsingDone(declarativeShadow: parse.hasDeclarativeShadow);
    }
  }
}
