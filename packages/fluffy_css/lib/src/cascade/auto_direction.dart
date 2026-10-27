import 'package:fluffy_core/fluffy_core.dart';

/// The direction `dir="auto"` and `<bdi>` give an element: that of the first
/// strongly directional character in its text, as the HTML standard says.
abstract final class AutoDirection {
  /// Left-to-right.
  static const int ltr = 0;

  /// Right-to-left.
  static const int rtl = 1;

  /// The direction of the first strong character of [node]'s text, `ltr` if
  /// it has none. Text of descendants with a `dir` of their own, of `<bdi>`,
  /// `<script>`, `<style>` and `<textarea>` does not count.
  static int ofText(DocumentArena arena, int node, int dirAttribute, int bdi) {
    final found = _scan(arena, node, dirAttribute, bdi, root: true);
    return switch (found) {
      rtl => rtl,
      _ => ltr,
    };
  }

  static int _scan(
    DocumentArena arena,
    int node,
    int dirAttribute,
    int bdi, {
    required bool root,
  }) {
    for (
      var child = arena.firstChildIdx[node];
      child != DocumentArena.noNode;
      child = arena.nextSiblingIdx[child]
    ) {
      final tag = arena.tagAtom[child];
      if (tag == Atoms.text) {
        final found = firstStrong(arena.textOf(child));
        if (found >= 0) return found;
        continue;
      }
      if (!arena.isElement(child)) continue;
      final skipped =
          tag == bdi ||
          tag == Atoms.script ||
          tag == Atoms.style ||
          tag == Atoms.textarea ||
          arena.attribute(child, dirAttribute) != null;
      if (skipped) continue;
      final found = _scan(arena, child, dirAttribute, bdi, root: false);
      if (found >= 0) return found;
    }
    return -1;
  }

  /// [ltr] or [rtl] by the first strong character of [text], `-1` if there
  /// is none.
  static int firstStrong(String text) {
    for (final rune in text.runes) {
      final direction = strongOf(rune);
      if (direction >= 0) return direction;
    }
    return -1;
  }

  /// [rtl] for a character of a right-to-left script, [ltr] for a letter of
  /// any other, `-1` for digits, punctuation, spaces and the rest.
  static int strongOf(int rune) {
    if (rune < 0x41) return -1;
    if (rune < 0x80) {
      final isLetter =
          (rune >= 0x41 && rune <= 0x5A) || (rune >= 0x61 && rune <= 0x7A);
      return switch (isLetter) {
        true => ltr,
        false => -1,
      };
    }
    if (rune == 0x200E) return ltr;
    if (rune == 0x200F) return rtl;
    if (_isRightToLeft(rune)) return rtl;
    return switch (_isLetter(rune)) {
      true => ltr,
      false => -1,
    };
  }

  static bool _isRightToLeft(int rune) =>
      (rune >= 0x0590 && rune <= 0x08FF) ||
      (rune >= 0xFB1D && rune <= 0xFDFF) ||
      (rune >= 0xFE70 && rune <= 0xFEFF) ||
      (rune >= 0x10800 && rune <= 0x10FFF) ||
      (rune >= 0x1E800 && rune <= 0x1EFFF);

  /// Letters outside ASCII and the right-to-left scripts: Latin, Greek,
  /// Cyrillic, the Indic and South-East Asian scripts, Hangul, kana and CJK.
  static bool _isLetter(int rune) {
    if (rune >= 0xC0 && rune <= 0x2B8) return rune != 0xD7 && rune != 0xF7;
    if (rune == 0xAA || rune == 0xB5 || rune == 0xBA) return true;
    if (rune >= 0x370 && rune <= 0x58F) return rune != 0x37E && rune != 0x387;
    if (rune >= 0x900 && rune <= 0x1FFF) return true;
    if (rune >= 0x2C00 && rune <= 0x2DFF) return true;
    if (rune >= 0x3040 && rune <= 0xA4FF) return true;
    if (rune >= 0xAC00 && rune <= 0xD7AF) return true;
    if (rune >= 0xF900 && rune <= 0xFAFF) return true;
    return rune >= 0x20000 && rune <= 0x3FFFF;
  }
}
