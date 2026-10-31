import 'dart:typed_data';
import 'dart:ui' as ui;

/// Where the lines of a paragraph beside floats stand: each line the text
/// engine breaks at one width is moved across into the room its floats
/// leave it, and down past a float it has no room beside. A line is ended
/// where it wrapped beside a float by writing the space it wrapped at as a
/// line separator, so the paragraph laid out at its full width breaks there
/// too and every offset in it is still the offset in the text.
final class LinePlan {
  LinePlan({
    required this.starts,
    required this.shifts,
    required this.gaps,
    required this.breaks,
    this.stretches = const {},
  });

  /// The offset each planned line starts at, ascending. A line not listed
  /// moves as the planned line before it does, and lines before the first
  /// do not move.
  final Int32List starts;

  /// How far right each planned line moves.
  final Float64List shifts;

  /// How far each planned line moves down from under the line before it.
  final Float64List gaps;

  /// The offsets of the spaces written as line separators, ascending.
  final List<int> breaks;

  /// How much wider than its glyph each space of a justified line ended
  /// beside a float stands, by its offset: the text engine justifies no
  /// line ended by a separator, where Chrome justifies every line it wraps.
  final Map<int, double> stretches;

  /// The line separator a space ending a line beside a float is written as,
  /// which keeps the text one paragraph for the bidirectional rules.
  static const int separator = 0x2028;

  /// Whether the plan moves nothing and breaks nothing.
  bool get isEmpty => starts.isEmpty && breaks.isEmpty;

  /// The shift across of each of the [count] lines of [paragraph], and the
  /// gap above each, two numbers per line.
  Float64List perLine(ui.Paragraph paragraph, int count) {
    final out = Float64List(count * 2);
    var line = 0;
    var shift = 0.0;
    for (var index = 0; index < starts.length; index++) {
      final at = paragraph.getLineNumberAt(starts[index]);
      if (at == null || at >= count) break;
      for (; line < at; line++) {
        out[line * 2] = shift;
      }
      shift = shifts[index];
      out[at * 2 + 1] += gaps[index];
    }
    for (; line < count; line++) {
      out[line * 2] = shift;
    }
    return out;
  }
}
