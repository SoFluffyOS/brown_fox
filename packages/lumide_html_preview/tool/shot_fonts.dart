// The fonts the compare tools give the engine: the files Chrome shapes the
// same pages with on this machine, under the families it resolves them to.
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/services.dart';

const _fontFiles = {
  'NotoSans': [
    '/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf',
    '/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf',
    '/usr/share/fonts/truetype/noto/NotoSans-Italic.ttf',
    '/usr/share/fonts/truetype/noto/NotoSans-BoldItalic.ttf',
  ],
  'LiberationSerif': [
    '/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSerif-Italic.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSerif-BoldItalic.ttf',
  ],
  'DejaVuMono': [
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf',
  ],
  'LiberationSans': [
    '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSans-Italic.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSans-BoldItalic.ttf',
  ],
  'LiberationMono': [
    '/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationMono-Bold.ttf',
  ],
  'NotoEmoji': ['/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf'],
  'NotoSansDisplay': [
    '/usr/share/fonts/truetype/noto/NotoSansDisplay-Regular.ttf',
    '/usr/share/fonts/truetype/noto/NotoSansDisplay-Bold.ttf',
    '/usr/share/fonts/truetype/noto/NotoSansDisplay-Italic.ttf',
    '/usr/share/fonts/truetype/noto/NotoSansDisplay-BoldItalic.ttf',
  ],
  // Chrome's fallback for Chinese, Japanese and Korean text.
  'NotoSansCJK': ['/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc'],
  // Chrome's fallback for symbols the other fonts lack, such as arrows.
  'DejaVuSans': [
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',
  ],
};

/// Loads the fonts Chrome shapes the compared pages with on this machine.
Future<void> loadShotFonts() async {
  for (final entry in _fontFiles.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      final file = File(path);
      if (!file.existsSync()) continue;
      final bytes = file.readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}

/// The families Chrome resolves generic and named fonts to here.
FontResolver shotFontResolver() => FontResolver(
  sansSerif: 'LiberationSans',
  systemUi: 'NotoSans',
  serif: 'LiberationSerif',
  monospace: 'DejaVuMono',
  fallbacks: const [
    'NotoSans',
    'NotoEmoji',
    'DejaVuSans',
    'NotoSansCJK',
  ],
  aliases: const {
    'arial': 'LiberationSans',
    'helvetica': 'LiberationSans',
    'liberation sans': 'LiberationSans',
    'liberation serif': 'LiberationSerif',
    'times new roman': 'LiberationSerif',
    'times': 'LiberationSerif',
    'courier new': 'LiberationMono',
    'courier': 'LiberationMono',
    'liberation mono': 'LiberationMono',
    'dejavu sans mono': 'DejaVuMono',
    'noto sans': 'NotoSans',
    'noto sans display': 'NotoSansDisplay',
    'dejavu sans': 'DejaVuSans',
    'noto sans cjk jp': 'NotoSansCJK',
    'noto sans cjk sc': 'NotoSansCJK',
    'noto sans cjk tc': 'NotoSansCJK',
    'noto sans cjk kr': 'NotoSansCJK',
  },
  installed: const {
    'notosans',
    'liberationsans',
    'liberationserif',
    'dejavumono',
    'notosansdisplay',
    'dejavusans',
    'notosanscjk',
  },
);
