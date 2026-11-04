// Runs the DOM conformance sweep in conformance/dom_sweep against Chrome's
// recorded answers.
//
//   tool/dom_sweep.sh                 per-check results and a summary
//   tool/dom_sweep.sh --failures      only the failing checks
//   tool/dom_sweep.sh --update        also rewrite expected_pass.txt and
//                                     summary.json
//   tool/dom_sweep.sh --no-extensions
//                                     run without the optional API groups
//                                     (fluffy_net and the like), to see
//                                     which checks need them
//   tool/dom_sweep.sh --chrome-tests FILE
//                                     write window.__tests for the Chrome
//                                     page (dom_sweep_chrome.sh)
//
// Run it through tool/dom_sweep.sh, which holds the memory cap
// (tool/mem_cap.sh), never as a bare `dart run`.
//
// Exits 1 when a check listed in expected_pass.txt no longer passes.
import 'dart:convert';
import 'dart:io';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_sweep.dart';
import 'package:fluffy_net/fluffy_net.dart';
import 'package:fluffy_page_extras/fluffy_page_extras.dart';
import 'package:fluffy_storage/fluffy_storage.dart';
import 'package:fluffy_workers/fluffy_workers.dart';

const _dir = 'conformance/dom_sweep';

/// Chrome has every optional API group, so the sweep does too.
const _extensions = <ScriptExtension>[
  NetExtension(),
  StorageExtension(),
  WorkersExtension(),
  PageExtrasExtension(),
];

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
  final bare = args.contains('--no-extensions');
  // The expected list is what a page with every extension passes.
  final update = args.contains('--update') && !bare;
  final sweep = DomSweep.load(
    dir,
    extensions: switch (bare) {
      true => const [],
      false => _extensions,
    },
  );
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
  // Checks that read layout run in lumide_html_preview's
  // test/dom_sweep_layout_test.dart, which records them; they are kept here.
  final layoutNames = {for (final check in sweep.layoutChecks) check.name};
  final layoutPassing = [
    for (final name in expected)
      if (layoutNames.contains(name)) name,
  ];
  final regressed = [
    for (final name in expected)
      if (!passed.contains(name) && !layoutNames.contains(name)) name,
  ];
  final gained = [
    for (final name in passing)
      if (!expected.contains(name)) name,
  ];
  final total = outcomes.length + layoutNames.length;
  final passCount = passing.length + layoutPassing.length;
  final rate = switch (total) {
    0 => 0.0,
    _ => 100 * passCount / total,
  };
  stdout
    ..writeln()
    ..writeln(
      'pass $passCount/$total (${rate.toStringAsFixed(1)}%), of them '
      '${layoutPassing.length}/${layoutNames.length} layout checks as '
      'recorded, '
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
    final kept = {...passed, ...layoutPassing};
    final ordered = [
      for (final check in sweep.checks)
        if (kept.contains(check.name)) check.name,
    ];
    expectedFile.writeAsStringSync(
      '# Checks of battery.txt that pass in the engine, in battery order.\n'
      '# Regenerate with `tool/dom_sweep.sh --update`; the\n'
      '# `layout.*` checks are recorded by lumide_html_preview\'s\n'
      '# test/dom_sweep_layout_test.dart (SWEEP_UPDATE=1).\n'
      '${ordered.join('\n')}\n',
    );
    File('$dir/summary.json').writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert({
        'passed': passCount,
        'total': total,
        'skipped': sweep.skipped.length,
        'rate': double.parse(rate.toStringAsFixed(2)),
      })}\n',
    );
    stdout.writeln('updated expected_pass.txt and summary.json');
  }
  if (regressed.isNotEmpty && !update) exitCode = 1;
}
