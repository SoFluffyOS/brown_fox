import 'dart:convert';
import 'dart:io';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_sweep.dart';
import 'package:fluffy_net/fluffy_net.dart';
import 'package:fluffy_page_extras/fluffy_page_extras.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_storage/fluffy_storage.dart';
import 'package:fluffy_workers/fluffy_workers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

const _dir = '../fluffy_js/conformance/dom_sweep';

/// The sweep page in a session that lays out, at Chrome's headless window.
final class _SessionPage implements SweepPage {
  _SessionPage(this.session);

  final PreviewSession session;

  @override
  ScriptRuntime get runtime => switch (session.runtime) {
    final runtime? => runtime,
    null => throw StateError('the sweep page runs no script'),
  };

  /// The page's clock, which only [advance] moves.
  var _clock = 0.0;

  /// A real moment between frames, in which a file read ends.
  @override
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 4));

  /// A frame [milliseconds] after the last: styles and layout brought up
  /// to date as a view's frame does, then timers and animation frames run.
  @override
  void advance(double milliseconds) {
    _clock += milliseconds;
    session.document.pump(800, 600);
    runtime.tick(Duration(microseconds: (_clock * 1000).round()));
  }
}

/// The checks of the DOM conformance sweep that read layout (`layout.*` in
/// battery.txt) run here, in a page laid out at 800 by 600 as Chrome's
/// headless window is, against Chrome's answers. Every one listed in
/// expected_pass.txt must keep passing; SWEEP_UPDATE=1 records the layout
/// checks that pass now in expected_pass.txt and summary.json.
void main() {
  test('the layout checks of the DOM conformance sweep keep passing', () async {
    final sweep = DomSweep.load(_dir);
    final expectedFile = File('$_dir/expected_pass.txt');
    final expected = DomSweep.readPassList(expectedFile.readAsStringSync());
    final directory = Directory.systemTemp.createTempSync('dom_sweep_layout');
    addTearDown(() => directory.deleteSync(recursive: true));
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: p.join(directory.path, 'page.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      // Chrome has every optional API group, so the sweep does too.
      extensions: const [
        NetExtension(),
        StorageExtension(),
        WorkersExtension(),
        PageExtrasExtension(),
      ],
    );
    addTearDown(session.dispose);
    session.reload(
      DomSweep.page.replaceFirst(
        '<script src="runner.js"></script>',
        '<script>${sweep.runner}</script>',
      ),
    );
    session.document.pump(800, 600);
    // Focus belongs to the interaction controller a view attaches.
    session.attachInteraction(InteractionController(session.document));
    final page = _SessionPage(session);
    final outcomes = [
      for (final check in sweep.layoutChecks)
        await sweep.runOneAsync(page, check),
    ];
    final failures = [
      for (final outcome in outcomes)
        if (!outcome.passed)
          '${outcome.name}: chrome ${outcome.chrome}, engine ${outcome.engine}',
    ];
    final regressions = [
      for (final outcome in outcomes)
        if (!outcome.passed && expected.contains(outcome.name)) outcome.name,
    ];
    if (Platform.environment['SWEEP_SHOW'] == '1') {
      for (final outcome in outcomes) {
        stdout.writeln(
          'SWEEP ${outcome.passed} ${outcome.name}: chrome ${outcome.chrome}, '
          'engine ${outcome.engine}',
        );
      }
    }
    if (Platform.environment['SWEEP_UPDATE'] == '1') {
      _record(sweep, expectedFile, expected, {
        for (final outcome in outcomes)
          if (outcome.passed) outcome.name,
      });
    }
    expect(
      regressions,
      isEmpty,
      reason: failures.join('\n'),
    );
  });
}

/// Rewrites the layout checks of expected_pass.txt to [passing] and the
/// counts of summary.json to match.
void _record(
  DomSweep sweep,
  File expectedFile,
  Set<String> expected,
  Set<String> passing,
) {
  final layout = {for (final check in sweep.layoutChecks) check.name};
  final kept = {
    for (final name in expected)
      if (!layout.contains(name)) name,
    ...passing,
  };
  final lines = const LineSplitter().convert(expectedFile.readAsStringSync());
  final header = [
    for (final line in lines)
      if (line.startsWith('#')) line,
  ];
  expectedFile.writeAsStringSync(
    '${[
      ...header,
      for (final check in sweep.checks)
        if (kept.contains(check.name)) check.name,
    ].join('\n')}\n',
  );
  final summaryFile = File('$_dir/summary.json');
  final summary = jsonDecode(summaryFile.readAsStringSync()) as Map;
  final total = sweep.checks.length - sweep.skipped.length;
  final rate = 100 * kept.length / total;
  summaryFile.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert({
      ...summary,
      'passed': kept.length,
      'total': total,
      'rate': double.parse(rate.toStringAsFixed(2)),
    })}\n',
  );
}
