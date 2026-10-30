import 'dart:typed_data';

/// The code points a font draws, as fontconfig lists them: hexadecimal
/// ranges such as `20-7e a0-24f 2bc`, read on the first question.
final class CodepointCoverage {
  CodepointCoverage(this._source);

  final String _source;
  Int32List? _ranges;

  /// Whether the font has a glyph for [codePoint].
  bool contains(int codePoint) {
    final ranges = _ranges ??= _parse(_source);
    var low = 0;
    var high = ranges.length >> 1;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (ranges[middle * 2 + 1] < codePoint) {
        low = middle + 1;
        continue;
      }
      high = middle;
    }
    final inRange = low < ranges.length >> 1 && ranges[low * 2] <= codePoint;
    return inRange;
  }

  static Int32List _parse(String source) {
    final bounds = <int>[];
    for (final part in source.split(' ')) {
      if (part.isEmpty) continue;
      final dash = part.indexOf('-');
      final first = int.tryParse(switch (dash) {
        < 0 => part,
        _ => part.substring(0, dash),
      }, radix: 16);
      if (first == null) continue;
      final last = switch (dash) {
        < 0 => first,
        _ => int.tryParse(part.substring(dash + 1), radix: 16) ?? first,
      };
      bounds
        ..add(first)
        ..add(last);
    }
    return Int32List.fromList(bounds);
  }
}
