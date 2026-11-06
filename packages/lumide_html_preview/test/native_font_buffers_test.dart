import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/src/fonts/disk_font_file.dart';
import 'package:lumide_html_preview/src/fonts/native_font_buffers.dart';

double _width(String family) {
  final builder = ui.ParagraphBuilder(ui.ParagraphStyle(fontSize: 20))
    ..pushStyle(ui.TextStyle(fontSize: 20, fontFamily: family))
    ..addText('Wide words, 0123');
  final paragraph = builder.build()
    ..layout(const ui.ParagraphConstraints(width: 10000));
  final width = paragraph.maxIntrinsicWidth;
  paragraph.dispose();
  return width;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const path = '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf';
  final installed = File(path).existsSync();
  final buffers = NativeFontBuffers.forPlatform();

  test(
    'a face read into native memory draws as one read into the Dart heap, '
    'its buffer freed once the text engine has it',
    () {
      if (buffers == null) fail('no C library buffers on this platform');
      SystemFontFace face(String family) => SystemFontFace(
        path: path,
        index: 0,
        families: [family],
        coverage: CodepointCoverage('20-7e'),
      );
      final native = SystemFontLoader(
        open: DiskFontFile.open,
        buffers: buffers,
      );
      final heap = SystemFontLoader(open: DiskFontFile.open);
      expect(native.load(face('Native Probe')), isTrue);
      expect(heap.load(face('Heap Probe')), isTrue);
      expect(buffers.held, 0);
      expect(native.loadedBytes, File(path).lengthSync());
      expect(_width('NativeProbe'), _width('HeapProbe'));
      expect(_width('NativeProbe'), isNot(_width('Unknown Probe')));
      expect(native.xHeightOf('NativeProbe'), heap.xHeightOf('HeapProbe'));
    },
    skip: switch (installed) {
      true => false,
      false => 'Liberation Sans is not installed',
    },
  );
}
