import 'dart:io';

import 'package:fluffy_js/testing/js_harness.dart';
import 'package:test/test.dart';

import 'bench_support.dart';

/// Runs a workload from `test/fixtures/workloads` with its pass count set,
/// best of a few runs on fresh VMs, and checks the value Chrome gives.
double workload(String name, int passes, String expected) {
  final source = File(
    'test/fixtures/workloads/$name.js',
  ).readAsStringSync().replaceAll('PASSES', '$passes');
  var fastest = double.infinity;
  for (var round = 0; round < 4; round++) {
    final js = JsHarness();
    // Bounded: each pass is a fixed amount of work, well under this fuel.
    js.vm.fuel = 1 << 32;
    final watch = Stopwatch()..start();
    final value = js.run(source);
    watch.stop();
    expect(value, expected);
    final ms = watch.elapsedMicroseconds / 1000;
    if (ms < fastest) fastest = ms;
  }
  return fastest;
}

void main() {
  // The script real pages spend their time in: a React-like render of
  // about 2,000 fibers (elements, child and sibling links, a switch on the
  // tag, hooks, props walked with for-in, markup built as strings), and
  // application code (classes, getters, closures, arrays, a Map, sorting,
  // template strings). The expected values are Chrome's.
  test('a React-like render stays quick', () {
    final ms = workload('reconcile', 10, '227420:22742');
    report('10 renders of 2,000 fibers', ms);
    expect(ms, lessThan(250));
  });

  test('application-style code stays quick', () {
    final ms = workload('app', 10, '4444550:8292');
    report('10 passes of application code', ms);
    expect(ms, lessThan(120));
  });
}
