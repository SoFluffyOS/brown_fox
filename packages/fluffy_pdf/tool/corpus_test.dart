// Draws the first page of many files, to find the ones that fail:
//   LIST=files.txt OUT=dir WIDTH=800 LOG=log.txt flutter test tool/corpus_test.dart
// FONTS says which files to use for the fonts of the system, as JSON: a list
// of paths for each family.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final env = Platform.environment;
  final out = env['OUT'] ?? '.';
  final width = int.parse(env['WIDTH'] ?? '800');
  final log = File(env['LOG'] ?? 'corpus.log').openSync(mode: FileMode.append);

  TestWidgetsFlutterBinding.ensureInitialized();
  test('corpus', () async {
    // The font of the tests has only boxes.
    final fonts = jsonDecode(env['FONTS'] ?? '{}') as Map<String, Object?>;
    for (final MapEntry(key: family, value: paths) in fonts.entries) {
      if (paths is! List<Object?>) continue;
      for (final path in paths.whereType<String>()) {
        final bytes = File(path).readAsBytesSync();
        await ui.loadFontFromList(bytes, fontFamily: family);
      }
    }
    for (final path in File(env['LIST'] ?? '').readAsLinesSync()) {
      final name = path.split('/').last.replaceAll('.pdf', '');
      log.writeStringSync('START $name\n');
      final clock = Stopwatch()..start();
      // The engine cannot be stopped, so the process ends with the file that
      // takes forever. Whoever started it goes on after that.
      final alarm = Timer(const Duration(seconds: 12), () {
        log.writeStringSync('HANG $name\n');
        exit(3);
      });
      try {
        final document = await PdfDocument.open(PdfSourceRef.file(path));
        final image = await document.render(0, width: width);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$out/$name.png').writeAsBytesSync(
          png?.buffer.asUint8List() ?? const [],
        );
        image.dispose();
        await document.close();
        log.writeStringSync('OK $name ${clock.elapsedMilliseconds}\n');
      } on Object catch (error) {
        final line = '$error'.replaceAll('\n', ' ');
        log.writeStringSync('FAIL $name $line\n');
      }
      alarm.cancel();
    }
  }, timeout: Timeout.none);
}
