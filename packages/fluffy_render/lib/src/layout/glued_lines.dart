import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';

/// Lines that keep an inline element set apart as a box of its own, to be
/// raised or aligned, with the text it touches: `3.13.7<sup>[3]</sup>`.
/// The builder writes a word joiner between the box and such text, but the
/// text engine breaks on either side of a box whatever stands there; Chrome
/// lays both out as one text, with no break between them.
///
/// Where a line ends beside such a joiner, the space before the word the
/// box is glued to is written as a line break, so the word and the box
/// start the next line together, as Chrome wraps them.
abstract final class GluedLines {
  static const int _space = 0x20;
  static const int _newLine = 0x0A;
  static const int _lineSeparator = 0x2028;
  static const int _joiner = 0x2060;

  /// How many words one paragraph moves before it is left as it is.
  static const int _passes = 24;

  /// [paragraph], laid out [width] wide, with each word glued to a box that
  /// a line broke from moved to the next line, or [paragraph] itself when
  /// no line breaks so.
  static ui.Paragraph kept(
    ParagraphScript script,
    ui.Paragraph paragraph,
    double width,
  ) {
    if (!script.gluesBoxes || paragraph.numberOfLines < 2) return paragraph;
    final wraps = switch (script.blockStyle.whiteSpace) {
      Kw.normal || Kw.preLine => true,
      _ => false,
    };
    if (!wraps) return paragraph;
    final units = Uint16List.fromList(script.plainText.codeUnits);
    final breaks = <int>{};
    var current = paragraph;
    for (var pass = 0; pass < _passes; pass++) {
      final space = _spaceBeforeGlued(script, current, units);
      if (space < 0) break;
      breaks.add(space);
      units[space] = _newLine;
      final changes = {
        for (final offset in script.forcedBreaks)
          offset: script.breakUnitAt(offset),
        for (final offset in breaks) offset: _newLine,
      };
      if (!identical(current, paragraph)) current.dispose();
      current = script.build(rewritten: changes)
        ..layout(ui.ParagraphConstraints(width: width));
    }
    if (identical(current, paragraph)) return paragraph;
    paragraph.dispose();
    script.forcedBreaks = {...script.forcedBreaks, ...breaks}.toList()..sort();
    return current;
  }

  /// The offset of the space before the first word a line breaks from the
  /// box it is glued to, `-1` when there is none or the word starts its
  /// line.
  static int _spaceBeforeGlued(
    ParagraphScript script,
    ui.Paragraph paragraph,
    Uint16List units,
  ) {
    var lineStart = 0;
    while (lineStart < units.length) {
      final lineEnd = paragraph
          .getLineBoundary(ui.TextPosition(offset: lineStart))
          .end;
      if (lineEnd <= lineStart || lineEnd >= units.length) return -1;
      final before = units[lineEnd - 1];
      final after = units[lineEnd];
      final glued =
          (before == _joiner ||
              after == _joiner ||
              script.keptBreaks.contains(lineEnd)) &&
          !_isBlank(before) &&
          !_isBlank(after);
      if (glued) {
        var start = lineEnd - 1;
        while (start > lineStart && !_isBlank(units[start - 1])) {
          start--;
        }
        final movable =
            start > lineStart &&
            units[start - 1] == _space &&
            !script.isForcedBreak(start - 1);
        if (movable) return start - 1;
      }
      lineStart = lineEnd;
      while (lineStart < units.length && _isBlank(units[lineStart])) {
        lineStart++;
      }
    }
    return -1;
  }

  static bool _isBlank(int unit) =>
      unit == _space || unit == _newLine || unit == _lineSeparator;
}
