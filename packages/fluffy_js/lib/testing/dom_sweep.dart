import 'dart:convert';
import 'dart:io';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';

/// One check of the DOM conformance sweep: a name and a function body.
typedef SweepCheck = ({String name, String code});

/// How one check ended in the engine against Chrome's answer.
typedef SweepOutcome = ({
  String name,
  String chrome,
  String engine,
  bool passed,
  Duration elapsed,
});

/// A page the sweep runs checks in: its script runtime, and a clock to move
/// so timers and promises settle.
abstract interface class SweepPage {
  ScriptRuntime get runtime;

  /// Moves the page's clock forward and runs what is due.
  void advance(double milliseconds);

  /// Lets work the page waits on outside script (a file read, a font
  /// decode) make progress; only [DomSweep.runOneAsync] calls it.
  Future<void> settle();
}

final class _HarnessPage implements SweepPage {
  _HarnessPage(this.harness);

  final DomHarness harness;

  @override
  ScriptRuntime get runtime => harness.runtime;

  @override
  void advance(double milliseconds) => harness.advance(milliseconds);

  @override
  Future<void> settle() async {}
}

/// The DOM conformance sweep in `conformance/dom_sweep/`: checks of widely
/// used DOM, event, form and CSSOM APIs, each run on a fresh fixture in the
/// engine and compared with the value headless Chrome recorded.
final class DomSweep {
  DomSweep({
    required this.checks,
    required this.runner,
    required this.chrome,
    this.virtualBudget = const Duration(milliseconds: 500),
    this.wallBudget = const Duration(seconds: 5),
    this.extensions = const [],
  });

  /// Reads the sweep from [directory] (`conformance/dom_sweep`).
  factory DomSweep.load(
    String directory, {
    List<ScriptExtension> extensions = const [],
  }) {
    String read(String name) => File('$directory/$name').readAsStringSync();
    final oracle = jsonDecode(read('chrome.json')) as Map<String, Object?>;
    final results = switch (oracle['results']) {
      final Map<String, Object?> map => map,
      _ => const <String, Object?>{},
    };
    return DomSweep(
      checks: parseBattery(read('battery.txt')),
      runner: read('runner.js'),
      chrome: {
        for (final MapEntry(:key, :value) in results.entries) key: '$value',
      },
      extensions: extensions,
    );
  }

  final List<SweepCheck> checks;

  /// The JavaScript runner shared with the Chrome page.
  final String runner;

  /// Chrome's serialized answer per check name.
  final Map<String, String> chrome;

  /// Fake-clock time a check may wait for its promise.
  final Duration virtualBudget;

  /// Real time a check may take before it counts as failed. Script work is
  /// already bounded by the runtime's fuel budget per task.
  final Duration wallBudget;

  /// The optional API groups the headless page has; Chrome has them all.
  final List<ScriptExtension> extensions;

  static const _page =
      '<!DOCTYPE html><html><head><meta charset="utf-8"><title>battery'
      '</title></head><body><div id="sandbox"></div><pre id="__out"></pre>'
      '<script src="runner.js"></script></body></html>';

  /// Parses `name | body` lines; `#` lines and blank lines are skipped. A
  /// body without `return` passes when it does not throw.
  static List<SweepCheck> parseBattery(String text) => [
    for (final line in const LineSplitter().convert(text))
      if (line.trim().isNotEmpty && !line.startsWith('#'))
        if (line.indexOf(' | ') case final split when split > 0)
          (
            name: line.substring(0, split).trim(),
            code: switch (line.substring(split + 3)) {
              final body when body.contains('return') => body,
              final body => '$body; return "no-throw"',
            },
          ),
  ];

  /// Names in an expected-pass file, ignoring `#` lines.
  static Set<String> readPassList(String text) => {
    for (final line in const LineSplitter().convert(text))
      if (line.trim().isNotEmpty && !line.startsWith('#')) line.trim(),
  };

  /// `window.__tests` for the Chrome page.
  String chromeTests() =>
      'window.__tests = ${jsonEncode([
        for (final check in checks) [check.name, check.code],
      ])};\n';

  /// Checks Chrome could not settle in time; they count neither way.
  Set<String> get skipped => {
    for (final MapEntry(:key, :value) in chrome.entries)
      if (value == '!timeout') key,
  };

  /// Whether [check] reads layout (its name starts with `layout.`), which
  /// the headless page of [run] does not have: those run in a page that
  /// lays out, `lumide_html_preview/test/dom_sweep_layout_test.dart`.
  static bool needsLayout(SweepCheck check) => check.name.startsWith('layout.');

  /// The checks that read layout.
  List<SweepCheck> get layoutChecks => [
    for (final check in checks)
      if (needsLayout(check) && !skipped.contains(check.name)) check,
  ];

  /// The page every check runs in, for a host that opens its own.
  static String get page => _page;

  /// Runs every check that needs no layout in order in one headless page and
  /// compares it with Chrome.
  List<SweepOutcome> run() {
    final harness = DomHarness(
      _page,
      scripts: {'runner.js': runner},
      baseUrl: 'file:///conformance/dom_sweep/page.html',
      extensions: extensions,
    ).load();
    final page = _HarnessPage(harness);
    final skip = skipped;
    return [
      for (final check in checks)
        if (!skip.contains(check.name) && !needsLayout(check))
          runOne(page, check),
    ];
  }

  /// Runs [check] in [page], whose runner is loaded, and compares it with
  /// Chrome.
  SweepOutcome runOne(SweepPage harness, SweepCheck check) {
    final watch = Stopwatch()..start();
    _start(harness, check);
    final steps = virtualBudget.inMilliseconds ~/ 10;
    var answer = _answer(harness, check.name);
    for (var step = 0; step < steps && answer == null; step++) {
      if (watch.elapsed > wallBudget) break;
      harness.advance(10);
      answer = _answer(harness, check.name);
    }
    return _outcome(check, answer, watch);
  }

  /// [runOne] for a page whose checks wait on work outside script: between
  /// frames it lets that work run, so a check that reads a file that is
  /// not there settles as it does in a browser.
  Future<SweepOutcome> runOneAsync(SweepPage harness, SweepCheck check) async {
    final watch = Stopwatch()..start();
    _start(harness, check);
    final steps = virtualBudget.inMilliseconds ~/ 10;
    var answer = _answer(harness, check.name);
    for (var step = 0; step < steps && answer == null; step++) {
      if (watch.elapsed > wallBudget) break;
      await harness.settle();
      harness.advance(10);
      answer = _answer(harness, check.name);
    }
    return _outcome(check, answer, watch);
  }

  void _start(SweepPage harness, SweepCheck check) {
    final name = jsonEncode(check.name);
    harness.runtime.runScript(
      'window.__runOne($name, ${jsonEncode(check.code)})',
      name: 'sweep ${check.name}',
    );
  }

  SweepOutcome _outcome(SweepCheck check, String? answer, Stopwatch watch) {
    watch.stop();
    final overran = watch.elapsed > wallBudget;
    final engine = switch ((answer, overran)) {
      (_, true) => '!slow',
      (final value?, false) => value,
      (null, false) => '!no-result',
    };
    final expected = chrome[check.name] ?? '!missing';
    return (
      name: check.name,
      chrome: expected,
      engine: engine,
      passed: engine == expected,
      elapsed: watch.elapsed,
    );
  }

  String? _answer(SweepPage harness, String name) {
    final vm = harness.runtime.vm;
    final results = vm.globalObject.lookup('__results');
    if (results is! JsObject) return null;
    final value = results.lookup(name);
    if (identical(value, missing)) return null;
    return vm.toStringValue(value);
  }
}
