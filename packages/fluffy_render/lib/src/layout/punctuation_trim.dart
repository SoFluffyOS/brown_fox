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
  static bool mayTrim(int unit) => switch (_kindOf(unit)) {
    _other || _openNarrow || _closeNarrow => false,
    _ => true,
  };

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
      // An opening mark after another mark or a narrow opening bracket loses
      // its blank half before; else a closing mark or a comma or full stop
      // followed by one of those, a middle mark or a narrow closing bracket
      // loses its blank half after, as Chrome's `HanKerning` pairs them.
      final trimsThis = kind == _open && last != _other && last != _closeNarrow;
      final trimsLast =
          (last == _close || last == _dot) &&
          (kind == _close ||
              kind == _dot ||
              kind == _middle ||
              kind == _closeNarrow);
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
  static const int _openNarrow = 5;
  static const int _closeNarrow = 6;

  static int _kindOf(int unit) {
    if (unit < 0x3000) {
      return switch (unit) {
        0x00B7 || 0x2027 => _middle,
        0x2018 || 0x201C => _openNarrow,
        0x2019 || 0x201D => _closeNarrow,
        _ when _narrowOpen.contains(unit) => _openNarrow,
        _ when _narrowClose.contains(unit) => _closeNarrow,
        _ => _other,
      };
    }
    return switch (unit) {
      0x3000 => _middle,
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
      0x301D ||
      0xFF08 ||
      0xFF3B ||
      0xFF5B ||
      0xFF5F => _open,
      0x3009 ||
      0x300B ||
      0x300D ||
      0x300F ||
      0x3011 ||
      0x3015 ||
      0x3017 ||
      0x3019 ||
      0x301B ||
      0x301E ||
      0x301F ||
      0xFF09 ||
      0xFF3D ||
      0xFF5D ||
      0xFF60 => _close,
      _ when _narrowOpen.contains(unit) => _openNarrow,
      _ when _narrowClose.contains(unit) => _closeNarrow,
      _ => _other,
    };
  }

  /// The opening and closing brackets outside the CJK symbols that are not
  /// fullwidth, which Chrome pairs with fullwidth marks.
  static const Set<int> _narrowOpen = {
    0x28, 0x5B, 0x7B, 0xF3A, 0xF3C, 0x169B, 0x201A, 0x201E, 0x2045, //
    0x207D, 0x208D, 0x2308, 0x230A, 0x2329, 0x2768, 0x276A, 0x276C, 0x276E,
    0x2770, 0x2772, 0x2774, 0x27C5, 0x27E6, 0x27E8, 0x27EA, 0x27EC, 0x27EE,
    0x2983, 0x2985, 0x2987, 0x2989, 0x298B, 0x298D, 0x298F, 0x2991, 0x2993,
    0x2995, 0x2997, 0x29D8, 0x29DA, 0x29FC, 0x2E22, 0x2E24, 0x2E26, 0x2E28,
    0x2E42, 0x2E55, 0x2E57, 0x2E59, 0x2E5B, 0xFD3F, 0xFE17, 0xFE35, 0xFE37,
    0xFE39, 0xFE3B, 0xFE3D, 0xFE3F, 0xFE41, 0xFE43, 0xFE47, 0xFE59, 0xFE5B,
    0xFE5D, 0xFF62,
  };

  static const Set<int> _narrowClose = {
    0x29, 0x5D, 0x7D, 0xF3B, 0xF3D, 0x169C, 0x2046, 0x207E, 0x208E, //
    0x2309, 0x230B, 0x232A, 0x2769, 0x276B, 0x276D, 0x276F, 0x2771, 0x2773,
    0x2775, 0x27C6, 0x27E7, 0x27E9, 0x27EB, 0x27ED, 0x27EF, 0x2984, 0x2986,
    0x2988, 0x298A, 0x298C, 0x298E, 0x2990, 0x2992, 0x2994, 0x2996, 0x2998,
    0x29D9, 0x29DB, 0x29FD, 0x2E23, 0x2E25, 0x2E27, 0x2E29, 0x2E56, 0x2E58,
    0x2E5A, 0x2E5C, 0xFD3E, 0xFE18, 0xFE36, 0xFE38, 0xFE3A, 0xFE3C, 0xFE3E,
    0xFE40, 0xFE42, 0xFE44, 0xFE48, 0xFE5A, 0xFE5C, 0xFE5E, 0xFF63,
  };
}
