import 'dart:async';

import 'package:fluffy_core/fluffy_core.dart';

enum _Kind { sync, deferred, async }

final class _Item {
  _Item(this.node, this.kind, this.src, {required this.isModule});

  final int node;
  final _Kind kind;
  final String? src;
  final bool isModule;

  /// What a classic script with a `src` came back with.
  String? text;

  /// Whether the script can run now, or is known to have failed.
  var ready = false;
  var failed = false;
  var done = false;
}

/// Runs the scripts of a parsed page in the order a browser does, as their
/// files arrive.
///
/// Classic scripts without `defer` or `async` run first, one after the other,
/// each waiting for its own file. Then come `defer` scripts and modules in
/// document order, and `DOMContentLoaded` follows them. `async` scripts run
/// as soon as they are in, once the first group is done, and the `load` event
/// waits for them. When every file is at hand all of this happens before
/// [start] returns, unless a [slice] is given: then scripts that come due
/// together run until one slice of time is used and the rest continue in a
/// later event-loop task, as a browser's parser yields between tasks, so
/// input and frames are not held behind a page's whole set of scripts.
final class PageScripts {
  PageScripts({
    required this.arena,
    required this.nodes,
    required this.readText,
    required this.fetchText,
    required this.prepareModule,
    required this.runClassic,
    required this.runModule,
    required this.failed,
    this.ended,
    required this.parsed,
    required this.complete,
    this.slice,
    bool parsing = false,
    this.parserUnblocked,
    this.busy,
    this.whenIdle,
  }) : _parserDone = !parsing;

  /// Whether the last script's task was stopped by its time slice and has
  /// not finished; the next script waits for it.
  final bool Function()? busy;

  /// Runs an action once the stopped task is done.
  final void Function(void Function() action)? whenIdle;

  /// Whether the run waits for a stopped task.
  var _waitsForTask = false;

  /// Time scripts may run in one event-loop task before the rest wait for
  /// the next; `null` runs all that can run at once.
  final Duration? slice;

  final DocumentArena arena;

  /// The `<script>` elements of the page, in document order.
  final List<int> nodes;

  /// The text of a script file when it is at hand, or `null`.
  final String? Function(String src) readText;

  /// Starts fetching a script file that is not at hand; calls back with its
  /// text, or `null` when it failed. `null` here means files are never
  /// fetched late, so a missing one has failed.
  final void Function(String src, void Function(String? text) done)? fetchText;

  /// Fetches a module and what it imports; calls back when they are in.
  final void Function(int node, void Function() ready) prepareModule;

  /// Runs the classic script [node] with its [code].
  final void Function(int node, String? src, String code) runClassic;

  /// Runs the module [node] whose files [prepareModule] brought in.
  final void Function(int node) runModule;

  /// Tells that the file of [node] could not be had.
  final void Function(int node, String src) failed;

  /// Called once the parser is done and the scripts it waited for ran,
  /// before the `defer` scripts and modules: the document is interactive
  /// while they run, as a browser's is.
  final void Function()? ended;

  /// Called once the scripts that run before `DOMContentLoaded` have run.
  final void Function() parsed;

  /// Called once the `async` scripts are done as well.
  final void Function() complete;

  /// For a page still being parsed: told each time every script the
  /// parser waits for has run, so the parser can go on.
  final void Function()? parserUnblocked;

  /// Whether the parser added every script; until then `defer` scripts,
  /// modules and `DOMContentLoaded` wait.
  var _parserDone = true;

  final List<_Item> _sync = [];
  final List<_Item> _deferred = [];
  final List<_Item> _async = [];
  var _syncCursor = 0;
  var _deferredCursor = 0;
  var _endedFired = false;
  var _parsedFired = false;
  var _completeFired = false;
  var _advancing = false;
  var _again = false;
  var _cancelled = false;
  final Stopwatch _sliceClock = Stopwatch();

  /// Whether a script ran in this task, so each task makes progress.
  var _ranInTask = false;
  Timer? _resume;

  /// Time spent running the page's scripts so far, in microseconds.
  int runMicros = 0;

  /// Whether every script ran, and both load events fired.
  bool get isDone => _completeFired;

  /// Stops running anything; files that arrive later are ignored.
  void cancel() {
    _cancelled = true;
    _resume?.cancel();
    _resume = null;
  }

  /// Collects the scripts, asks for their files and runs what can run.
  void start() {
    for (final node in nodes) {
      final item = _itemFor(node);
      if (item == null) continue;
      switch (item.kind) {
        case _Kind.sync:
          _sync.add(item);
        case _Kind.deferred:
          _deferred.add(item);
        case _Kind.async:
          _async.add(item);
      }
    }
    // Files that are at hand call back at once; the first script waits until
    // every request is out, so they download side by side.
    _advancing = true;
    for (final item in [..._sync, ..._deferred, ..._async]) {
      _request(item);
    }
    _advancing = false;
    _advance();
  }

  /// Takes scripts the parser reached since [start] or the last call, in
  /// document order, and runs what can run.
  void addNodes(Iterable<int> added) {
    final items = [
      for (final node in added) ?_itemFor(node),
    ];
    for (final item in items) {
      switch (item.kind) {
        case _Kind.sync:
          _sync.add(item);
        case _Kind.deferred:
          _deferred.add(item);
        case _Kind.async:
          _async.add(item);
      }
    }
    if (items.isEmpty) return;
    // Called from [parserUnblocked] inside a run, the run goes on with them.
    final nested = _advancing;
    _advancing = true;
    for (final item in items) {
      _request(item);
    }
    if (nested) {
      _again = true;
      return;
    }
    _advancing = false;
    _advance();
  }

  /// Says the parser reached the end of the page: `defer` scripts, modules
  /// and `DOMContentLoaded` follow once the scripts before them ran.
  void parsingDone() {
    if (_parserDone) return;
    _parserDone = true;
    _advance();
  }

  /// Whether a script the parser waits for has not run yet.
  bool get blocksParser => _syncCursor < _sync.length || _waitsForTask;

  _Item? _itemFor(int node) {
    final type = (arena.attribute(node, Atoms.typeAttr) ?? '').toLowerCase();
    final isModule = type == 'module';
    final isClassic = type.isEmpty || type.contains('javascript');
    if (!isModule && !isClassic) return null;
    // A browser that runs modules skips classic scripts marked nomodule:
    // they are the fallbacks and polyfills for browsers that do not.
    final skipped = arena.hasAttribute(node, arena.atoms.intern('nomodule'));
    if (isClassic && skipped) return null;
    final src = arena.attribute(node, Atoms.srcAttr);
    final hasAsync = arena.hasAttribute(node, arena.atoms.intern('async'));
    final hasDefer = arena.hasAttribute(node, arena.atoms.intern('defer'));
    final kind = switch ((isModule, src != null)) {
      (true, _) when hasAsync => _Kind.async,
      (true, _) => _Kind.deferred,
      (false, true) when hasAsync => _Kind.async,
      (false, true) when hasDefer => _Kind.deferred,
      _ => _Kind.sync,
    };
    return _Item(node, kind, src, isModule: isModule);
  }

  void _request(_Item item) {
    if (item.isModule) {
      prepareModule(item.node, () {
        item.ready = true;
        _advance();
      });
      return;
    }
    final src = item.src;
    if (src == null) {
      item.ready = true;
      return;
    }
    if (src.trim().isEmpty) {
      item
        ..ready = true
        ..failed = true;
      return;
    }
    final text = readText(src);
    if (text != null) {
      item
        ..text = text
        ..ready = true;
      return;
    }
    final fetch = fetchText;
    if (fetch == null) {
      item
        ..ready = true
        ..failed = true;
      return;
    }
    fetch(src, (loaded) {
      item
        ..text = loaded
        ..failed = loaded == null
        ..ready = true;
      _advance();
    });
  }

  void _advance() {
    if (_advancing) {
      _again = true;
      return;
    }
    // A slice waits for its timer, and a stopped script for its end; what
    // came due meanwhile runs then.
    if (_resume != null || _waitsForTask) return;
    _advancing = true;
    _ranInTask = false;
    _sliceClock
      ..reset()
      ..start();
    do {
      _again = false;
      _step();
    } while (_again && _resume == null && !_waitsForTask);
    _advancing = false;
  }

  /// Whether this task used its slice and more is due: the rest is left to
  /// a timer, after input and frames waiting in the event loop.
  bool _yielded() {
    final budget = slice;
    if (budget == null || !_ranInTask) return false;
    if (_sliceClock.elapsed < budget) return false;
    _resume = Timer(Duration.zero, () {
      _resume = null;
      _advance();
    });
    return true;
  }

  void _step() {
    if (_cancelled) return;
    while (_syncCursor < _sync.length) {
      final item = _sync[_syncCursor];
      if (!item.ready) return;
      if (_yielded()) return;
      _syncCursor++;
      if (_run(item) || _cancelled) return;
    }
    if (!_runReadyAsync()) return;
    if (!_parserDone) {
      parserUnblocked?.call();
      return;
    }
    if (!_endedFired) {
      if (_yielded()) return;
      _endedFired = true;
      ended?.call();
      if (_cancelled) return;
    }
    while (_deferredCursor < _deferred.length) {
      final item = _deferred[_deferredCursor];
      if (!item.ready) return;
      if (_yielded()) return;
      _deferredCursor++;
      if (_run(item) || _cancelled) return;
    }
    if (!_parsedFired) {
      if (_yielded()) return;
      _parsedFired = true;
      parsed();
      if (_cancelled) return;
    }
    if (!_runReadyAsync()) return;
    final asyncDone = _async.every((item) => item.done);
    if (!asyncDone || _completeFired) return;
    _completeFired = true;
    complete();
  }

  /// Runs the `async` scripts that are in; `false` when it stopped early,
  /// cancelled or out of time.
  bool _runReadyAsync() {
    for (final item in _async) {
      if (item.done || !item.ready) continue;
      if (_yielded()) return false;
      if (_run(item) || _cancelled) return false;
    }
    return true;
  }

  /// Runs [item]; `true` when its task was stopped by its slice, so the
  /// run waits until it is done.
  bool _run(_Item item) {
    final started = _sliceClock.elapsedMicroseconds;
    _runItem(item);
    runMicros += _sliceClock.elapsedMicroseconds - started;
    final stopped = busy?.call() ?? false;
    if (!stopped) return false;
    _waitsForTask = true;
    final idle = whenIdle;
    void carryOn() {
      _waitsForTask = false;
      _advance();
    }

    switch (idle) {
      case final run?:
        run(carryOn);
      case null:
        carryOn();
    }
    return true;
  }

  void _runItem(_Item item) {
    item.done = true;
    _ranInTask = true;
    final src = item.src;
    if (item.failed) {
      failed(item.node, src ?? '');
      return;
    }
    if (item.isModule) {
      runModule(item.node);
      return;
    }
    runClassic(item.node, src, item.text ?? arena.textContent(item.node));
  }
}
