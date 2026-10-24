import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview/src/canvas/png_encoder.dart';
import 'package:path/path.dart' as p;

Uint8List _solid(int width, int height) {
  final rgba = Uint8List(width * height * 4);
  for (var index = 0; index < rgba.length; index += 4) {
    rgba[index] = 200;
    rgba[index + 3] = 255;
  }
  return rgba;
}

void main() {
  testWidgets('decoded pixels stay under the budget and come back on demand', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('fluffy_images');
    addTearDown(() => directory.deleteSync(recursive: true));
    for (var index = 0; index < 6; index++) {
      File(p.join(directory.path, 'i$index.png')).writeAsBytesSync(
        encodePng(_solid(100, 100), 100, 100),
      );
    }
    var loaded = 0;
    var redecoded = 0;
    final images = PreviewImages(
      sources: FileSystemSources(),
      resolver: PathResolver(p.join(directory.path, 'index.html')),
      onLoaded: () => loaded++,
      onRedecoded: () => redecoded++,
      maxDecodedBytes: 100 * 100 * 4 * 3,
      keepFor: Duration.zero,
    );
    await tester.runAsync(() async {
      for (var index = 0; index < 6; index++) {
        final source = 'i$index.png';
        images.imageForUrl(source);
        await images.whenLoaded(source);
      }
      expect(images.decodedBytes, lessThanOrEqualTo(100 * 100 * 4 * 3));
      expect(loaded, 6);
      // The first picture was dropped; asking again decodes it again.
      const first = 'i0.png';
      expect(images.imageForUrl(first), isNull);
      await images.whenLoaded(first);
      expect(images.imageForUrl(first), isNotNull);
      expect(redecoded, 1);
      expect(images.decodedBytes, lessThanOrEqualTo(100 * 100 * 4 * 3));
    });
    images.dispose();
  });
}
