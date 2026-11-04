import 'dart:io';

import 'package:fluffy_js/testing/dom_sweep.dart';
import 'package:fluffy_net/fluffy_net.dart';
import 'package:fluffy_page_extras/fluffy_page_extras.dart';
import 'package:fluffy_storage/fluffy_storage.dart';
import 'package:fluffy_workers/fluffy_workers.dart';
import 'package:test/test.dart';

/// Every check in conformance/dom_sweep/expected_pass.txt must keep matching
/// Chrome. A check that starts passing is fine; record it with
/// `tool/dom_sweep.sh --update`.
void main() {
  test('the DOM conformance sweep keeps every check that passed', () {
    const dir = 'conformance/dom_sweep';
    // Chrome has every optional API group, so the sweep does too.
    final sweep = DomSweep.load(
      dir,
      extensions: const [
        NetExtension(),
        StorageExtension(),
        WorkersExtension(),
        PageExtrasExtension(),
      ],
    );
    final expected = DomSweep.readPassList(
      File('$dir/expected_pass.txt').readAsStringSync(),
    );
    final outcomes = sweep.run();
    final byName = {for (final outcome in outcomes) outcome.name: outcome};
    // Checks that read layout are held by lumide_html_preview's
    // test/dom_sweep_layout_test.dart.
    final layout = {for (final check in sweep.layoutChecks) check.name};
    final regressions = [
      for (final name in expected)
        if (byName[name] case final outcome? when !outcome.passed)
          '$name: chrome ${outcome.chrome}, engine ${outcome.engine}'
        else if (byName[name] == null && !layout.contains(name))
          '$name: no longer in the battery',
    ];
    expect(regressions, isEmpty, reason: regressions.join('\n'));
    expect(expected, isNotEmpty);
  });
}
