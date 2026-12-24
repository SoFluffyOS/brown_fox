import 'dart:io';

/// What `run.py` asks this process to measure.
abstract final class BenchSettings {
  /// The contestant's id: the name of its file in `lib/contestants/`.
  static final String contestant = _read('BENCH_CONTESTANT');

  /// The part of the suite, one of `parts` in `suite.json`.
  static final String part = _read('BENCH_PART');

  /// The folder of brown_fox's Markdown test documents.
  static final String documents = _read('BENCH_DOCUMENTS');

  /// Where pictures of what was drawn go.
  static final String pictures = _read('BENCH_PICTURES');

  static String _read(String name) =>
      Platform.environment[name] ??
      (throw StateError('$name is not set: start this app with run.py.'));
}
