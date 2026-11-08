import 'dart:math' as math;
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
  ///
  /// Chrome shapes the start of a wrapped line again, on its own, where it
  /// trims an opening mark there or where the wrap parted a pair of marks
  /// set closer together: up to where the text may be cut without shaping
  /// it otherwise. The mark the wrap parted from the one before is whole
  /// again, and what is shaped again takes its faces by itself, so a lone
  /// 「 takes the face of 「 in the text's language.
  static ui.Paragraph trimmed(
    ParagraphScript script,
    ui.Paragraph paragraph,
    double width,
  ) {
    final mode = script.blockStyle.keywordOf(Prop.textSpacingTrim);
    final trimsStarts = mode == Kw.trimStart || mode == Kw.spaceFirst;
    if (mode == Kw.spaceAll || !script.mayTrimPunctuation) return paragraph;
    final text = script.plainText;
    final starts = <int>{};
    final ends = <int>{};
    final adjacent = PunctuationTrim.adjacent(text);
    final parted = <int>{};
    final reshaped = <(int, int)>[];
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
      final opens =
          first < text.length && _kindOf(text.codeUnitAt(first)) == _open;
      if (trimsStarts && kept && opens) starts.add(first);
      final wrappedAt = wrapped && lineStart > 0 && first < text.length;
      if (wrappedAt && trimsStarts && opens) {
        reshaped.add((first, _safeAfter(text, first + 1)));
      } else if (wrappedAt && _paired(text, first)) {
        if (opens) parted.add(first);
        reshaped
          ..add((first, _safeAfter(text, first)))
          ..add((_safeBefore(script, paragraph, text, first), first));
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
      if (wrapped && next < text.length) {
        final kept = _endingMark(text, lineStart, lineEnd);
        final halved = switch (kept) {
          final mark? when script.lineEndHalves.contains(mark) => mark,
          _ => _halvedToFit(paragraph, text, lineStart, lineEnd, width),
        };
        if (halved != null && !adjacent.contains(halved)) ends.add(halved);
      }
      lineStart = next;
    }
    final fresh = starts.difference(script.halfWidths);
    final whole = parted.difference(script.partedMarks);
    final refaced = script.reshapeAlone(reshaped);
    final endsMoved =
        ends.length != script.lineEndHalves.length ||
        ends.difference(script.lineEndHalves).isNotEmpty;
    if (fresh.isEmpty && whole.isEmpty && !refaced && !endsMoved) {
      return paragraph;
    }
    script
      ..lineStartHalves = {...script.lineStartHalves, ...fresh}
      ..lineEndHalves = ends
      ..partedMarks = {...script.partedMarks, ...whole};
    final rebuilt = script.build(
      rewritten: {
        for (final offset in script.forcedBreaks)
          offset: script.breakUnitAt(offset),
      },
    )..layout(ui.ParagraphConstraints(width: width));
    paragraph.dispose();
    return rebuilt;
  }

  /// The closing mark that ends the line from [lineStart] to [lineEnd] in
  /// [text], or `null`.
  static int? _endingMark(String text, int lineStart, int lineEnd) {
    var at = lineEnd - 1;
    while (at > lineStart && _endsLine(text.codeUnitAt(at))) {
      at--;
    }
    if (at < lineStart || _kindOf(text.codeUnitAt(at)) != _close) return null;
    return at;
  }

  /// The closing mark that would end the line from [lineStart] to
  /// [lineEnd] in [paragraph], laid out [width] wide, with the character
  /// before it that the wrap moved to the next line, where it fits set half
  /// wide, or `null`: Chrome's `text-spacing-trim` lets a fullwidth closing
  /// bracket at the end of a line lose its blank half when it would not fit
  /// whole (`allow-end`), where a full stop or a comma keeps its room.
  static int? _halvedToFit(
    ui.Paragraph paragraph,
    String text,
    int lineStart,
    int lineEnd,
    double width,
  ) {
    if (lineEnd >= text.length) return null;
    final first = text.codeUnitAt(lineEnd);
    if (_kindOf(first) != _other || _endsLine(first)) return null;
    final mark =
        lineEnd +
        switch (first & 0xFC00 == 0xD800) {
          true => 2,
          false => 1,
        };
    if (mark >= text.length || _kindOf(text.codeUnitAt(mark)) != _close) {
      return null;
    }
    // A mark after it holds to it, so the line could not end there.
    if (mark + 1 < text.length) {
      final after = _kindOf(text.codeUnitAt(mark + 1));
      if (after == _close || after == _dot || after == _middle) return null;
      if (after == _closeNarrow) return null;
    }
    final line = _extent(paragraph, lineStart, lineEnd);
    final piece = _extent(paragraph, lineEnd, mark + 1);
    final markWidth = _extent(paragraph, mark, mark + 1);
    if (line + piece - markWidth / 2 > width + _fitSlack) return null;
    return mark;
  }

  static const double _fitSlack = 0.01;

  /// How wide the text from [start] to [end] stands in [paragraph].
  static double _extent(ui.Paragraph paragraph, int start, int end) {
    final boxes = paragraph.getBoxesForRange(start, end);
    if (boxes.isEmpty) return 0;
    var left = boxes.first.left;
    var right = boxes.first.right;
    for (final box in boxes) {
      left = math.min(left, box.left);
      right = math.max(right, box.right);
    }
    return right - left;
  }

  /// Whether the marks before [at] in [text] and at it are a pair set
  /// closer together, which the text cannot be cut between without shaping
  /// it otherwise.
  static bool _paired(String text, int at) {
    if (at <= 0 || at >= text.length) return false;
    var before = at - 1;
    while (before > 0 && text.codeUnitAt(before) == _zeroWidth) {
      before--;
    }
    final last = _kindOf(text.codeUnitAt(before));
    final kind = _kindOf(text.codeUnitAt(at));
    final trimsThis = kind == _open && last != _other && last != _closeNarrow;
    final trimsLast =
        (last == _close || last == _dot) &&
        (kind == _close ||
            kind == _dot ||
            kind == _middle ||
            kind == _closeNarrow);
    return trimsThis || trimsLast;
  }

  /// The first offset from [from] in [text] the text may be cut at.
  static int _safeAfter(String text, int from) {
    var at = from;
    while (at < text.length && _paired(text, at)) {
      at++;
    }
    return at;
  }

  /// The last offset before [to] in [text] the text may be cut at, the
  /// end of a line the wrap parted a pair at: before the mark there, and
  /// before each character the font sets closer to the one after it.
  static int _safeBefore(
    ParagraphScript script,
    ui.Paragraph paragraph,
    String text,
    int to,
  ) {
    var at = to - 1;
    while (at > 0 &&
        (_paired(text, at) || _kerned(script, paragraph, at - 1))) {
      at--;
    }
    return at;
  }

  /// Whether the character at [offset] stands narrower or wider in
  /// [paragraph] than alone, as a font's kerning with the next sets it.
  static bool _kerned(
    ParagraphScript script,
    ui.Paragraph paragraph,
    int offset,
  ) {
    final style = script.fontStyleAt(offset);
    if (style == null) return false;
    final text = script.plainText;
    final unit = text.codeUnitAt(offset);
    if (unit < 0x3000 || unit & 0xFC00 == 0xD800) return false;
    final boxes = paragraph.getBoxesForRange(offset, offset + 1);
    if (boxes.isEmpty) return false;
    final laid = boxes.first.right - boxes.first.left;
    final alone = script.styles.textWidth(style, text[offset]);
    return (laid - alone).abs() > _kernSlack;
  }

  static const double _kernSlack = 0.05;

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
