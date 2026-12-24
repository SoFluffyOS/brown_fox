/// The best milliseconds per call of [body]: [runs] runs of [repeat] calls,
/// after [warm] calls to warm up.
double bestMillis(
  void Function() body, {
  required int repeat,
  int runs = 15,
  int warm = 20,
}) {
  for (var call = 0; call < warm; call++) {
    body();
  }
  var best = double.infinity;
  for (var run = 0; run < runs; run++) {
    final clock = Stopwatch()..start();
    for (var call = 0; call < repeat; call++) {
      body();
    }
    final millis = clock.elapsedMicroseconds / 1000 / repeat;
    if (millis < best) best = millis;
  }
  return best;
}

/// The value [share] of the way through [values] in order.
double quantile(List<double> values, double share) {
  final sorted = [...values]..sort();
  return sorted[((sorted.length - 1) * share).round()];
}

double median(List<double> values) => quantile(values, .5);

double mean(List<double> values) =>
    values.fold(0.0, (sum, value) => sum + value) / values.length;

/// Where each word of [text] ends, with the space after it: how a model's
/// reply arrives.
List<int> wordEnds(String text) => [
  for (final word in RegExp(r'\S+\s*').allMatches(text)) word.end,
];
