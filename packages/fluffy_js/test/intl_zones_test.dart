import 'dart:convert';
import 'dart:io';

import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String _show(Object? value) => switch (value) {
  String() || num() || bool() || null => jsonEncode(value),
  _ => '<${value.runtimeType}>',
};

/// Every expression in the fixture was evaluated in Chrome with the time zone
/// set to UTC; the engine must print the same.
void main() {
  final oracle =
      jsonDecode(
            File('test/fixtures/intl_zones_oracle.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  final only = Platform.environment['INTL_ONLY'];
  final limit = int.parse(Platform.environment['INTL_SHOW'] ?? '40');
  test('time zones match Chrome', () {
    final failures = <String>[];
    var checked = 0;
    for (final entry in oracle.entries) {
      if (only != null && !entry.key.contains(only)) continue;
      final dom = DomHarness('<html><body></body></html>');
      Object? actual;
      try {
        actual = dom.run(
          'try { result = ${entry.key}; } catch (e) { result = "!" + e.name; }',
        );
      } on Object catch (error) {
        actual = '!${error.toString().split('\n').first}';
      }
      final expected = entry.value;
      final matches = switch (expected) {
        final num number => actual is num && actual == number,
        _ => actual == expected,
      };
      checked++;
      if (!matches) {
        failures.add(
          '${entry.key}\n   expected ${_show(expected)}\n   actual   ${_show(actual)}',
        );
      }
    }
    stdout.writeln('checked $checked, failed ${failures.length}');
    failures.take(limit).forEach(stdout.writeln);
    expect(failures, isEmpty);
  });
}
