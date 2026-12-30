// Draws pages to PNG files, to look at or compare:
//   PDFS=a.pdf,b.pdf OUT=dir PAGES=0,1 SCALE=1.5 flutter test tool/render_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_pdf/src/engine/engine_client.dart';
import 'package:fluffy_pdf/src/image/image_data.dart';
import 'package:fluffy_pdf/src/render/page_painter.dart';
import 'package:fluffy_pdf/src/render/page_picture.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final env = Platform.environment;
  final files = (env['PDFS'] ?? '').split(',');
  final out = env['OUT'] ?? '.';
  final pages = [
    for (final page in (env['PAGES'] ?? '0').split(',')) int.parse(page),
  ];
  final scale = double.parse(env['SCALE'] ?? '1.5');

  TestWidgetsFlutterBinding.ensureInitialized();
  for (final path in files) {
    test(path, () async {
      final client = EngineClient.instance;
      final name = path.split('/').last.replaceAll('.pdf', '');
      final clock = Stopwatch()..start();
      final document = await client.open((
        path: path,
        bytes: null,
        password: env['PASSWORD'] ?? '',
        firstPage: 0,
        viewWidth: 0,
        paper: 0,
        part: 0,
      ));
      final opened = clock.elapsedMicroseconds;
      for (final index in pages.where((page) => page < document.pageCount)) {
        clock.reset();
        final page = await client.page(document.handle, index, scale);
        final parsed = clock.elapsedMicroseconds;
        final glyphs = await GlyphImages.prepare(page.sprites, scale, page.ops);
        final images = <(int, int), DrawableImage>{};
        Future<void> load(int pattern, int i, double pixels) async {
          final data =
              page.ready[i] ??
              await client.image(
                document.handle,
                index,
                i,
                scale,
                pattern: pattern,
              );
          if (data == null) return;
          if (await prepareImage(
                data,
                eighthsFor(data.width, data.width / pixels * scale),
              )
              case final drawable?) {
            images[(pattern, i)] = drawable;
          }
        }

        for (final (i, slot) in page.images.indexed) {
          await load(-1, i, slot.pixelsPerPoint);
        }
        for (final (p, pattern) in page.ops.patterns.indexed) {
          for (final (i, slot) in pattern.images.indexed) {
            await load(p, i, slot.pixelsPerPoint);
          }
        }
        final decoded = clock.elapsedMicroseconds;
        final picture = recordPage(
          page.ops,
          glyphs,
          (pattern, i) => images[(pattern, i)],
          size: ui.Size(page.width, page.height),
          scale: scale,
        );
        final recorded = clock.elapsedMicroseconds;
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder)
          ..drawColor(const ui.Color(0xFFFFFFFF), ui.BlendMode.src)
          ..scale(scale)
          ..drawPicture(picture);
        final image = await recorder.endRecording().toImage(
          (page.width * scale - .001).ceil(),
          (page.height * scale - .001).ceil(),
        );
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File(
          '$out/$name-$index.png',
        ).writeAsBytesSync(png?.buffer.asUint8List() ?? []);
        stdout.writeln(
          '$name p$index open ${opened}us page ${parsed}us images ${decoded - parsed}us record ${recorded - decoded}us ops ${page.ops.ops.length} glyphs ${page.ops.glyphColors.length}',
        );
      }
      await client.close(document.handle);
    });
  }
}
