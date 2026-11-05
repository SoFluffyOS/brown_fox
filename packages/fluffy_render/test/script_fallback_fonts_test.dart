import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _fontFiles = {
  'LiberationSans': [
    '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf',
  ],
  'NotoSansArabic': [
    '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf',
  ],
  'NotoSansThai': ['/usr/share/fonts/truetype/noto/NotoSansThai-Regular.ttf'],
  'NotoSansDevanagari': [
    '/usr/share/fonts/truetype/noto/NotoSansDevanagari-Regular.ttf',
  ],
  'DejaVuSans': ['/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'],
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
      fallbacks: const [
        'NotoSansArabic',
        'NotoSansThai',
        'NotoSansDevanagari',
        'DejaVuSans',
      ],
    ),
  );
  document.extraSheets.add(
    'body { margin: 0; font: 16px sans-serif } div { width: 300px }',
  );
  document.loadString(html);
  document.pump(400, 600);
  return document;
}

/// With `line-height: normal`, text a script's own font draws makes the line
/// as tall as that font does, as it does in Chrome, which draws Arabic in
/// Noto Sans Arabic and not DejaVu Sans, a font before which the list puts
/// it (heights recorded by tool/line_probe.sh, pages scripts and arabic).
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

  test('a line of Arabic stands as tall as Noto Sans Arabic makes it', () {
    if (!_available) return markTestSkipped('the fonts are not installed');
    final document = _layout(
      '<div id="a">قهوة جميلة</div>'
      '<div id="b">Latin قهوة Latin</div>'
      '<div id="c" style="font-size:14px">قهوة جميلة</div>'
      '<div id="d" style="font-size:20px;line-height:1.5">قهوة جميلة</div>',
    );
    expect(document.boxOf('a').height, 34);
    expect(document.boxOf('b').height, 34);
    expect(document.boxOf('c').height, 29);
    expect(document.boxOf('d').height, 30);
  });

  test('every wrapped line of Arabic is that tall', () {
    if (!_available) return markTestSkipped('the fonts are not installed');
    final document = _layout(
      '<div id="a" style="width:140px">القهوة مشروب يُحضَّر من حبوب '
      'البن المحمصة والمطحونة</div>',
    );
    expect(document.boxOf('a').height, 34 * 3);
  });

  test('Thai and Devanagari lines take their own fonts', () {
    if (!_available) return markTestSkipped('the fonts are not installed');
    final document = _layout(
      '<div id="a">สวัสดีครับ</div><div id="b">नमस्ते दुनिया</div>'
      '<div id="c">Latin only</div>',
    );
    expect(document.boxOf('a').height, 24);
    expect(document.boxOf('b').height, 21);
    expect(document.boxOf('c').height, 18);
  });

  test('Arabic that may break anywhere is as wide at its widest as its '
      'letters joined', () {
    if (!_available) return markTestSkipped('the fonts are not installed');
    final document = _layout(
      '<span id="a" style="display:inline-block">المحتويات</span><br>'
      '<span id="b" style="display:inline-block;word-break:break-word">'
      'المحتويات</span><br>'
      '<span id="c" style="display:inline-block;overflow-wrap:anywhere">'
      'المحتويات</span>',
    );
    final joined = document.boxOf('a').width;
    expect(document.boxOf('b').width, joined);
    expect(document.boxOf('c').width, joined);
  });
}
