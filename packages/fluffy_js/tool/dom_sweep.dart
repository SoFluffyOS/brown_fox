// Runs the DOM conformance sweep in conformance/dom_sweep against Chrome's
// recorded answers.
//
//   dart run tool/dom_sweep.dart              per-check results and a summary
//   dart run tool/dom_sweep.dart --failures   only the failing checks
//   dart run tool/dom_sweep.dart --update     also rewrite expected_pass.txt
//                                             and summary.json
//   dart run tool/dom_sweep.dart --chrome-tests FILE
//                                             write window.__tests for the
//                                             Chrome page (dom_sweep_chrome.sh)
//
// Exits 1 when a check listed in expected_pass.txt no longer passes.
import 'dart:convert';
import 'dart:io';

import 'package:fluffy_js/testing/dom_sweep.dart';

const _dir = 'conformance/dom_sweep';

void main(List<String> args) {
  final root = File.fromUri(Platform.script).parent.parent.path;
  final dir = '$root/$_dir';
  if (args.indexOf('--chrome-tests') case final at when at >= 0) {
    final sweep = DomSweep(
      checks: DomSweep.parseBattery(
        File('$dir/battery.txt').readAsStringSync(),
      ),
      runner: '',
      chrome: const {},
    );
    File(args[at + 1]).writeAsStringSync(sweep.chromeTests());
    return;
  }
  final onlyFailures = args.contains('--failures');
  final update = args.contains('--update');
  final sweep = DomSweep.load(dir);
  final watch = Stopwatch()..start();
  final outcomes = sweep.run();
  watch.stop();
  for (final outcome in outcomes) {
    if (onlyFailures && outcome.passed) continue;
    final mark = switch (outcome.passed) {
      true => 'PASS',
      false => 'FAIL',
    };
    stdout.writeln('$mark ${outcome.name}');
    if (outcome.passed) continue;
    stdout
      ..writeln('     chrome ${outcome.chrome}')
      ..writeln('     engine ${outcome.engine}');
  }
  final passing = [
    for (final outcome in outcomes)
      if (outcome.passed) outcome.name,
  ];
  final expectedFile = File('$dir/expected_pass.txt');
  final expected = switch (expectedFile.existsSync()) {
    true => DomSweep.readPassList(expectedFile.readAsStringSync()),
    false => <String>{},
  };
  final passed = passing.toSet();
  final regressed = [
    for (final name in expected)
      if (!passed.contains(name)) name,
  ];
  final gained = [
    for (final name in passing)
      if (!expected.contains(name)) name,
  ];
  final total = outcomes.length;
  final rate = switch (total) {
    0 => 0.0,
    _ => 100 * passing.length / total,
  };
  stdout
    ..writeln()
    ..writeln(
      'pass ${passing.length}/$total (${rate.toStringAsFixed(1)}%) '
      'skipped ${sweep.skipped.length} in ${watch.elapsedMilliseconds} ms',
    )
    ..writeln(
      'expected ${expected.length}, regressed ${regressed.length}, '
      'newly passing ${gained.length}',
    );
  for (final name in regressed) {
    stdout.writeln('REGRESSED $name');
  }
  for (final name in gained) {
    stdout.writeln('NEW PASS $name');
  }
  if (update) {
    expectedFile.writeAsStringSync(
      '# Checks of battery.txt that pass in the engine, in battery order.\n'
      '# Regenerate with `dart run tool/dom_sweep.dart --update`.\n'
      '${passing.join('\n')}\n',
    );
    File('$dir/summary.json').writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert({
        'passed': passing.length,
        'total': total,
        'skipped': sweep.skipped.length,
        'rate': double.parse(rate.toStringAsFixed(2)),
      })}\n',
    );
    stdout.writeln('updated expected_pass.txt and summary.json');
  }
  if (regressed.isNotEmpty && !update) exitCode = 1;
}
