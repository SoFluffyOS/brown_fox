import 'package:fluffy_css/fluffy_css.dart';

/// Where `text-indent` puts the lines of a run of a block. The paragraph
/// is laid out [shift] narrower and that far in from the start edge, so a
/// `hanging` indent stands every line in, and the lines it leaves out are
/// pulled back by a spacer of negative width before them: [first] before
/// the first line, [afterBreak] after each forced break for `each-line`.
final class LineIndents {
  const LineIndents({this.first = 0, this.afterBreak = 0, this.shift = 0});

  /// The indents of a run of the block styled [style], [contentWidth] wide;
  /// [firstRun] when the run holds the block's first line, which an inside
  /// list marker [markerRoom] wide starts too; a later run's first line is
  /// indented only as the lines after a soft break are.
  factory LineIndents.of(
    ComputedStyle style,
    double contentWidth, {
    required bool firstRun,
    double markerRoom = 0,
  }) {
    final length = style.lengthOf(Prop.textIndent, contentWidth);
    final mode = style.numberOf(Prop.textIndentMode).toInt();
    final hanging = mode & TextIndentMode.hanging != 0;
    final eachLine = mode & TextIndentMode.eachLine != 0;
    final shift = switch (hanging) {
      true => length,
      false => 0.0,
    };
    final pulled = switch (hanging) {
      true => -length,
      false => length,
    };
    return LineIndents(
      first: switch (firstRun) {
        true => pulled + markerRoom,
        false => 0,
      },
      afterBreak: switch (eachLine) {
        true => pulled,
        false => 0,
      },
      shift: shift,
    );
  }

  /// Room before the first line, negative when it starts before the
  /// others.
  final double first;

  /// Room after each forced break.
  final double afterBreak;

  /// How far in from the start edge the paragraph stands.
  final double shift;

  /// How far right of the content's left edge the paragraph stands: by
  /// [shift] where lines start on the left, not at all where they start on
  /// the right, the paragraph being narrower on that side.
  double leftOf(ComputedStyle style) => switch (style.keywordOf(
    Prop.direction,
  )) {
    Kw.rtl => 0,
    _ => shift,
  };
}
