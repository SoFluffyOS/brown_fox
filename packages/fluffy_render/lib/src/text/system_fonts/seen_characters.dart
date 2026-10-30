import 'dart:typed_data';

/// The characters of text in one font list already looked at: a bit per
/// character of the Basic Multilingual Plane, which most text keeps to, and
/// a set for the rest and for emoji.
final class SeenCharacters {
  final Uint32List _plane = Uint32List(0x10000 >> 5);
  final Set<int> _others = {};

  /// Whether the fonts of the list draw plain Latin text, which is then not
  /// looked at character by character; unknown until first asked.
  bool? plainCovered;

  /// Whether [codePoint], drawn as an emoji when [emoji], was not seen yet.
  bool add(int codePoint, {required bool emoji}) {
    if (emoji || codePoint >= 0x10000) {
      return _others.add(switch (emoji) {
        true => -codePoint,
        false => codePoint,
      });
    }
    final word = codePoint >> 5;
    final bit = 1 << (codePoint & 31);
    if (_plane[word] & bit != 0) return false;
    _plane[word] |= bit;
    return true;
  }
}
