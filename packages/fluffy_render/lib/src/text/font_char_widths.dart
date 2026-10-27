import 'dart:typed_data';

/// The average and the widest character of a font, in ems, which size text
/// fields and text areas: a field holds `size` average characters and room
/// for one widest one.
typedef CharWidths = ({double average, double widest});

/// Where browsers get the widths that size a text control from, and what
/// they take a font's to be when it has none worth reading.
abstract final class FontCharWidths {
  /// What a font with no known widths is taken to have: those of Liberation
  /// Sans, the font of `sans-serif`.
  static const CharWidths fallback = (
    average: 1187 / 2048,
    widest: 3780 / 2048,
  );

  /// Widths of common families, by name without spaces in lower case: the
  /// `xAvgCharWidth` of the `OS/2` table, and the width of the box of the
  /// `head` table that holds every glyph, over the units per em.
  static const Map<String, CharWidths> known = {
    'liberationsans': (average: 1187 / 2048, widest: 3780 / 2048),
    'liberationsansnarrow': (average: 1033 / 2048, widest: 2390 / 2048),
    'liberationserif': (average: 1124 / 2048, widest: 3732 / 2048),
    'liberationmono': (average: 1229 / 2048, widest: 2508 / 2048),
    'dejavusans': (average: 1038 / 2048, widest: 5763 / 2048),
    'dejavusansmono': (average: 1233 / 2048, widest: 2614 / 2048),
    'dejavumono': (average: 1233 / 2048, widest: 2614 / 2048),
    'dejavuserif': (average: 1050 / 2048, widest: 5888 / 2048),
    'notosans': (average: 0.577, widest: 3.421),
    'notosansdisplay': (average: 0.548, widest: 3.364),
    'notosansmono': (average: 0.645, widest: 2.416),
    'notoserif': (average: 0.595, widest: 3.49),
  };

  /// Families whose table widths a browser does not trust: it measures the
  /// digit `0` instead, and adds no room for a widest character. Compared
  /// as written in the style, with case.
  static const Set<String> untrusted = {
    'American Typewriter',
    'Apple Braille',
    'Apple LiGothic',
    'Apple Symbols',
    'AppleGothic',
    'Arial Hebrew',
    'Chalkboard',
    'Cochin',
    'Corsiva Hebrew',
    'Courier',
    'Euphemia UCAS',
    'Geneva',
    'Gill Sans',
    'Hei',
    'Helvetica',
    'Hoefler Text',
    'InaiMathi',
    'Kai',
    'Lucida Grande',
    'Marker Felt',
    'Monaco',
    'Mshtakan',
    'New Peninim MT',
    'Osaka',
    'Raanana',
    'STHeiti',
    'Symbol',
    'Times',
  };

  /// The key [family] is known by.
  static String keyOf(String family) =>
      family.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');

  /// The widths of the TrueType or OpenType font [bytes], or `null` when its
  /// `head` or `OS/2` table does not give them.
  static CharWidths? ofSfnt(Uint8List bytes) {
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
    if (head + 44 > bytes.length || os2 + 4 > bytes.length) return null;
    final unitsPerEm = data.getUint16(head + 18);
    final average = data.getInt16(os2 + 2);
    final widest = data.getInt16(head + 40) - data.getInt16(head + 36);
    if (unitsPerEm == 0 || average <= 0 || widest <= 0) return null;
    return (average: average / unitsPerEm, widest: widest / unitsPerEm);
  }
}
