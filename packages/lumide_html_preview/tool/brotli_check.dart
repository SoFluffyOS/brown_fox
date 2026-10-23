// Decodes every `*.br` in a folder and compares it with the matching
// `*.orig` file (the name before the first underscore or dot).
// Usage: dart run tool/brotli_check.dart DIR
import 'dart:io';

import 'package:lumide_html_preview/src/fonts/brotli_decoder.dart';

void main(List<String> args) {
  final directory = Directory(args[0]);
  var failed = 0;
  var total = 0;
  for (final file in directory.listSync().whereType<File>()) {
    if (!file.path.endsWith('.br')) continue;
    final name = file.uri.pathSegments.last;
    final base = name.split(RegExp(r'[_.]')).first;
    final expected = File('${directory.path}/$base.orig').readAsBytesSync();
    total++;
    final watch = Stopwatch()..start();
    try {
      final actual = brotliDecode(file.readAsBytesSync());
      var same = actual.length == expected.length;
      for (var index = 0; same && index < actual.length; index++) {
        same = actual[index] == expected[index];
      }
      if (!same) {
        failed++;
        stdout.writeln(
          'MISMATCH $name (${actual.length} vs ${expected.length})',
        );
      }
    } on Object catch (error) {
      failed++;
      stdout.writeln('ERROR $name $error');
    }
    watch.stop();
  }
  stdout.writeln('$total streams, $failed failed');
}
