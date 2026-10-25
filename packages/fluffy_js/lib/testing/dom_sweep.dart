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
  });

  /// Reads the sweep from [directory] (`conformance/dom_sweep`).
  factory DomSweep.load(String directory) {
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

  /// Runs every check in order in one page and compares it with Chrome.
  List<SweepOutcome> run() {
    final harness = DomHarness(
      _page,
      scripts: {'runner.js': runner},
      baseUrl: 'file:///conformance/dom_sweep/page.html',
    ).load();
    final skip = skipped;
    return [
      for (final check in checks)
        if (!skip.contains(check.name)) _runOne(harness, check),
    ];
  }

  SweepOutcome _runOne(DomHarness harness, SweepCheck check) {
    final watch = Stopwatch()..start();
    final name = jsonEncode(check.name);
    harness.runtime.runScript(
      'window.__runOne($name, ${jsonEncode(check.code)})',
      name: 'sweep ${check.name}',
    );
    final steps = virtualBudget.inMilliseconds ~/ 10;
    var answer = _answer(harness, check.name);
    for (var step = 0; step < steps && answer == null; step++) {
      if (watch.elapsed > wallBudget) break;
      harness.advance(10);
      answer = _answer(harness, check.name);
    }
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

  String? _answer(DomHarness harness, String name) {
    final results = harness.vm.globalObject.lookup('__results');
    if (results is! JsObject) return null;
    final value = results.lookup(name);
    if (identical(value, missing)) return null;
    return harness.vm.toStringValue(value);
  }
}
