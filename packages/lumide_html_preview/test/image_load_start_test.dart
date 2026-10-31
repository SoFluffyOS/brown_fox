import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview/src/canvas/png_encoder.dart';
import 'package:path/path.dart' as p;

Uint8List _png(int width, int height) {
  final rgba = Uint8List(width * height * 4);
  for (var index = 0; index < rgba.length; index += 4) {
    rgba[index + 1] = 120;
    rgba[index + 3] = 255;
  }
  return encodePng(rgba, width, height);
}

/// Files from disk, counting the reads of each.
final class _CountingSources implements PreviewSources {
  final FileSystemSources _disk = FileSystemSources();
  final Map<String, int> reads = {};

  @override
  String? readText(String path) => _disk.readText(path);

  @override
  Uint8List? readBytes(String path) {
    final name = p.basename(path);
    reads[name] = (reads[name] ?? 0) + 1;
    return _disk.readBytes(path);
  }
}

void main() {
  testWidgets('a page read from disk starts loading its pictures as it is '
      'parsed, and layout only reads their sizes', (tester) async {
    final directory = Directory.systemTemp.createTempSync('fluffy_load');
    addTearDown(() => directory.deleteSync(recursive: true));
    File(p.join(directory.path, 'a.png')).writeAsBytesSync(_png(20, 10));
    File(p.join(directory.path, 'b.png')).writeAsBytesSync(_png(8, 8));
    final entry = p.join(directory.path, 'index.html');
    const html =
        '<p><img id="a" src="a.png"><img id="b" src="b.png" width="16" '
        'height="16"></p>';
    final sources = _CountingSources();
    await tester.runAsync(() async {
      final session = PreviewSession(
        sources: sources,
        host: RecordingPreviewHost(),
        entryPath: entry,
      );
      addTearDown(session.dispose);
      session.reload(html);
      // The files are read after the parse, before anything is laid out.
      expect(sources.reads, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(sources.reads, {'a.png': 1, 'b.png': 1});
      final document = session.document;
      document.pump(400, 300);
      expect(document.boxOf('a').width, 20);
      expect(document.boxOf('b').width, 16);
      expect(sources.reads, {'a.png': 1, 'b.png': 1});
    });
  });
}
