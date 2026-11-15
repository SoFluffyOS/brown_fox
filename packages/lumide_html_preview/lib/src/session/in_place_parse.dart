import 'dart:async';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/session/loader_session.dart';

/// What a host that styles in slices does with each piece of a page parsed
/// where it is shown before the scripts the piece reached run: parses one
/// of the sheets the piece reached ahead, adds them all to the cascade,
/// styles a slice of what came in, saying whether it is done, and says
/// whether the view is owed a layout, which it lays out as a frame would;
/// before the end of the page it lays out a slice more of the page below
/// the view, saying whether nothing is left to lay out.
typedef InPlaceSettle = ({
  void Function(int node) prepareSheet,
  void Function(List<int> sheets) addSheets,
  bool Function(Duration budget) restyle,
  bool Function() layoutOwed,
  void Function() layOut,
  bool Function(Duration budget) layOutAhead,
});

/// The rest of a page parsed where it is shown, after the first script the
/// parser waits for: the page was staged with the nodes up to that script,
/// and once it is on screen the parse goes on each time the scripts it
/// waits for have run, so each script sees the nodes before it and none
/// after, as in a browser. The parse runs in pieces of [slice], each
/// followed by a task of its own, so a long page does not hold the isolate
/// in one block; without a slice it goes as far as it can at once. With
/// [settle] each piece's sheets are parsed and the piece styled in slices
/// too before its nodes and scripts are handed over, so neither the sheets
/// of a head nor a script's first read of styles holds the isolate; the
/// scripts of a piece, and the end of the page, then wait for a turn of
/// their own, with the view laid out first in a turn before it when it
/// needs it, so a script's first read of geometry does not lay out the
/// piece in the script's task, nor does a frame land in the same stretch;
/// the end of a page with deferred scripts waits until the page below the
/// view is laid out too, over turns.
final class InPlaceParse {
  InPlaceParse({
    required this.session,
    required this.document,
    required this.parse,
    required this.slice,
    this.settle,
  });

  final LoaderSession session;
  final FluffyDocument document;
  final SlicedHtml parse;
  final Duration? slice;
  final InPlaceSettle? settle;

  var _advancing = false;
  var _cancelled = false;
  var _titled = false;
  Timer? _next;

  /// The piece parsed last while [settle] brings it in: where it starts,
  /// its scripts and sheets, how many of those sheets were parsed ahead and
  /// whether they were added.
  var _held = false;
  var _first = DocumentArena.noNode;
  List<int> _scripts = const [];
  List<int> _sheets = const [];
  var _prepared = 0;
  var _added = false;
  var _styled = false;
  var _readied = false;
  var _laidAhead = false;

  /// The time the run of [advance] under way took, and whether it did any
  /// work yet: each run does at least one piece of work.
  final Stopwatch _clock = Stopwatch();
  var _worked = false;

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

  /// Whether this run of [advance] used its slice after doing some work.
  bool get _spent =>
      _worked &&
      switch (slice) {
        final Duration whole => _clock.elapsed >= whole,
        null => false,
      };

  /// What is left of the slice of this run of [advance].
  Duration get _left => switch (slice) {
    final Duration whole when _clock.elapsed < whole => whole - _clock.elapsed,
    _ => Duration.zero,
  };

  void _later() => _next = Timer(Duration.zero, advance);

  /// Whether the page holds a script that runs once it is parsed: a module,
  /// or a script with `defer` and a `src`, neither of them `async`.
  bool _defersScripts() {
    final arena = document.arena;
    final atoms = arena.atoms;
    for (final node in parse.result.scriptNodes) {
      if (arena.attribute(node, atoms.intern('async')) != null) continue;
      final type = (arena.attribute(node, Atoms.typeAttr) ?? '')
          .trim()
          .toLowerCase();
      if (type == 'module') return true;
      final deferred =
          arena.attribute(node, atoms.intern('defer')) != null &&
          arena.attribute(node, atoms.intern('src')) != null;
      if (deferred) return true;
    }
    return false;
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
    _clock
      ..reset()
      ..start();
    _worked = false;
    try {
      while (true) {
        if (_held && !_handOver()) {
          if (!_cancelled) _later();
          return;
        }
        if (_cancelled) return;
        if (parse.isComplete) break;
        if (session.shownRuntime?.blocksParser ?? false) break;
        if (_spent) {
          _later();
          return;
        }
        final budget = switch (slice) {
          final Duration whole => whole - _clock.elapsed,
          null => null,
        };
        final result = parse.result;
        final scriptsBefore = result.scriptNodes.length;
        final stylesBefore = result.styleNodes.length;
        final linksBefore = result.linkNodes.length;
        final (:first, :blockingScript) = parse.advance(budget: budget);
        _worked = true;
        if (!_titled) _titled = session.retitle(document);
        final scripts = result.scriptNodes.sublist(scriptsBefore);
        final sheets = [
          ...result.styleNodes.sublist(stylesBefore),
          ...result.linkNodes.sublist(linksBefore),
        ]..sort();
        if (settle != null) {
          // What arrives after the first cascade waits to be styled until
          // something reads it, as the rest of a page loaded whole does.
          document.styles.parsedFrom(first);
          _held = true;
          _first = first;
          _scripts = scripts;
          _sheets = sheets;
          _prepared = 0;
          _added = false;
          _styled = false;
          _readied = false;
          _laidAhead = false;
          continue;
        }
        session.grew(document, first: first, scripts: scripts, sheets: sheets);
        if (_cancelled) return;
        final outOfTime =
            blockingScript == DocumentArena.noNode && !parse.isComplete;
        if (outOfTime) {
          _later();
          return;
        }
      }
    } finally {
      _advancing = false;
      _clock.stop();
    }
    if (parse.isComplete && !finished) {
      finished = true;
      session.parsingDone(declarativeShadow: parse.hasDeclarativeShadow);
    }
  }

  /// Brings in the piece held, as far as the slice lets: its sheets parsed
  /// one at a time and added, the piece styled, then its nodes and scripts
  /// handed over; a piece with scripts, or the last one, is handed over at
  /// the start of a turn, after one that lays the view out when it is owed
  /// a layout. Returns whether it was handed over.
  bool _handOver() {
    final hooks = settle;
    if (hooks == null) return true;
    while (_prepared < _sheets.length) {
      if (_spent) return false;
      hooks.prepareSheet(_sheets[_prepared++]);
      _worked = true;
    }
    if (!_added) {
      _added = true;
      if (_sheets.isNotEmpty) hooks.addSheets(_sheets);
    }
    if (!_styled) {
      while (true) {
        if (_spent) return false;
        _worked = true;
        if (hooks.restyle(_left)) break;
      }
      _styled = true;
    }
    if (!_readied) {
      final runsScript = _scripts.isNotEmpty || parse.isComplete;
      if (runsScript && _worked) return false;
      _readied = true;
      if (runsScript && hooks.layoutOwed()) {
        hooks.layOut();
        _worked = true;
        return false;
      }
    }
    // The end of a page with deferred scripts waits until the page below
    // the view is laid out too, a slice at a time: those scripts may read
    // the height of the whole page, which would lay it out in their task
    // (jvns' analytics script reads body.scrollHeight: 57 to 150 ms). Only
    // the end: laying the page out before every piece with scripts paid it
    // once a piece. A page without them keeps its estimates: its handlers'
    // changes and reads then lay out what the view needs, not the whole
    // page again (fontawesome's DOMContentLoaded handlers, 90 ms more).
    if (parse.isComplete && !_laidAhead && _defersScripts()) {
      var laying = false;
      while (!hooks.layOutAhead(_left)) {
        laying = true;
        _worked = true;
        if (_spent) return false;
      }
      _laidAhead = true;
      if (laying) return false;
    }
    _held = false;
    session.grew(document, first: _first, scripts: _scripts, sheets: const []);
    return true;
  }
}
