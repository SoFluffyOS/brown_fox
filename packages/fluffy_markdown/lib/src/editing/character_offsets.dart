import 'dart:typed_data';

import 'package:fluffy_markdown/src/text/text.dart';

/// Where each character of a text node comes from in the Markdown: the
/// text is the Markdown read, so an escape, an entity or a marker a text
/// joined across reads as fewer characters, or none.
///
/// [ranges] holds `start, end` per character, the end before any Markdown
/// the text skips after it, such as a quote's `> ` between two lines.
final class CharacterOffsets {
  CharacterOffsets._(this.ranges);

  /// Aligns [shown], the text node's data, with [raw], the Markdown it comes
  /// from, which starts at [start].
  factory CharacterOffsets.align(String shown, String raw, int start) {
    final ranges = Int32List(shown.length * 2);
    var rawIndex = 0;
    var shownIndex = 0;
    while (shownIndex < shown.length) {
      final unit = shown.codeUnitAt(shownIndex);
      if (rawIndex >= raw.length) {
        ranges[shownIndex * 2] = start + raw.length;
        ranges[shownIndex * 2 + 1] = start + raw.length;
        shownIndex++;
        continue;
      }
      final rawUnit = raw.codeUnitAt(rawIndex);
      final entity = _escapeOrEntity(raw, rawIndex, unit);
      // A literal `&` reads as itself; one that starts an entity reads as
      // what the entity stands for, which the next character tells apart.
      final readsEntity =
          entity > 1 &&
          (shownIndex + 1 >= shown.length ||
              rawIndex + 1 >= raw.length ||
              shown.codeUnitAt(shownIndex + 1) != raw.codeUnitAt(rawIndex + 1));
      final taken = switch ((rawUnit == unit, readsEntity)) {
        (true, false) => 1,
        _ => entity,
      };
      if (taken > 0) {
        ranges[shownIndex * 2] = start + rawIndex;
        ranges[shownIndex * 2 + 1] = start + rawIndex + taken;
        rawIndex += taken;
        shownIndex++;
        // The second half of a pair an entity stands for comes from the
        // same entity.
        if (taken > 1 && _isHighSurrogate(unit) && shownIndex < shown.length) {
          ranges[shownIndex * 2] = start + rawIndex;
          ranges[shownIndex * 2 + 1] = start + rawIndex;
          shownIndex++;
        }
        continue;
      }
      if (_foundAhead(raw, rawIndex, unit)) {
        rawIndex++;
        continue;
      }
      // A character the Markdown does not hold, such as a tab read as
      // spaces: it stands where the Markdown is.
      ranges[shownIndex * 2] = start + rawIndex;
      ranges[shownIndex * 2 + 1] = start + rawIndex;
      shownIndex++;
    }
    return CharacterOffsets._(ranges);
  }

  /// A text node read one to one from the Markdown at [start].
  factory CharacterOffsets.span(int length, int start) {
    final ranges = Int32List(length * 2);
    for (var index = 0; index < length; index++) {
      ranges[index * 2] = start + index;
      ranges[index * 2 + 1] = start + index + 1;
    }
    return CharacterOffsets._(ranges);
  }

  final Int32List ranges;

  int get length => ranges.length >> 1;

  int startOf(int index) => ranges[index * 2];

  int endOf(int index) => ranges[index * 2 + 1];

  /// How many characters of the Markdown at [rawIndex] read as [unit]: two
  /// for a backslash escape, an entity's length, else none.
  static int _escapeOrEntity(String raw, int rawIndex, int unit) {
    final rawUnit = raw.codeUnitAt(rawIndex);
    final next = rawIndex + 1;
    if (rawUnit == Chars.backslash &&
        next < raw.length &&
        raw.codeUnitAt(next) == unit &&
        Chars.isAsciiPunctuation(unit)) {
      return 2;
    }
    if (rawUnit != Chars.ampersand) return 0;
    final limit = (rawIndex + 40).clamp(0, raw.length);
    for (var cursor = next; cursor < limit; cursor++) {
      final at = raw.codeUnitAt(cursor);
      if (at == 0x3B) return cursor + 1 - rawIndex;
      final named =
          Chars.isAsciiAlphanumeric(at) || at == Chars.hash || at == 0x78;
      if (!named) return 0;
    }
    return 0;
  }

  /// Whether [unit] shows up in [raw] a little after [rawIndex], so the
  /// character there is Markdown the text skips.
  static bool _foundAhead(String raw, int rawIndex, int unit) {
    final limit = (rawIndex + 64).clamp(0, raw.length);
    for (var cursor = rawIndex + 1; cursor < limit; cursor++) {
      final at = raw.codeUnitAt(cursor);
      if (at == unit) return true;
      if (at == Chars.backslash || at == Chars.ampersand) return true;
    }
    return false;
  }

  static bool _isHighSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDBFF;
}
