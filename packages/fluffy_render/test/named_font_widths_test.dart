import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _fontFiles = {
  'LiberationSans': [
    '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf',
  ],
  'Ubuntu': ['/usr/share/fonts/truetype/ubuntu/Ubuntu[wdth,wght].ttf'],
};

final _available = _fontFiles.values.every(
  (files) => files.every((path) => File(path).existsSync()),
);

FluffyDocument _layout(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(
      sansSerif: 'LiberationSans',
      serif: 'LiberationSans',
      monospace: 'LiberationSans',
      aliases: const {'ubuntu': 'Ubuntu', 'liberation sans': 'LiberationSans'},
      installed: const {'ubuntu', 'liberationsans'},
    ),
  );
  document.extraSheets.add(
    'body { margin: 0; font: 15px sans-serif } '
    'span { display: inline-block; '
    'font-family: -apple-system, "Segoe UI", Roboto, Ubuntu, sans-serif }',
  );
  document.loadString(html);
  document.pump(800, 600);
  return document;
}

/// A page that names a font the machine has gets it, after the names of fonts
/// it lacks in the list, as in Chrome, which draws a DataTables page in
/// Ubuntu. Widths are Chrome's (tool/line_probe.sh, page ubuntu).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    if (!_available) return;
    for (final MapEntry(key: family, value: files) in _fontFiles.entries) {
      final loader = FontLoader(family);
      for (final path in files) {
        loader.addFont(
          Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
        );
      }
      await loader.load();
    }
  });

  test(
    'text in a stack that ends with Ubuntu is as wide as Ubuntu sets it',
    () {
      if (!_available) return markTestSkipped('the fonts are not installed');
      final document = _layout(
        '<span id="a">Plus</span> <span id="b">Manual</span> '
        '<span id="c">Examples</span>',
      );
      expect(document.boxOf('a').width, closeTo(27.984, 0.1));
      expect(document.boxOf('b').width, closeTo(49.516, 0.1));
      expect(document.boxOf('c').width, closeTo(64.25, 0.1));
    },
  );

  test('a weight of 500 is the font Medium', () {
    if (!_available) return markTestSkipped('the fonts are not installed');
    final document = _layout(
      '<span id="a" style="font-weight:500;font-size:14px">Manual</span>'
      '<span id="b" style="font-weight:500;font-size:14px">Community</span>',
    );
    expect(document.boxOf('a').width, closeTo(47.125, 0.1));
    expect(document.boxOf('b').width, closeTo(73.734, 0.1));
  });
}
