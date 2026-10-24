// Registers Liberation and DejaVu under the family names pages ask for, so a
// profile shapes real glyphs the way a desktop does instead of Ahem's boxes.
import 'dart:io';

import 'package:flutter/services.dart';

const _sans = '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf';
const _sansBold =
    '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf';
const _serif =
    '/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf';
const _serifBold =
    '/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf';
const _mono = '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf';
const _monoBold = '/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf';

const _families = <String, List<String>>{
  'serif': [_serif, _serifBold],
  'Times New Roman': [_serif, _serifBold],
  'Georgia': [_serif, _serifBold],
  'monospace': [_mono, _monoBold],
  'Courier New': [_mono, _monoBold],
  'Consolas': [_mono, _monoBold],
  'Menlo': [_mono, _monoBold],
  'ui-monospace': [_mono, _monoBold],
  'Arial': [_sans, _sansBold],
  'Helvetica': [_sans, _sansBold],
  'Helvetica Neue': [_sans, _sansBold],
  'Verdana': [_sans, _sansBold],
  'Tahoma': [_sans, _sansBold],
  'Trebuchet MS': [_sans, _sansBold],
  'Segoe UI': [_sans, _sansBold],
  'Roboto': [_sans, _sansBold],
  'Open Sans': [_sans, _sansBold],
  'Noto Sans': [_sans, _sansBold],
  'Inter': [_sans, _sansBold],
  'Lucida Grande': [_sans, _sansBold],
  'system-ui': [_sans, _sansBold],
  'sans-serif': [_sans, _sansBold],
};

/// Loads the stand-in fonts and returns how many families were added.
Future<int> loadRealFonts() async {
  var added = 0;
  for (final entry in _families.entries) {
    final files = [
      for (final path in entry.value)
        if (File(path).existsSync()) path,
    ];
    if (files.isEmpty) continue;
    final loader = FontLoader(entry.key);
    for (final path in files) {
      loader.addFont(
        Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
      );
    }
    await loader.load();
    added++;
  }
  return added;
}
