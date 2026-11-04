import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';

/// Fullwidth CJK punctuation set half wide, as Chrome's `text-spacing-trim`
/// sets it: by default, of two such marks side by side, the blank half
/// between them is taken out; `trim-start` takes out the blank half before
/// an opening mark that starts a line too, `space-first` on the lines a
/// wrap began, and `space-all` trims nothing. The font's `halt` feature
/// gives the half-wide forms, so a font without one keeps them whole, as
/// Chrome keeps them.
abstract final class PunctuationTrim {
  /// The `halt` feature, which sets a mark half wide.
  static final ui.TextStyle halfWide = ui.TextStyle(
    fontFeatures: const [ui.FontFeature.enable('halt')],
  );

  /// Whether [unit] may be a mark that is trimmed, to skip text with none.
  static bool mayTrim(int unit) => _kindOf(unit) != _other;

  /// The offsets of the marks of [text] set half wide by the marks beside
  /// them, one of each pair.
  static Set<int> adjacent(String text) {
    final halves = <int>{};
    var last = _other;
    var lastAt = -1;
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      // The marks of where a line may wrap beside floats take no room.
      if (unit == _zeroWidth) continue;
      final kind = _kindOf(unit);
      if (kind == _other) {
        last = _other;
        continue;
      }
      // An opening mark after another mark loses its blank half before;
      // else a closing mark or a comma or full stop followed by one of those
      // loses its blank half after.
      final trimsThis = kind == _open && last != _other;
      final trimsLast =
          (last == _close || last == _dot) && (kind == _close || kind == _dot);
      if (trimsThis) {
        halves.add(index);
      } else if (trimsLast) {
        halves.add(lastAt);
      }
      last = kind;
      lastAt = index;
    }
    return halves;
  }

  /// [paragraph], laid out [width] wide, with each opening mark that starts
  /// a line set half wide where the script's `text-spacing-trim` asks for
  /// it, or [paragraph] itself when no line starts with one.
  static ui.Paragraph trimmed(
    ParagraphScript script,
    ui.Paragraph paragraph,
    double width,
  ) {
    final mode = script.blockStyle.keywordOf(Prop.textSpacingTrim);
    final trimsStarts = mode == Kw.trimStart || mode == Kw.spaceFirst;
    if (!trimsStarts || !script.mayTrimPunctuation) return paragraph;
    final text = script.plainText;
    final starts = <int>{};
    var lineStart = 0;
    var wrapped = false;
    while (lineStart < text.length) {
      final kept = mode == Kw.trimStart || wrapped;
      // The ends of boxes a line before wrapped after take no room here.
      var first = lineStart;
      while (first < text.length &&
          text.codeUnitAt(first) == _object &&
          _takesNoRoom(paragraph, first)) {
        first++;
      }
      if (kept &&
          first < text.length &&
          _kindOf(text.codeUnitAt(first)) == _open) {
        starts.add(first);
      }
      final lineEnd = paragraph
          .getLineBoundary(ui.TextPosition(offset: lineStart))
          .end;
      if (lineEnd <= lineStart) break;
      var next = lineEnd;
      while (next < text.length && _endsLine(text.codeUnitAt(next))) {
        next++;
      }
      // A line a new line starts is no wrapped one.
      wrapped = next == lineEnd || text.codeUnitAt(next - 1) != _newLine;
      lineStart = next;
    }
    final fresh = starts.difference(script.halfWidths);
    if (fresh.isEmpty) return paragraph;
    script.lineStartHalves = {...script.lineStartHalves, ...fresh};
    final rebuilt = script.build(
      rewritten: {
        for (final offset in script.forcedBreaks)
          offset: script.breakUnitAt(offset),
      },
    )..layout(ui.ParagraphConstraints(width: width));
    paragraph.dispose();
    return rebuilt;
  }

  static bool _takesNoRoom(ui.Paragraph paragraph, int offset) => paragraph
      .getBoxesForRange(offset, offset + 1)
      .every((box) => box.right - box.left < 0.01);

  static bool _endsLine(int unit) =>
      unit == _newLine || unit == 0x20 || unit == _zeroWidth || unit == 0x2028;

  static const int _newLine = 0x0A;
  static const int _object = 0xFFFC;
  static const int _zeroWidth = 0x200B;

  static const int _other = 0;
  static const int _open = 1;
  static const int _close = 2;
  static const int _dot = 3;
  static const int _middle = 4;

  static int _kindOf(int unit) {
    if (unit < 0x3001) {
      return _other;
    }
    return switch (unit) {
      0x3001 || 0x3002 || 0xFF0C || 0xFF0E => _dot,
      0x30FB || 0xFF1A || 0xFF1B => _middle,
      0x3008 ||
      0x300A ||
      0x300C ||
      0x300E ||
      0x3010 ||
      0x3014 ||
      0x3016 ||
      0x3018 ||
      0x301A ||
      0xFF08 ||
      0xFF3B ||
      0xFF5B => _open,
      0x3009 ||
      0x300B ||
      0x300D ||
      0x300F ||
      0x3011 ||
      0x3015 ||
      0x3017 ||
      0x3019 ||
      0x301B ||
      0xFF09 ||
      0xFF3D ||
      0xFF5D => _close,
      _ => _other,
    };
  }
}
