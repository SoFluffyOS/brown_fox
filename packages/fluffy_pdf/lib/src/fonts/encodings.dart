import 'package:fluffy_pdf/src/fonts/font_data.dart';
import 'package:fluffy_pdf/src/fonts/glyph_order_data.dart';

List<String> _names(String data) => [
  for (final name in data.split(' '))
    switch (name) {
      '-' => '',
      _ => name,
    },
];

final List<String> standardEncoding = _names(standardEncodingData);
final List<String> macRomanEncoding = _names(macRomanEncodingData);
final List<String> winAnsiEncoding = () {
  final names = _names(winAnsiEncodingData);
  // Codes without a character show a bullet, and two are extra spaces.
  for (var code = 0x7F; code < 256; code++) {
    if (names[code].isEmpty) names[code] = 'bullet';
  }
  names[0xA0] = 'space';
  names[0xAD] = 'hyphen';
  return names;
}();
final List<String> macExpertEncoding = _names(macExpertEncodingData);
final List<String> symbolEncoding = _names(symbolEncodingData);
final List<String> dingbatEncoding = _names(dingbatEncodingData);

Map<int, String> _glyphRuns(String data) {
  final numbers = [
    for (final part in data.split(' ')) int.parse(part, radix: 16),
  ];
  return {
    for (var i = 0; i + 2 < numbers.length; i += 3)
      for (var n = 0; n < numbers[i + 2]; n++)
        numbers[i] + n: String.fromCharCode(numbers[i + 1] + n),
  };
}

final Map<int, String> _usualGlyphs = _glyphRuns(glyphOrderData);
final Map<int, String> _blackGlyphs = {
  for (var glyph = 0; glyph < 172; glyph++) glyph: ?_usualGlyphs[glyph],
  ..._glyphRuns(blackGlyphData),
};
final Map<int, String> _trebuchetGlyphs = {
  for (final (glyph, name) in macGlyphNames.indexed)
    glyph: ?unicodeOfGlyph(name),
  ..._glyphRuns(trebuchetGlyphData),
};
final Map<int, String> _calibriGlyphs = _glyphRuns(calibriGlyphData);

/// The characters of the glyphs of the font called [name] by their number, for
/// text in a font that is not there.
///
/// Arial, Times New Roman and Courier New agree on them, and most other fonts
/// of Windows on the first hundreds.
Map<int, String> glyphsOfFont(String name) => switch (name.toLowerCase()) {
  final text when text.startsWith('trebuchet') => _trebuchetGlyphs,
  final text when text.startsWith('calibri') => _calibriGlyphs,
  final text when text.contains('black') => _blackGlyphs,
  _ => _usualGlyphs,
};

/// Glyph names by their index in TrueType's own order.
final List<String> macGlyphNames = _names(macGlyphData);

final Map<String, String> _unicodes = () {
  final parts = glyphNameData.split(' ');
  return {
    for (var i = 0; i + 1 < parts.length; i += 2)
      parts[i]: String.fromCharCodes([
        for (final code in parts[i + 1].split('_')) int.parse(code, radix: 16),
      ]),
  };
}();

/// The text that the glyph called [name] stands for, or null.
String? unicodeOfGlyph(String name) {
  final known = _unicodes[name];
  if (known != null) return known;
  final dot = name.indexOf('.');
  if (dot > 0) return unicodeOfGlyph(name.substring(0, dot));
  if (name.startsWith('uni') && name.length >= 7) {
    final code = int.tryParse(name.substring(3, 7), radix: 16);
    if (code != null) return String.fromCharCode(code);
  }
  if (name.startsWith('u') && name.length >= 5 && name.length <= 7) {
    final code = int.tryParse(name.substring(1), radix: 16);
    if (code != null && code <= 0x10FFFF) return String.fromCharCode(code);
  }
  return null;
}

final Map<String, List<double>> _latinWidths = () {
  final parts = latinWidthData.split(' ');
  return {
    for (var i = 0; i + 6 < parts.length; i += 7)
      parts[i]: [for (var n = 1; n <= 6; n++) double.parse(parts[i + n])],
  };
}();

Map<String, double> _single(String data) {
  final parts = data.split(' ');
  return {
    for (var i = 0; i + 1 < parts.length; i += 2)
      parts[i]: double.parse(parts[i + 1]),
  };
}

final Map<String, double> _symbolWidths = _single(symbolWidthData);
final Map<String, double> _dingbatWidths = _single(dingbatWidthData);

/// The families that every PDF reader has to have.
enum StandardFamily { sans, serif, mono, symbol, dingbats }

/// One of the 14 fonts a file can use without embedding them.
typedef StandardFont = ({StandardFamily family, bool isBold, bool isItalic});

/// The width of the glyph called [name] in [font], or null.
double? standardWidth(StandardFont font, String name) => switch (font.family) {
  StandardFamily.mono => 600,
  StandardFamily.symbol => _symbolWidths[name],
  StandardFamily.dingbats => _dingbatWidths[name],
  StandardFamily.sans =>
    _latinWidths[name]?[switch (font.isBold) {
      true => 1,
      false => 0,
    }],
  // Times, Times Bold, Times Italic and Times Bold Italic.
  StandardFamily.serif =>
    _latinWidths[name]?[2 +
        switch ((font.isBold, font.isItalic)) {
          (false, false) => 0,
          (true, false) => 1,
          (false, true) => 2,
          (true, true) => 3,
        }],
};

/// What PDF calls [font].
String standardFontName(StandardFont font) => switch (font.family) {
  StandardFamily.symbol => 'Symbol',
  StandardFamily.dingbats => 'ZapfDingbats',
  StandardFamily.serif => switch ((font.isBold, font.isItalic)) {
    (false, false) => 'Times-Roman',
    (true, false) => 'Times-Bold',
    (false, true) => 'Times-Italic',
    (true, true) => 'Times-BoldItalic',
  },
  _ => () {
    final name = switch (font.family) {
      StandardFamily.mono => 'Courier',
      _ => 'Helvetica',
    };
    return switch ((font.isBold, font.isItalic)) {
      (false, false) => name,
      (true, false) => '$name-Bold',
      (false, true) => '$name-Oblique',
      (true, true) => '$name-BoldOblique',
    };
  }(),
};

/// The standard font closest to one called [name], whatever its foundry
/// calls it. [flags] are those of its descriptor.
StandardFont standardFontFor(String name, int flags) {
  final plus = name.indexOf('+');
  final base = switch (plus) {
    6 => name.substring(7),
    _ => name,
  }.toLowerCase();
  final isBold =
      base.contains('bold') ||
      base.contains('black') ||
      base.contains('heavy') ||
      base.contains('demi') ||
      base.contains('impact') ||
      base.endsWith(',b') ||
      flags & 0x40000 != 0;
  final isItalic =
      base.contains('italic') || base.contains('oblique') || flags & 0x40 != 0;
  final family = switch (base) {
    final text when text.startsWith('symbol') => StandardFamily.symbol,
    final text when text.contains('dingbat') => StandardFamily.dingbats,
    final text
        when text.contains('courier') ||
            text.contains('mono') ||
            text.contains('consol') ||
            text.contains('menlo') =>
      StandardFamily.mono,
    final text
        when text.contains('sans') ||
            text.contains('helvetica') ||
            text.contains('arial') ||
            text.contains('verdana') ||
            text.contains('calibri') ||
            text.contains('tahoma') =>
      StandardFamily.sans,
    final text
        when text.contains('times') ||
            text.contains('serif') ||
            text.contains('georgia') ||
            text.contains('garamond') ||
            text.contains('palatino') ||
            text.contains('bookman') ||
            text.contains('schoolbook') ||
            text.contains('cambria') ||
            text.contains('minion') ||
            text.contains('roman') =>
      StandardFamily.serif,
    _ when flags & 1 != 0 => StandardFamily.mono,
    _ when flags & 2 != 0 => StandardFamily.serif,
    _ => StandardFamily.sans,
  };
  return (family: family, isBold: isBold, isItalic: isItalic);
}
