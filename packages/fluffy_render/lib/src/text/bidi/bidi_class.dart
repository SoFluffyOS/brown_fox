import 'dart:typed_data';

import 'package:fluffy_render/src/text/bidi/bidi_class_data.dart';

/// The bidirectional classes of characters, as the Unicode Bidirectional
/// Algorithm names them.
abstract final class BidiClass {
  static const int l = 0;
  static const int r = 1;
  static const int al = 2;
  static const int en = 3;
  static const int es = 4;
  static const int et = 5;
  static const int an = 6;
  static const int cs = 7;
  static const int nsm = 8;
  static const int bn = 9;
  static const int b = 10;
  static const int s = 11;
  static const int ws = 12;
  static const int on = 13;
  static const int lre = 14;
  static const int lro = 15;
  static const int rle = 16;
  static const int rlo = 17;
  static const int pdf = 18;
  static const int lri = 19;
  static const int rli = 20;
  static const int fsi = 21;
  static const int pdi = 22;

  /// The class of [codePoint].
  static int of(int codePoint) {
    if (codePoint < 0x80) return _ascii[codePoint];
    const ranges = bidiClassRanges;
    var low = 0;
    var high = ranges.length ~/ 3 - 1;
    while (low <= high) {
      final middle = (low + high) >> 1;
      if (codePoint < ranges[middle * 3]) {
        high = middle - 1;
        continue;
      }
      if (codePoint > ranges[middle * 3 + 1]) {
        low = middle + 1;
        continue;
      }
      return ranges[middle * 3 + 2];
    }
    return l;
  }

  static final Uint8List _ascii = _readAscii();

  static Uint8List _readAscii() {
    final classes = Uint8List(0x80);
    for (var index = 0; index + 2 < bidiClassRanges.length; index += 3) {
      final first = bidiClassRanges[index];
      if (first >= 0x80) break;
      final last = bidiClassRanges[index + 1];
      for (var code = first; code <= last && code < 0x80; code++) {
        classes[code] = bidiClassRanges[index + 2];
      }
    }
    return classes;
  }

  /// Whether a character of class [type] is strong and reads from the
  /// right, or starts an embedding, override or isolate that may.
  static bool startsRightToLeft(int type) =>
      type == r ||
      type == al ||
      type == an ||
      type == rle ||
      type == rlo ||
      type == rli ||
      type == fsi;

  /// Whether [text] holds a character that can give some of it an odd
  /// level in a paragraph that reads from the left. Characters below
  /// U+0590 never do.
  static bool mayReadRight(String text) {
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      if (unit < 0x0590) continue;
      final isHigh = unit >= 0xD800 && unit <= 0xDBFF;
      if (isHigh && index + 1 < text.length) {
        final low = text.codeUnitAt(index + 1);
        final code = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00);
        if (startsRightToLeft(of(code))) return true;
        index++;
        continue;
      }
      if (startsRightToLeft(of(unit))) return true;
    }
    return false;
  }
}
