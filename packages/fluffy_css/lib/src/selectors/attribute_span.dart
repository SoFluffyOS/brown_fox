import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/selectors/attribute_tokens.dart';
import 'package:fluffy_css/src/selectors/selector.dart';

/// Attribute selectors answered on the attribute's text where the parser
/// left it, without copying the value out for every element tried: a page
/// of thousands of links tried each against every `a[href$=".pdf"]::after`
/// rule of its sheets.
abstract final class AttributeSpan {
  static const int _ampersand = 0x26;
  static const int _hyphen = 0x2D;

  /// Whether the value of the attribute in [slot] satisfies [selector], or
  /// `null` when that is known only from the value as a string: one set by
  /// script, one with character references, or a match that ignores case.
  static bool? matches(
    DocumentArena arena,
    int slot,
    AttributeSelector selector,
  ) {
    if (selector.ignoreCase) return null;
    if (arena.attrOverrides.isNotEmpty &&
        arena.attrOverrides.containsKey(slot)) {
      return null;
    }
    final source = arena.sourceOf(arena.attrBuffer[slot]);
    if (source == null) return null;
    final start = arena.attrStart[slot];
    final length = arena.attrLength[slot];
    final end = start + length;
    for (var index = start; index < end; index++) {
      if (source.codeUnitAt(index) == _ampersand) return null;
    }
    final expected = selector.value;
    final size = expected.length;
    bool at(int from) {
      for (var index = 0; index < size; index++) {
        if (source.codeUnitAt(from + index) != expected.codeUnitAt(index)) {
          return false;
        }
      }
      return true;
    }

    switch (selector.operator) {
      case AttributeOperator.exists:
        return true;
      case AttributeOperator.equals:
        return length == size && at(start);
      case AttributeOperator.dashMatch:
        if (length == size) return at(start);
        return length > size &&
            source.codeUnitAt(start + size) == _hyphen &&
            at(start);
      case AttributeOperator.prefix:
        return size > 0 && length >= size && at(start);
      case AttributeOperator.suffix:
        return size > 0 && length >= size && at(end - size);
      case AttributeOperator.substring:
        if (size == 0) return false;
        for (var from = start; from <= end - size; from++) {
          if (at(from)) return true;
        }
        return false;
      case AttributeOperator.includes:
        if (size == 0) return null;
        for (var index = 0; index < size; index++) {
          if (AttributeTokens.isSpace(expected.codeUnitAt(index))) {
            return null;
          }
        }
        for (var from = start; from <= end - size; from++) {
          if (!at(from)) continue;
          final startsWord =
              from == start ||
              AttributeTokens.isSpace(source.codeUnitAt(from - 1));
          final after = from + size;
          final endsWord =
              after == end || AttributeTokens.isSpace(source.codeUnitAt(after));
          if (startsWord && endsWord) return true;
        }
        return false;
    }
  }
}
