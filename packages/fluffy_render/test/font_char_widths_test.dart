import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// A font file of nothing but a `head` table with [unitsPerEm] and a glyph
/// box from [xMin] to [xMax], and an `OS/2` table with [average].
Uint8List _font({
  required int unitsPerEm,
  required int xMin,
  required int xMax,
  required int average,
}) {
  const headAt = 12 + 2 * 16;
  const os2At = headAt + 54;
  final data = ByteData(os2At + 96)
    ..setUint32(0, 0x00010000)
    ..setUint16(4, 2)
    ..setUint32(12, 0x68656164)
    ..setUint32(20, headAt)
    ..setUint32(24, 54)
    ..setUint32(28, 0x4F532F32)
    ..setUint32(36, os2At)
    ..setUint32(40, 96)
    ..setUint16(headAt + 18, unitsPerEm)
    ..setInt16(headAt + 36, xMin)
    ..setInt16(headAt + 40, xMax)
    ..setInt16(os2At + 2, average);
  return data.buffer.asUint8List();
}

void main() {
  test('the widths come from the font file in ems', () {
    final bytes = _font(
      unitsPerEm: 2048,
      xMin: -1114,
      xMax: 2666,
      average: 1187,
    );
    final widths = FontCharWidths.ofSfnt(bytes);
    expect(widths?.average, closeTo(0.5796, 0.0001));
    expect(widths?.widest, closeTo(1.8457, 0.0001));
  });

  test('a font with no average character gives none', () {
    final bytes = _font(unitsPerEm: 1000, xMin: 0, xMax: 1000, average: 0);
    expect(FontCharWidths.ofSfnt(bytes), isNull);
  });

  test('recorded widths win over the known ones and the fallback', () {
    final fonts = FontResolver();
    expect(fonts.charWidthsOf('Noto Sans').average, closeTo(0.577, 0.001));
    expect(fonts.charWidthsOf('Page Font'), FontCharWidths.fallback);
    fonts.setCharWidths('Page Font', (average: 0.5, widest: 2));
    expect(fonts.charWidthsOf('page font').widest, 2);
  });
}
