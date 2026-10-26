import 'dart:typed_data';

/// The x-height of fonts, in ems, which `vertical-align: middle` centres
/// boxes on. Text engines do not report it, so it is read from a font's
/// `OS/2` table when its bytes are at hand, and known for the fonts pages
/// fall back to.
abstract final class FontXHeight {
  /// What a font with no known x-height is taken to have.
  static const double fallback = 0.5;

  /// X-heights of common families, by name without spaces in lower case,
  /// from their `OS/2` tables or, without one there, their `x`, exactly:
  /// half of one is rounded to a sixty-fourth of a pixel.
  static const Map<String, double> known = {
    'ahem': 0.8,
    'liberationsans': 1082 / 2048,
    'liberationmono': 1082 / 2048,
    'liberationserif': 940 / 2048,
    'dejavusans': 1120 / 2048,
    'dejavusansmono': 1120 / 2048,
    'notosans': 536 / 1000,
    'notosansdisplay': 536 / 1000,
    'notoserif': 536 / 1000,
    'notosansmono': 536 / 1000,
  };

  /// The key [family] is known by.
  static String keyOf(String family) =>
      family.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');

  /// The x-height of the TrueType or OpenType font [bytes] in ems, or `null`
  /// when its `OS/2` table does not give one.
  static double? ofSfnt(Uint8List bytes) {
    if (bytes.length < 12) return null;
    final data = ByteData.sublistView(bytes);
    var start = 0;
    if (data.getUint32(0) == 0x74746366) {
      if (bytes.length < 16) return null;
      start = data.getUint32(12);
    }
    if (start + 12 > bytes.length) return null;
    final count = data.getUint16(start + 4);
    int? head;
    int? os2;
    for (var index = 0; index < count; index++) {
      final record = start + 12 + index * 16;
      if (record + 16 > bytes.length) return null;
      final tag = data.getUint32(record);
      final offset = data.getUint32(record + 8);
      if (tag == 0x68656164) head = offset;
      if (tag == 0x4F532F32) os2 = offset;
    }
    if (head == null || os2 == null) return null;
    if (head + 20 > bytes.length || os2 + 88 > bytes.length) return null;
    final unitsPerEm = data.getUint16(head + 18);
    final version = data.getUint16(os2);
    if (unitsPerEm == 0 || version < 2) return null;
    final xHeight = data.getInt16(os2 + 86);
    if (xHeight <= 0) return null;
    return xHeight / unitsPerEm;
  }
}
