import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// A font file of nothing but a `head` table with [unitsPerEm] and an
/// `OS/2` table of [version] with [xHeight].
Uint8List _font({
  required int unitsPerEm,
  required int version,
  required int xHeight,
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
    ..setUint16(os2At, version)
    ..setInt16(os2At + 86, xHeight);
  return data.buffer.asUint8List();
}

void main() {
  test('the x-height comes from the OS/2 table in ems', () {
    final bytes = _font(unitsPerEm: 2048, version: 4, xHeight: 1082);
    expect(FontXHeight.ofSfnt(bytes), closeTo(0.5283, 0.0001));
  });

  test('an OS/2 table too old to hold one gives none', () {
    final bytes = _font(unitsPerEm: 2048, version: 1, xHeight: 1082);
    expect(FontXHeight.ofSfnt(bytes), isNull);
  });

  test('a recorded x-height wins over the known ones and the fallback', () {
    final fonts = FontResolver();
    expect(fonts.xHeightOf('Liberation Sans'), closeTo(0.528, 0.001));
    expect(fonts.xHeightOf('Page Font'), FontXHeight.fallback);
    fonts.setXHeight('Page Font', 0.6);
    expect(fonts.xHeightOf('page font'), 0.6);
  });
}
