import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _fontFiles = {
  'Liberation Sans': [
    '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf',
  ],
  'Noto Sans CJK': ['/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc'],
};

final _available = _fontFiles.values.every(
  (files) => files.every((path) => File(path).existsSync()),
);

FluffyDocument _layout(String html) {
  final document = FluffyDocument(
    fonts: FontResolver(
      sansSerif: 'Liberation Sans',
      serif: 'Liberation Sans',
      monospace: 'Liberation Sans',
      fallbacks: const ['Noto Sans CJK'],
    ),
  );
  document.extraSheets.add(
    'body { margin: 0; font: 16px sans-serif } div { width: 300px }',
  );
  document.loadString(html);
  document.pump(400, 600);
  return document;
}

/// With `line-height: normal`, a line holding text another font draws is as
/// tall as that font makes it, as Chrome unites the fonts a text box used:
/// at 16px, Liberation Sans makes 14 + 3 + 1 and Noto Sans CJK 19 + 5.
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

  test('a line of CJK text in a Latin font stands as tall as the CJK font '
      'makes it', () {
    if (!_available) return markTestSkipped('the fonts are not installed');
    final document = _layout(
      '<div id="a">Latin only</div><div id="b">Latin 中文字'
      '</div><div id="c">Latin <span>中文</span> text</div>'
      '<div id="d" style="font-size:20px">Latin 中文字</div>',
    );
    expect(document.boxOf('a').height, 18);
    expect(document.boxOf('b').height, 24);
    expect(document.boxOf('c').height, 24);
    expect(document.boxOf('d').height, 29);
  });

  test('every line with such text is lifted, and only those', () {
    if (!_available) return markTestSkipped('the fonts are not installed');
    final document = _layout(
      '<div id="a">aaaa<br>aaaa<br>中文<br>aaaa</div>',
    );
    // Three lines of Latin and one with CJK text.
    expect(document.boxOf('a').height, 18 * 3 + 24);
  });

  test('a line height set keeps the line as tall as it says', () {
    if (!_available) return markTestSkipped('the fonts are not installed');
    final document = _layout(
      '<div id="a" style="line-height:1.2">Latin 中文字</div>'
      '<div id="b">Latin <span style="line-height:1">中文</span>'
      ' text</div>',
    );
    expect(document.boxOf('a').height, 19.1875);
    expect(document.boxOf('b').height, 18);
  });
}
