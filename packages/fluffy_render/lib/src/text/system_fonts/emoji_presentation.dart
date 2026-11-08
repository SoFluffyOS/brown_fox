import 'dart:typed_data';

/// Characters Unicode draws as emoji unless asked otherwise
/// (`Emoji_Presentation`, Unicode 16), which Chrome draws in the color emoji
/// font rather than in the first font of the fallback order that has them.
abstract final class EmojiPresentation {
  /// Whether [codePoint] is drawn as an emoji by default.
  static bool of(int codePoint) {
    if (codePoint < _ranges[0]) return false;
    var low = 0;
    var high = _ranges.length >> 1;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_ranges[middle * 2 + 1] < codePoint) {
        low = middle + 1;
        continue;
      }
      high = middle;
    }
    return low < _ranges.length >> 1 && _ranges[low * 2] <= codePoint;
  }

  /// Variation selector 16, which asks for the emoji form of the character
  /// before it.
  static const int selector = 0xFE0F;

  /// The stretches of [text], as code unit offsets, drawn as emoji: a
  /// character drawn as one by default or followed by [selector], with the
  /// joiners, modifiers, tags and keycaps of its sequence. `null` when there
  /// are none, which plain text tells quickly.
  static List<(int, int)>? runsIn(String text) {
    var index = 0;
    while (index < text.length && text.codeUnitAt(index) < _firstUnit) {
      index++;
    }
    if (index == text.length) return null;
    // A selector asks for the emoji form of the character before it, which
    // may be below the emoji blocks: ©️, ®️, 1️⃣.
    if (index > 0 && text.codeUnitAt(index) == selector) index--;
    List<(int, int)>? runs;
    var runStart = -1;
    var joined = false;
    while (index < text.length) {
      final (codePoint, length) = _codePointAt(text, index);
      final next = index + length;
      final selected = next < text.length && text.codeUnitAt(next) == selector;
      final part = _continues(codePoint) || (joined && runStart >= 0);
      final starts = of(codePoint) || selected;
      if (runStart >= 0 && !(starts || part)) {
        (runs ??= []).add((runStart, index));
        runStart = -1;
      }
      if (runStart < 0 && starts) runStart = index;
      joined = codePoint == _joiner;
      index = next;
    }
    if (runStart >= 0) (runs ??= []).add((runStart, text.length));
    return runs;
  }

  static const int _firstUnit = 0x20E3;
  static const int _joiner = 0x200D;

  /// Whether [codePoint] goes on an emoji sequence already begun.
  static bool _continues(int codePoint) =>
      codePoint == _joiner ||
      codePoint == selector ||
      codePoint == 0x20E3 ||
      (codePoint >= 0x1F3FB && codePoint <= 0x1F3FF) ||
      (codePoint >= 0xE0020 && codePoint <= 0xE007F);

  static (int, int) _codePointAt(String text, int index) {
    final unit = text.codeUnitAt(index);
    if (unit & 0xFC00 != 0xD800 || index + 1 >= text.length) return (unit, 1);
    final low = text.codeUnitAt(index + 1);
    if (low & 0xFC00 != 0xDC00) return (unit, 1);
    return (0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00), 2);
  }

  static final Int32List _ranges = Int32List.fromList(const [
    0x231A,
    0x231B,
    0x23E9,
    0x23EC,
    0x23F0,
    0x23F0,
    0x23F3,
    0x23F3,
    0x25FD,
    0x25FE,
    0x2614,
    0x2615,
    0x2648,
    0x2653,
    0x267F,
    0x267F,
    0x2693,
    0x2693,
    0x26A1,
    0x26A1,
    0x26AA,
    0x26AB,
    0x26BD,
    0x26BE,
    0x26C4,
    0x26C5,
    0x26CE,
    0x26CE,
    0x26D4,
    0x26D4,
    0x26EA,
    0x26EA,
    0x26F2,
    0x26F3,
    0x26F5,
    0x26F5,
    0x26FA,
    0x26FA,
    0x26FD,
    0x26FD,
    0x2705,
    0x2705,
    0x270A,
    0x270B,
    0x2728,
    0x2728,
    0x274C,
    0x274C,
    0x274E,
    0x274E,
    0x2753,
    0x2755,
    0x2757,
    0x2757,
    0x2795,
    0x2797,
    0x27B0,
    0x27B0,
    0x27BF,
    0x27BF,
    0x2B1B,
    0x2B1C,
    0x2B50,
    0x2B50,
    0x2B55,
    0x2B55,
    0x1F004,
    0x1F004,
    0x1F0CF,
    0x1F0CF,
    0x1F18E,
    0x1F18E,
    0x1F191,
    0x1F19A,
    0x1F1E6,
    0x1F1FF,
    0x1F201,
    0x1F201,
    0x1F21A,
    0x1F21A,
    0x1F22F,
    0x1F22F,
    0x1F232,
    0x1F236,
    0x1F238,
    0x1F23A,
    0x1F250,
    0x1F251,
    0x1F300,
    0x1F320,
    0x1F32D,
    0x1F335,
    0x1F337,
    0x1F37C,
    0x1F37E,
    0x1F393,
    0x1F3A0,
    0x1F3CA,
    0x1F3CF,
    0x1F3D3,
    0x1F3E0,
    0x1F3F0,
    0x1F3F4,
    0x1F3F4,
    0x1F3F8,
    0x1F43E,
    0x1F440,
    0x1F440,
    0x1F442,
    0x1F4FC,
    0x1F4FF,
    0x1F53D,
    0x1F54B,
    0x1F54E,
    0x1F550,
    0x1F567,
    0x1F57A,
    0x1F57A,
    0x1F595,
    0x1F596,
    0x1F5A4,
    0x1F5A4,
    0x1F5FB,
    0x1F64F,
    0x1F680,
    0x1F6C5,
    0x1F6CC,
    0x1F6CC,
    0x1F6D0,
    0x1F6D2,
    0x1F6D5,
    0x1F6D7,
    0x1F6DC,
    0x1F6DF,
    0x1F6EB,
    0x1F6EC,
    0x1F6F4,
    0x1F6FC,
    0x1F7E0,
    0x1F7EB,
    0x1F7F0,
    0x1F7F0,
    0x1F90C,
    0x1F93A,
    0x1F93C,
    0x1F945,
    0x1F947,
    0x1F9FF,
    0x1FA70,
    0x1FA7C,
    0x1FA80,
    0x1FA89,
    0x1FA8F,
    0x1FAC6,
    0x1FACE,
    0x1FADC,
    0x1FADF,
    0x1FAE9,
    0x1FAF0,
    0x1FAF8,
  ]);
}
