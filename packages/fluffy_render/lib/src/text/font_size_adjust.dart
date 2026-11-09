import 'dart:typed_data';

/// The `size-adjust` descriptor of `@font-face`, applied to a font's bytes:
/// its `head` table's units per em are divided by the factor, so every
/// glyph, advance and vertical metric the text engine reads from it comes
/// out scaled together, as Chrome scales a face.
abstract final class FontSizeAdjust {
  /// A copy of the TrueType or OpenType font [bytes] drawn [factor] times
  /// its size, or `null` when the font cannot be read or the factor does
  /// not change it.
  static Uint8List? scaled(Uint8List bytes, double factor) {
    if (factor <= 0 || factor == 1 || bytes.length < 12) return null;
    final head = _headOffset(bytes);
    if (head == null || head + 20 > bytes.length) return null;
    final copy = Uint8List.fromList(bytes);
    final data = ByteData.sublistView(copy);
    final unitsPerEm = data.getUint16(head + 18);
    if (unitsPerEm == 0) return null;
    // The format allows 16 to 16384 units per em.
    final adjusted = (unitsPerEm / factor).round().clamp(16, 16384);
    data.setUint16(head + 18, adjusted);
    return copy;
  }

  /// How much the vertical metrics of [bytes] read once [scaled] by
  /// [factor] fall short of [factor] times the font's own: units per em are
  /// a whole number, so 1000 units at 95% are written as 1053, and an
  /// ascent of 1020 units comes out 15.498px at 16px where Chrome's exact
  /// scale gives 15.504, which rounds to another pixel. The text engine's
  /// metrics of the scaled face times this are the exact ones; 1 when the
  /// factor changes nothing or the font cannot be read.
  static double metricScale(Uint8List bytes, double factor) {
    if (factor <= 0 || factor == 1 || bytes.length < 12) return 1;
    final head = _headOffset(bytes);
    if (head == null || head + 20 > bytes.length) return 1;
    final unitsPerEm = ByteData.sublistView(bytes).getUint16(head + 18);
    if (unitsPerEm == 0) return 1;
    final adjusted = (unitsPerEm / factor).round().clamp(16, 16384);
    return factor * adjusted / unitsPerEm;
  }

  static int? _headOffset(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    var start = 0;
    if (data.getUint32(0) == 0x74746366) {
      if (bytes.length < 16) return null;
      start = data.getUint32(12);
    }
    if (start + 12 > bytes.length) return null;
    final count = data.getUint16(start + 4);
    for (var index = 0; index < count; index++) {
      final record = start + 12 + index * 16;
      if (record + 16 > bytes.length) return null;
      if (data.getUint32(record) == 0x68656164) {
        return data.getUint32(record + 8);
      }
    }
    return null;
  }
}
