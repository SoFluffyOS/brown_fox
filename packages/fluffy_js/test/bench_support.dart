import 'package:fluffy_js/testing/js_harness.dart';

/// Best of a few runs of [source] on a fresh VM, in milliseconds.
double best(String source, {int rounds = 4}) {
  var fastest = double.infinity;
  for (var round = 0; round < rounds; round++) {
    final js = JsHarness();
    js.vm.fuel = 1 << 60;
    final watch = Stopwatch()..start();
    js.run(source);
    watch.stop();
    final ms = watch.elapsedMicroseconds / 1000;
    if (ms < fastest) fastest = ms;
  }
  return fastest;
}

void report(String label, double ms) {
  // ignore: avoid_print
  print('$label: ${ms.toStringAsFixed(0)} ms');
}
