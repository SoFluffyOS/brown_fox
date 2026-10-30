// The fonts the compare tools draw pages with: the app's own resolver, over
// a recording of what fontconfig answered on the machine Chrome's
// screenshots come from (tool/record_fonts_test.dart makes it).
import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

/// Where the recording is, from the package.
const String shotFontsPath = 'tool/fonts/fontconfig.txt.gz';

PlatformFonts? _fonts;

/// The recorded fonts, read once per process: the text engine keeps every
/// face it was given.
PlatformFonts shotPlatformFonts() => _fonts ??= SystemFonts.recorded(
  utf8.decode(gzip.decode(File(shotFontsPath).readAsBytesSync())),
);

/// A resolver that picks fonts as the app does, from the recording.
FontResolver shotFontResolver() =>
    FontResolver()..usePlatformFonts(shotPlatformFonts());
