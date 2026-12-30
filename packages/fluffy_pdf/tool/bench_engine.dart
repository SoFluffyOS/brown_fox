// Times the engine without Flutter:
//   dart compile exe tool/bench_engine.dart -o bench && ./bench file.pdf ...
import 'dart:io';

import 'package:fluffy_pdf/src/content/interpreter.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/engine/pdf_engine_core.dart';
import 'package:fluffy_pdf/src/filters/stream_decoder.dart';
import 'package:fluffy_pdf/src/raster/page_rasterizer.dart';
import 'package:fluffy_pdf/src/syntax/file_source.dart';
import 'package:fluffy_pdf/src/syntax/lexer.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

void main(List<String> files) {
  for (final path in files) {
    final watch = Stopwatch()..start();
    final document = EngineDocument(
      openFileSource(path),
      StandardFonts(),
      const [],
    );
    stdout.writeln(
      '${path.split('/').last} open ${watch.elapsedMicroseconds} us',
    );
    for (var round = 0; round < 6; round++) {
      final page = document.pages[round % 2];
      if (page == null) continue;
      watch.reset();
      final contents = page.dict['Contents'];
      final bytes = switch (contents) {
        final PdfStream stream => decodeStream(stream).bytes,
        final List<Object?> parts => decodeStream(
          document.file.resolve(parts.first)! as PdfStream,
        ).bytes,
        _ => throw StateError('no contents'),
      };
      final inflated = watch.elapsedMicroseconds;
      watch.reset();
      final lexer = Lexer(bytes, 0);
      var tokens = 0;
      while (lexer.next() != Token.end) {
        tokens++;
      }
      final lexed = watch.elapsedMicroseconds;
      watch.reset();
      final interpreter = ContentInterpreter(
        fonts: document,
        resolver: document.file,
      )..setBaseMatrix(page.matrix);
      interpreter.run(bytes, page.resources);
      final ran = watch.elapsedMicroseconds;
      watch.reset();
      final list = interpreter.out.build();
      final built = watch.elapsedMicroseconds;
      final ready = document.page(round % 2, 1080 / page.width);
      if (ready is PageContent && canRasterize(ready.ops.ops)) {
        for (final scale in [1080 / page.width, 2700 / page.width]) {
          watch.reset();
          final height = (page.height * scale).ceil().clamp(1, 2400);
          final pixels = PageRasterizer().draw(
            ready.ops,
            ready.sprites,
            scale,
            0,
            0,
            1080,
            height,
            0xFFFFFFFF,
          );
          stdout.writeln(
            '    raster x${scale.toStringAsFixed(2)} ${watch.elapsedMicroseconds} us',
          );
          final out = Platform.environment['OUT'];
          if (out != null) {
            File(
              '$out/raster-${scale.toStringAsFixed(2)}.ppm',
            ).writeAsBytesSync([
              ...'P6 1080 $height 255\n'.codeUnits,
              for (var i = 0; i < pixels.length; i += 4) ...[
                pixels[i],
                pixels[i + 1],
                pixels[i + 2],
              ],
            ]);
          }
        }
      }
      stdout.writeln(
        '  inflate $inflated (${bytes.length ~/ 1024} KB)  lex $lexed ($tokens tokens)  '
        'run $ran  build $built  ops ${list.ops.length} verbs ${list.verbs.length}',
      );
    }
  }
}
