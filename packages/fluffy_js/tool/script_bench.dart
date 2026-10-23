// Runs a page with one script through the DOM harness and reports the time,
// for profiling the engine. Usage: dart run tool/script_bench.dart LIB.js
import 'dart:io';

import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';

void main(List<String> args) {
  final source = File(args[0]).readAsStringSync();
  final dom = DomHarness(
    '<html><head><script src="lib.js"></script></head>'
    '<body class="bg-gray-50"><header class="bg-white shadow"><div class="max-w-5xl mx-auto px-4 py-4 flex items-center justify-between"><h1 class="text-2xl font-bold">A</h1><nav class="space-x-6 text-sm"><a class="rounded-full bg-indigo-600 px-4 py-2 text-white">x</a></nav></div></header><section class="grid grid-cols-1 gap-6 md:grid-cols-3"><div class="rounded-xl p-6 shadow-md ring-1 ring-gray-200">b</div></section></body></html>',
    scripts: {'lib.js': source},
  );
  final profile = VmProfiler();
  dom.vm.profiler = profile;
  final watch = Stopwatch()..start();
  dom.load();
  stdout.writeln('load ${watch.elapsedMilliseconds} ms');
  for (var step = 0; step < 40; step++) {
    dom.advance(50);
  }
  stdout.writeln('settled ${watch.elapsedMilliseconds} ms');
  for (final report in dom.reports.take(3)) {
    stdout.writeln('report: ${report.split('\n').first}');
  }
  for (final line in profile.hot(14)) {
    stdout.writeln('  hot $line');
  }
  for (final line in profile.top(10)) {
    stdout.writeln('  $line');
  }
  stdout.writeln(
    'head: ${dom.run('result = document.head.innerHTML.length;')}',
  );
  if (args.length > 1) {
    File(args[1]).writeAsStringSync(
      dom.run('result = document.head.innerHTML;').toString(),
    );
  }
}
