import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_render/src/layout/paragraph_script.dart';

/// Soft hyphens (U+00AD) in text that may break at them: a line may end at
/// one, and then draws a hyphen there, which the line's width counts, as
/// Chrome has it. The text engine breaks there but draws nothing, so the
/// soft hyphens that end lines are written as hyphens and the paragraph is
/// laid out again. Text under `hyphens: none` has none left by then.
abstract final class SoftHyphens {
  static const int softHyphen = 0xAD;
  static const int _hyphen = 0x2D;

  /// How many times the paragraph is laid out again at most, as a hyphen
  /// drawn may move a break.
  static const int _passes = 2;

  /// The widest piece of [paragraph]'s text that ends at a soft hyphen,
  /// from the space, line break or break mark before it, with the hyphen
  /// drawn after it: 0 without a soft hyphen.
  static double widestPiece(ParagraphScript script, ui.Paragraph paragraph) {
    final text = script.plainText;
    if (!text.contains('­')) return 0;
    var widest = 0.0;
    var start = 0;
    for (var at = 0; at < text.length; at++) {
      final unit = text.codeUnitAt(at);
      if (unit == 0x20 || unit == 0x0A || unit == 0x09 || unit == 0x200B) {
        start = at + 1;
        continue;
      }
      if (unit != softHyphen) continue;
      if (at > start) {
        final boxes = paragraph.getBoxesForRange(start, at);
        if (boxes.isNotEmpty) {
          final left = boxes.map((box) => box.left).reduce(math.min);
          final right = boxes.map((box) => box.right).reduce(math.max);
          widest = math.max(widest, right - left + script.hyphenWidth);
        }
      }
      start = at + 1;
    }
    return widest;
  }

  /// [paragraph], laid out [width] wide, with a hyphen drawn at each soft
  /// hyphen a line ends at, or [paragraph] itself when none does.
  static ui.Paragraph drawn(
    ParagraphScript script,
    ui.Paragraph paragraph,
    double width,
  ) {
    final text = script.plainText;
    if (!text.contains('­')) return paragraph;
    var current = paragraph;
    var drawn = <int>{};
    for (var pass = 0; pass < _passes; pass++) {
      final ending = _ending(text, current);
      if (ending.length == drawn.length && ending.containsAll(drawn)) break;
      final next = _built(script, ending)
        ..layout(ui.ParagraphConstraints(width: width));
      current.dispose();
      current = next;
      drawn = ending;
    }
    // A hyphen that a later pass moved off the end of its line is left as
    // the soft hyphen it was.
    final kept = _ending(text, current).intersection(drawn);
    if (kept.length != drawn.length) {
      final next = _built(script, kept)
        ..layout(ui.ParagraphConstraints(width: width));
      current.dispose();
      current = next;
      drawn = kept;
    }
    script.rewrites.addAll({for (final at in drawn) at: _hyphen});
    return current;
  }

  /// The soft hyphens of [text] that end a line of [paragraph], or the
  /// hyphens written for them that still do.
  static Set<int> _ending(String text, ui.Paragraph paragraph) {
    final ending = <int>{};
    for (var at = 0; at + 1 < text.length; at++) {
      if (text.codeUnitAt(at) != softHyphen) continue;
      final line = paragraph.getLineNumberAt(at);
      final next = paragraph.getLineNumberAt(at + 1);
      if (line != null && next != null && next > line) ending.add(at);
    }
    return ending;
  }

  /// The script's paragraph with a hyphen at each of [hyphens] and the
  /// script's line breaks.
  static ui.Paragraph _built(ParagraphScript script, Set<int> hyphens) =>
      script.build(
        rewritten: {
          for (final offset in script.forcedBreaks)
            offset: script.breakUnitAt(offset),
          for (final at in hyphens) at: _hyphen,
        },
      );
}
