import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';

/// Lines that end, where they wrapped, at a space of text reading the other
/// way from the paragraph. The text engine keeps such a space where its
/// text reads, inside the line, taking room there; the bidirectional rules
/// give the space at the end of a line the paragraph's direction, so it
/// stands at the line's end, where it hangs, as Chrome draws it. Such a
/// space is written as a line break, which ends the line in the same place
/// and takes no room in it.
abstract final class MixedLineEnds {
  /// [paragraph], laid out [width] wide, with the spaces that end its lines
  /// against the paragraph's direction written as line breaks, or
  /// [paragraph] itself when none does.
  static ui.Paragraph hung(
    ParagraphScript script,
    ui.Paragraph paragraph,
    double width,
  ) {
    if (paragraph.numberOfLines < 2) return paragraph;
    final text = script.plainText;
    final readsRight = script.blockStyle.keywordOf(Prop.direction) == Kw.rtl;
    if (!readsRight && !_holdsRightToLeft(text)) return paragraph;
    final against = switch (readsRight) {
      true => ui.TextDirection.ltr,
      false => ui.TextDirection.rtl,
    };
    final breaks = <int>[];
    var lineStart = 0;
    while (lineStart < text.length) {
      final lineEnd = paragraph
          .getLineBoundary(ui.TextPosition(offset: lineStart))
          .end;
      if (lineEnd <= lineStart) break;
      var next = lineEnd;
      while (next < text.length && text.codeUnitAt(next) == _space) {
        next++;
      }
      if (next >= text.length) break;
      final space = next - 1;
      final wrapped = space >= lineStart && text.codeUnitAt(space) == _space;
      final mixed = _holdsStrong(text, lineStart, space, readsRight);
      if (wrapped && mixed && _readsAgainst(paragraph, space, against)) {
        breaks.add(space);
      }
      lineStart = next;
    }
    if (breaks.isEmpty) return paragraph;
    final forced = {...script.forcedBreaks, ...breaks}.toList()..sort();
    // A line separator, which unlike a new line leaves the text one
    // paragraph for the bidirectional rules, so an isolate the line is in
    // goes on past it.
    final rewritten = {
      for (final offset in script.forcedBreaks)
        offset: script.breakUnitAt(offset),
      for (final offset in breaks) offset: _lineSeparator,
    };
    for (final offset in breaks) {
      script.rewrites[offset] = _lineSeparator;
    }
    final rebuilt = script.build(rewritten: rewritten)
      ..layout(ui.ParagraphConstraints(width: width));
    paragraph.dispose();
    script.forcedBreaks = forced;
    return rebuilt;
  }

  static const int _space = 0x20;
  static const int _lineSeparator = 0x2028;

  /// Whether [text] from [start] to [end] holds a letter that reads the
  /// paragraph's way, from the right when [readsRight]: a line all of the
  /// other direction is laid out as the text engine reads it.
  static bool _holdsStrong(String text, int start, int end, bool readsRight) {
    for (var index = start; index < end; index++) {
      final unit = text.codeUnitAt(index);
      if (readsRight && _isRightToLeft(unit)) return true;
      if (!readsRight && _isLeftToRight(unit)) return true;
    }
    return false;
  }

  static bool _isLeftToRight(int unit) =>
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A) ||
      (unit >= 0xC0 && unit < 0x0590 && unit != 0xD7 && unit != 0xF7) ||
      (unit >= 0x0900 && unit < 0x2000) ||
      (unit >= 0x3040 && unit < 0xFB1D);

  static bool _isRightToLeft(int unit) =>
      (unit >= 0x0590 && unit <= 0x08FF) ||
      (unit >= 0xFB1D && unit <= 0xFDFF) ||
      (unit >= 0xFE70 && unit <= 0xFEFE);

  /// Whether the space at [offset] takes room in text reading [against].
  static bool _readsAgainst(
    ui.Paragraph paragraph,
    int offset,
    ui.TextDirection against,
  ) {
    final boxes = paragraph.getBoxesForRange(offset, offset + 1);
    return boxes.any(
      (box) => box.direction == against && box.right - box.left > 0.01,
    );
  }

  /// Whether [text] holds a letter of a script that reads from the right.
  static bool _holdsRightToLeft(String text) {
    for (var index = 0; index < text.length; index++) {
      if (_isRightToLeft(text.codeUnitAt(index))) return true;
    }
    return false;
  }
}
