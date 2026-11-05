import 'dart:typed_data';

import 'package:fluffy_render/src/text/font_x_height.dart';

/// The underline thickness fonts give, in ems, which
/// `text-decoration-thickness: from-font` draws lines with. Text engines do
/// not report it, so it is read from a font's `post` table when its bytes
/// are at hand, and known for the fonts pages fall back to.
abstract final class FontUnderline {
  /// Underline thicknesses of common families, by [FontXHeight.keyOf].
  static const Map<String, double> known = {
    'dejavusans': 90 / 2048,
    'dejavusansmono': 90 / 2048,
    'dejavuserif': 90 / 2048,
    'liberationsans': 150 / 2048,
    'liberationserif': 100 / 2048,
    'liberationmono': 100 / 2048,
  };

  /// The underline thickness of the TrueType or OpenType font [bytes] in
  /// ems, or `null` when its `post` table gives none.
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
    int? post;
    for (var index = 0; index < count; index++) {
      final record = start + 12 + index * 16;
      if (record + 16 > bytes.length) return null;
      final tag = data.getUint32(record);
      final offset = data.getUint32(record + 8);
      if (tag == 0x68656164) head = offset;
      if (tag == 0x706F7374) post = offset;
    }
    if (head == null || post == null) return null;
    if (head + 20 > bytes.length || post + 12 > bytes.length) return null;
    final unitsPerEm = data.getUint16(head + 18);
    final thickness = data.getInt16(post + 10);
    if (unitsPerEm == 0 || thickness <= 0) return null;
    return thickness / unitsPerEm;
  }
}
