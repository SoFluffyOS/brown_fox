// The Dart side of tool/svg_fuzz.sh: draws mutations of the corpus files
// one after another in one process, as a long-running app draws thousands
// of pictures, and reports the ones that throw or take long.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pieces a mutation inserts: markup, references, numbers past any range,
/// lone surrogates and the like.
const List<String> junk = [
  '<', '>', '"', '&', ';', '/>', '</g>', '<g>', 'url(#', '#', 'e999', //
  'NaN', '-', '.', ' ', '\u0000', '\uD800', '%', '(', ')', ',', 'inherit',
  'calc(', 'var(--x)', '<!ENTITY', ']]>', '<![CDATA[', '--', "'",
  'xlink:href="#', 'id="', '1e38', '0', '1e3864',
];

/// [source] with one to four random cuts, insertions, deletions and copies.
String mutate(String source, math.Random random) {
  var text = source;
  final edits = 1 + random.nextInt(4);
  for (var edit = 0; edit < edits; edit++) {
    final at = random.nextInt(text.length + 1);
    switch (random.nextInt(4)) {
      case 0:
        text = text.substring(0, at);
      case 1:
        final piece = junk[random.nextInt(junk.length)];
        text = text.substring(0, at) + piece + text.substring(at);
      case 2:
        final end = math.min(text.length, at + random.nextInt(20));
        text = text.substring(0, at) + text.substring(end);
      default:
        final end = math.min(text.length, at + random.nextInt(30));
        final from = random.nextInt(text.length + 1);
        final to = math.min(text.length, from + random.nextInt(30));
        text =
            text.substring(0, at) +
            text.substring(from, to) +
            text.substring(end);
    }
  }
  return text;
}

void main() {
  test('fuzz', () async {
    final env = Platform.environment;
    final out = Directory(env['SVG_FUZZ_OUT'] ?? '/tmp/svg_fuzz')
      ..createSync(recursive: true);
    final seed = int.parse(env['SVG_FUZZ_SEED'] ?? '1');
    final count = int.parse(env['SVG_FUZZ_COUNT'] ?? '3000');
    await SvgFilterShaders.load();
    final resvg = Directory(env['RESVG_TESTS'] ?? '/nonexistent');
    final files =
        [
            for (final group in [
              'badges',
              'exports',
              'illustrations',
              'lumide_icons',
            ])
              ...Directory('tool/corpus/$group').listSync().whereType<File>(),
            if (resvg.existsSync())
              ...resvg.listSync(recursive: true).whereType<File>(),
          ].where((file) => file.path.endsWith('.svg')).toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    final random = math.Random(seed);
    final current = File('${out.path}/current.svg');
    final where = File('${out.path}/current.txt');
    var threw = 0;
    var slow = 0;
    final total = Stopwatch()..start();
    for (var index = 0; index < count; index++) {
      final file = files[random.nextInt(files.length)];
      final source = mutate(decodeSvgBytes(file.readAsBytesSync()), random);
      // Written before drawing, so a document that never returns is left
      // behind. One that freezes the text engine may have been poisoned by
      // an earlier one, which the earlier documents of the run show.
      current.writeAsStringSync(source);
      where.writeAsStringSync('$index ${file.path}');
      final watch = Stopwatch()..start();
      try {
        final image = SvgImage.parse(source);
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        image?.paint(canvas, const ui.Rect.fromLTWH(0, 0, 64, 64));
        final picture = recorder.endRecording();
        (await picture.toImage(64, 64)).dispose();
        picture.dispose();
      } on Object catch (error, stack) {
        threw++;
        final kept = File('${out.path}/threw_$index.svg')
          ..writeAsStringSync(source);
        stdout.writeln(
          'THREW $index ${file.path} -> ${kept.path}: '
          '${error.toString().split('\n').first}\n'
          '${stack.toString().split('\n').take(4).join('\n')}',
        );
      }
      if (watch.elapsedMilliseconds > 2000) {
        slow++;
        File('${out.path}/slow_$index.svg').writeAsStringSync(source);
        stdout.writeln(
          'SLOW $index ${watch.elapsedMilliseconds} ms ${file.path}',
        );
      }
    }
    stdout.writeln(
      'FUZZ seed $seed: $count documents, $threw threw, $slow slow, '
      '${total.elapsedMilliseconds} ms',
    );
    expect(threw, 0);
    expect(slow, 0);
  }, timeout: const Timeout(Duration(minutes: 60)));
}
