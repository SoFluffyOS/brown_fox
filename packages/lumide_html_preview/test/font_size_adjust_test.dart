import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_size_adjust');
    for (final name in ['plain', 'small']) {
      File(p.join(directory.path, '$name.woff2')).writeAsBytesSync(
        File('test/fixtures/jetbrains-mono-cyrillic.woff2').readAsBytesSync(),
      );
    }
  });

  tearDown(() => directory.deleteSync(recursive: true));

  test(
    'a face with size-adjust draws its text that many times its size',
    () async {
      final session = PreviewSession(
        sources: FileSystemSources(),
        host: RecordingPreviewHost(),
        entryPath: p.join(directory.path, 'index.html'),
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
      );
      session.reload(
        '<html><head><style>'
        '@font-face { font-family: Plain; src: url(plain.woff2) }'
        '@font-face { font-family: Small; src: url(small.woff2); '
        'size-adjust: 50% }'
        'span { display: inline-block; font-size: 20px; line-height: 30px }'
        '</style></head><body>'
        '<span id="a" style="font-family: Plain">жжжж</span><br>'
        '<span id="b" style="font-family: Small">жжжж</span></body></html>',
      );
      session.document.pump(400, 300);
      for (var tries = 0; tries < 100; tries++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        session.document.pump(400, 300);
        final loaded = session.document.fonts
            .resolve('Small')
            .family
            ?.startsWith('fx');
        if (loaded ?? false) break;
      }
      session.document.pump(400, 300);
      final layout = session.document.layout;
      final plain = layout.borderBoxInDocument(session.document.byId('a'));
      final small = layout.borderBoxInDocument(session.document.byId('b'));
      expect(plain.width, greaterThan(0));
      expect(small.width, closeTo(plain.width / 2, 0.5));
      session.dispose();
    },
  );
}
