import 'dart:typed_data';

import 'package:fluffy_pdf/src/fonts/pdf_font.dart';

/// Turns text into the codes of a font, to write into a form field.
final class FieldFont {
  FieldFont(this.name, this.reference, this._font) {
    final limit = switch (_font.isComposite) {
      true => 0x10000,
      false => 256,
    };
    for (var code = 1; code < limit; code++) {
      final text = _font.text(code);
      if (text == null || text.isEmpty) continue;
      final rune = text.runes.first;
      // The first code is the usual one.
      if (text.runes.length == 1) _codes.putIfAbsent(rune, () => code);
    }
  }

  /// What the content of the field calls it.
  final String name;

  /// The font itself, or a reference to it.
  final Object? reference;
  final PdfFont _font;
  final Map<int, int> _codes = {};
  final ShownGlyphs _shown = ShownGlyphs();

  Uint8List _bytes(int code) => switch (_font.isComposite) {
    true => Uint8List.fromList([code >> 8, code & 255]),
    false => Uint8List.fromList([code]),
  };

  /// Whether the font has [rune]. Fonts in a file often only have the letters
  /// that were needed so far.
  bool _has(int rune) {
    if (rune == 0x20) return true;
    final code = _codes[rune];
    if (code == null) return false;
    // Without a program, a font of the system draws it.
    if (_font.program == null) return true;
    _font.show(_bytes(code), _shown);
    return _shown.length == 1 && _shown.glyphs[0] != 0;
  }

  bool canShow(String text) =>
      text.runes.every((rune) => rune == 10 || rune == 13 || _has(rune));

  /// The width of [text] at a size of one point.
  double widthOf(String text) {
    var sum = 0.0;
    for (final rune in text.runes) {
      final code = _codes[rune];
      if (code == null) {
        sum += 278;
        continue;
      }
      _font.show(_bytes(code), _shown);
      sum += _shown.widths[0];
    }
    return sum / 1000;
  }

  /// [text] as a string of a content stream. What the font lacks is left out.
  String encode(String text) {
    final out = StringBuffer('<');
    for (final rune in text.runes) {
      final code = _codes[rune];
      if (code == null) continue;
      for (final byte in _bytes(code)) {
        out.write(byte.toRadixString(16).padLeft(2, '0'));
      }
    }
    out.write('>');
    return out.toString();
  }
}
