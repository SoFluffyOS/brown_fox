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
  // Installed here, so a page that names Ubuntu in a font stack gets it, as in
  // Chrome, which draws the stack's other names in it only when it is missing.
  'Ubuntu': [
    '/usr/share/fonts/truetype/ubuntu/Ubuntu[wdth,wght].ttf',
    '/usr/share/fonts/truetype/ubuntu/Ubuntu-Italic[wdth,wght].ttf',
  ],
  'UbuntuMono': [
    '/usr/share/fonts/truetype/ubuntu/UbuntuMono-R.ttf',
    '/usr/share/fonts/truetype/ubuntu/UbuntuMono-B.ttf',
    '/usr/share/fonts/truetype/ubuntu/UbuntuMono-RI.ttf',
    '/usr/share/fonts/truetype/ubuntu/UbuntuMono-BI.ttf',
  ],
  // Chrome's fallback for Chinese, Japanese and Korean text.
  'NotoSansCJK': ['/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc'],
  // Chrome's fallback for each script that has a Noto font here; Arabic
  // text is drawn in Noto Sans Arabic, not DejaVu Sans, which also covers it.
  'NotoSansArabic': [
    '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf',
  ],
  // A page that names it, as Wikipedia's Arabic pages do.
  'NotoNaskhArabic': [
    '/usr/share/fonts/truetype/noto/NotoNaskhArabic-Regular.ttf',
  ],
  'NotoSansThai': ['/usr/share/fonts/truetype/noto/NotoSansThai-Regular.ttf'],
  'NotoSansDevanagari': [
    '/usr/share/fonts/truetype/noto/NotoSansDevanagari-Regular.ttf',
  ],
  'NotoSansBengali': [
    '/usr/share/fonts/truetype/noto/NotoSansBengali-Regular.ttf',
  ],
  'NotoSansTamil': ['/usr/share/fonts/truetype/noto/NotoSansTamil-Regular.ttf'],
  'NotoSansTelugu': [
    '/usr/share/fonts/truetype/noto/NotoSansTelugu-Regular.ttf',
  ],
  'NotoSansGujarati': [
    '/usr/share/fonts/truetype/noto/NotoSansGujarati-Regular.ttf',
  ],
  'NotoSansKannada': [
    '/usr/share/fonts/truetype/noto/NotoSansKannada-Regular.ttf',
  ],
  'NotoSansMalayalam': [
    '/usr/share/fonts/truetype/noto/NotoSansMalayalam-Regular.ttf',
  ],
  'NotoSansKhmer': ['/usr/share/fonts/truetype/noto/NotoSansKhmer-Regular.ttf'],
  'NotoSansLao': ['/usr/share/fonts/truetype/noto/NotoSansLao-Regular.ttf'],
  'NotoSansMyanmar': [
    '/usr/share/fonts/truetype/noto/NotoSansMyanmar-Regular.ttf',
  ],
  'NotoSansSinhala': [
    '/usr/share/fonts/truetype/noto/NotoSansSinhala-Regular.ttf',
  ],
  'NotoSansEthiopic': [
    '/usr/share/fonts/truetype/noto/NotoSansEthiopic-Regular.ttf',
  ],
  'NotoSerifTibetan': [
    '/usr/share/fonts/truetype/noto/NotoSerifTibetan-Regular.ttf',
  ],
  'NotoSansMongolian': [
    '/usr/share/fonts/truetype/noto/NotoSansMongolian-Regular.ttf',
  ],
  'NotoSansGeorgian': [
    '/usr/share/fonts/truetype/noto/NotoSansGeorgian-Regular.ttf',
  ],
  'NotoSansArmenian': [
    '/usr/share/fonts/truetype/noto/NotoSansArmenian-Regular.ttf',
  ],
  'NotoSansGurmukhi': [
    '/usr/share/fonts/truetype/noto/NotoSansGurmukhi-Regular.ttf',
  ],
  'NotoSansOriya': ['/usr/share/fonts/truetype/noto/NotoSansOriya-Regular.ttf'],
  'NotoSansSyriac': [
    '/usr/share/fonts/truetype/noto/NotoSansSyriac-Regular.ttf',
  ],
  'NotoSansThaana': [
    '/usr/share/fonts/truetype/noto/NotoSansThaana-Regular.ttf',
  ],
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
    'NotoSansArabic',
    'NotoSansThai',
    'NotoSansDevanagari',
    'NotoSansBengali',
    'NotoSansTamil',
    'NotoSansTelugu',
    'NotoSansGujarati',
    'NotoSansKannada',
    'NotoSansMalayalam',
    'NotoSansKhmer',
    'NotoSansLao',
    'NotoSansMyanmar',
    'NotoSansSinhala',
    'NotoSansEthiopic',
    'NotoSerifTibetan',
    'NotoSansMongolian',
    'NotoSansGeorgian',
    'NotoSansArmenian',
    'NotoSansGurmukhi',
    'NotoSansOriya',
    'NotoSansSyriac',
    'NotoSansThaana',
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
    'ubuntu': 'Ubuntu',
    'ubuntu mono': 'UbuntuMono',
    'noto sans arabic': 'NotoSansArabic',
    'noto naskh arabic': 'NotoNaskhArabic',
    'noto sans thai': 'NotoSansThai',
    'noto sans devanagari': 'NotoSansDevanagari',
    'noto sans bengali': 'NotoSansBengali',
    'noto sans tamil': 'NotoSansTamil',
    'noto sans telugu': 'NotoSansTelugu',
    'noto sans gujarati': 'NotoSansGujarati',
    'noto sans kannada': 'NotoSansKannada',
    'noto sans malayalam': 'NotoSansMalayalam',
    'noto sans khmer': 'NotoSansKhmer',
    'noto sans lao': 'NotoSansLao',
    'noto sans myanmar': 'NotoSansMyanmar',
    'noto sans sinhala': 'NotoSansSinhala',
    'noto sans ethiopic': 'NotoSansEthiopic',
    'noto serif tibetan': 'NotoSerifTibetan',
    'noto sans mongolian': 'NotoSansMongolian',
    'noto sans georgian': 'NotoSansGeorgian',
    'noto sans armenian': 'NotoSansArmenian',
    'noto sans gurmukhi': 'NotoSansGurmukhi',
    'noto sans oriya': 'NotoSansOriya',
    'noto sans syriac': 'NotoSansSyriac',
    'noto sans thaana': 'NotoSansThaana',
  },
  installed: const {
    'notosans',
    'liberationsans',
    'liberationserif',
    'dejavumono',
    'notosansdisplay',
    'dejavusans',
    'notosanscjk',
    'ubuntu',
    'ubuntumono',
    'notosansarabic',
    'notonaskharabic',
    'notosansthai',
    'notosansdevanagari',
    'notosansbengali',
    'notosanstamil',
    'notosanstelugu',
    'notosansgujarati',
    'notosanskannada',
    'notosansmalayalam',
    'notosanskhmer',
    'notosanslao',
    'notosansmyanmar',
    'notosanssinhala',
    'notosansethiopic',
    'notoseriftibetan',
    'notosansmongolian',
    'notosansgeorgian',
    'notosansarmenian',
    'notosansgurmukhi',
    'notosansoriya',
    'notosanssyriac',
    'notosansthaana',
  },
);
