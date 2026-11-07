import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/paragraph_script.dart';

/// Lines of `text-wrap: pretty` text, broken as Chrome's score line breaker
/// breaks them: when the last line of a paragraph holds one short word, the
/// breaks of its last few lines are chosen again to make their lengths
/// even, as many lines as before, with a heavy cost for the last line
/// holding a single word.
///
/// Only breaks at spaces are chosen; a paragraph whose last lines could
/// also break elsewhere, as between ideographs or after a hyphen, or that
/// hold an inline box, keeps the lines the text engine gave it. A chosen
/// break is written as a line separator where the space stood, so offsets
/// stay as they are.
abstract final class PrettyLines {
  /// How many lines at the end of a paragraph Chrome breaks again.
  static const int maxLines = 4;

  static const int _space = 0x20;
  static const int _newLine = 0x0A;
  static const int _placeholder = 0xFFFC;
  static const int _zeroWidth = 0x200B;
  static const int _hyphen = 0x2D;
  static const int _lineSeparator = 0x2028;

  /// The cost Chrome adds to the last break of a paragraph, so its last line
  /// holds more than one word.
  static const double _orphansPenalty = 10000;
  static const double _overfull = 1e12;
  static const double _infinity = 3.4028234663852886e38;

  /// Chrome's widths are in units of a 64th of a pixel; a line fits that
  /// much past its width.
  static const double _epsilon = 1 / 64;

  /// How many lines a paragraph may have for Chrome to balance them.
  static const int maxBalancedLines = 6;

  /// Whether [script]'s lines may be broken as `text-wrap: pretty` or
  /// `balance` asks.
  static bool applies(ParagraphScript script) =>
      switch (script.blockStyle.keywordOf(Prop.textWrapStyle)) {
        Kw.pretty || Kw.balance => true,
        _ => false,
      } &&
      script.clampLines == 0 &&
      script.floatPlan == null &&
      script.blockStyle.textAlign != Kw.justify &&
      script.blockStyle.keywordOf(Prop.direction) != Kw.rtl &&
      switch (script.blockStyle.whiteSpace) {
        Kw.normal || Kw.preLine => true,
        _ => false,
      };

  /// [paragraph], laid out [width] wide, with the lines broken again as
  /// Chrome's score line breaker breaks them, or [paragraph] itself when
  /// none changes: for `pretty`, the last lines of each paragraph; for
  /// `balance` with [balance] on, every line of the first paragraph, when
  /// it has no more than [maxBalancedLines], and [ParagraphScript.
  /// scoreBalanced] is set when it could be balanced so.
  static ui.Paragraph broken(
    ParagraphScript script,
    ui.Paragraph paragraph,
    double width, {
    bool balance = true,
  }) {
    if (!applies(script) || paragraph.numberOfLines < 2) return paragraph;
    final balanced =
        script.blockStyle.keywordOf(Prop.textWrapStyle) == Kw.balance;
    if (balanced && !balance) return paragraph;
    final text = script.plainText;
    final lines = _linesOf(paragraph, text);
    final breaks = <int>[];
    var first = 0;
    for (var line = 0; line < lines.length; line++) {
      final end = lines[line].end;
      final endsParagraph =
          line == lines.length - 1 ||
          (end < text.length && text.codeUnitAt(end) == _newLine);
      if (!endsParagraph) continue;
      if (balanced) {
        if (line > 0 && line < maxBalancedLines) {
          final starts = _chosen(
            script,
            paragraph,
            text,
            lines,
            0,
            line,
            width,
            balanced: true,
          );
          if (starts != null) {
            script.scoreBalanced = true;
            breaks.addAll(_changed(starts, lines, 0));
          }
        }
        break;
      }
      final from = switch (line + 1 - first > maxLines) {
        true => line + 1 - maxLines,
        false => first,
      };
      if (line > from) {
        final starts = _chosen(
          script,
          paragraph,
          text,
          lines,
          from,
          line,
          width,
          balanced: false,
        );
        if (starts != null) breaks.addAll(_changed(starts, lines, from));
      }
      first = line + 1;
    }
    if (breaks.isEmpty) return paragraph;
    for (final start in breaks) {
      _endLineAt(script, text, start);
    }
    final rebuilt = script.build(
      rewritten: {
        for (final offset in script.forcedBreaks)
          offset: script.breakUnitAt(offset),
      },
    )..layout(ui.ParagraphConstraints(width: width));
    paragraph.dispose();
    return rebuilt;
  }

  /// [starts], the offsets the lines after line [from] start at, when any
  /// differs from where they start in [lines]; otherwise none.
  static List<int> _changed(
    List<int> starts,
    List<({int start, int end})> lines,
    int from,
  ) {
    for (var line = 0; line < starts.length; line++) {
      if (starts[line] != lines[from + line + 1].start) return starts;
    }
    return const [];
  }

  /// Ends a line where the line starting at [start] begins: at the space
  /// or the zero-width space before it, written as a line separator.
  static void _endLineAt(ParagraphScript script, String text, int start) {
    final mark = start - 1;
    if (mark < 0 || text.codeUnitAt(mark) != _zeroWidth) {
      script.endLineAt(start);
      return;
    }
    script
      ..rewrites[mark] = _lineSeparator
      ..forcedBreaks = ({...script.forcedBreaks, mark}.toList()..sort());
  }

  static List<({int start, int end})> _linesOf(
    ui.Paragraph paragraph,
    String text,
  ) {
    final lines = <({int start, int end})>[];
    var offset = 0;
    for (var line = 0; line < paragraph.numberOfLines; line++) {
      final boundary = paragraph.getLineBoundary(
        ui.TextPosition(offset: offset),
      );
      lines.add((start: boundary.start, end: boundary.end));
      if (boundary.end < offset) break;
      offset = boundary.end;
      // A line ended by a line break ends before it.
      if (offset < text.length && text.codeUnitAt(offset) == _newLine) {
        offset++;
      }
    }
    return lines;
  }

  /// The offsets the lines after line [from], up to line [last], of
  /// [paragraph] start at as Chrome's score line breaker chooses them, or
  /// `null` when it leaves them as they are: for `pretty`, unless the last
  /// line holds one short word; for both, when the lines may break other
  /// than where this can tell, or the choice has another number of lines.
  static List<int>? _chosen(
    ParagraphScript script,
    ui.Paragraph paragraph,
    String text,
    List<({int start, int end})> lines,
    int from,
    int last,
    double width, {
    required bool balanced,
  }) {
    if (!balanced && !_endsShort(paragraph, text, lines[last], last, width)) {
      return null;
    }
    final candidates = _candidates(script, paragraph, text, lines, from, last);
    if (candidates == null || candidates.length < 5) return null;
    candidates[candidates.length - 2].penalty += _orphansPenalty;
    final fontSize = script.blockStyle.fontSize;
    final linePenalty = _f32(_f32(width * fontSize) * 2 * 2);
    final fit = (width * 64).floorToDouble() / 64 + _epsilon;
    final chosen = _optimal(
      candidates,
      fit,
      linePenalty,
      balanced: balanced,
    );
    if (chosen.length != last - from + 1) return null;
    return chosen.sublist(0, chosen.length - 1);
  }

  /// Whether the line [index] of [paragraph], the last of a paragraph, is
  /// shorter than a third of [width] and holds a single word, as Chrome
  /// asks before it breaks a paragraph's last lines again.
  static bool _endsShort(
    ui.Paragraph paragraph,
    String text,
    ({int start, int end}) line,
    int index,
    double width,
  ) {
    final lineWidth = paragraph.getLineMetricsAt(index)?.width ?? width;
    if (lineWidth >= width / 3) return false;
    final end = _contentEnd(text, line.start, line.end);
    for (var at = line.start; at < end; at++) {
      final unit = text.codeUnitAt(at);
      if (unit == _space || unit == _zeroWidth || _breaksAt(text, at)) {
        return false;
      }
    }
    return true;
  }

  /// The places the lines from [from] to [last] may break, with Chrome's
  /// positions along them laid end to end, between a first entry for the
  /// start and a last for the end; `null` when they could break somewhere
  /// other than at a space.
  static List<_Candidate>? _candidates(
    ParagraphScript script,
    ui.Paragraph paragraph,
    String text,
    List<({int start, int end})> lines,
    int from,
    int last,
  ) {
    final candidates = [_Candidate(lines[from].start, 0, 0)];
    Set<int>? boxes;
    var base = 0.0;
    for (var line = from; line <= last; line++) {
      final (:start, :end) = lines[line];
      final left = paragraph.getLineMetricsAt(line)?.left ?? 0;
      final contentEnd = _contentEnd(text, start, end);
      for (var at = start; at < contentEnd; at++) {
        final unit = text.codeUnitAt(at);
        if (unit == _placeholder) {
          // Lines break around inline boxes as well.
          boxes ??= script.boxOffsets;
          if (boxes.contains(at)) return null;
          continue;
        }
        if (_breaksAt(text, at)) return null;
        if (unit == _zeroWidth) {
          if (at == start) continue;
          final x = _right(paragraph, start, at);
          if (x == null) return null;
          candidates.add(_Candidate(at + 1, base + x - left, base + x - left));
          continue;
        }
        if (unit != _space || at == start) continue;
        final box = _box(paragraph, at);
        if (box == null) return null;
        candidates.add(
          _Candidate(at + 1, base + box.right - left, base + box.left - left),
        );
      }
      final right = _right(paragraph, start, contentEnd);
      if (right == null) return null;
      final ifBreak = base + right - left;
      if (line == last) {
        candidates.add(_Candidate(end, ifBreak, ifBreak));
        break;
      }
      final wrapsAtMark =
          contentEnd < end && text.codeUnitAt(contentEnd) == _zeroWidth;
      final wrapsAtSpace =
          contentEnd < end && text.codeUnitAt(contentEnd) == _space;
      if (!wrapsAtSpace && !wrapsAtMark) return null;
      final space = switch (wrapsAtSpace) {
        true => _box(paragraph, contentEnd),
        false => null,
      };
      final spaceWidth = switch (space) {
        final box? => box.right - box.left,
        null => 0.0,
      };
      final noBreak = ifBreak + spaceWidth;
      candidates.add(_Candidate(end, noBreak, ifBreak));
      final nextLeft = paragraph.getLineMetricsAt(line + 1)?.left ?? 0;
      final nextStart = _box(paragraph, lines[line + 1].start);
      base = noBreak - ((nextStart?.left ?? nextLeft) - nextLeft);
    }
    return candidates;
  }

  /// Where the text of the line from [start] to [end] ends, before the
  /// spaces, zero-width spaces and line break it ends with.
  static int _contentEnd(String text, int start, int end) {
    var at = end;
    while (at > start) {
      final unit = text.codeUnitAt(at - 1);
      if (unit != _space && unit != _newLine && unit != _zeroWidth) break;
      at--;
    }
    return at;
  }

  /// Whether a line may break after the character at [at] for a reason
  /// other than a space.
  static bool _breaksAt(String text, int at) {
    final unit = text.codeUnitAt(at);
    if (unit == _hyphen) {
      final next = switch (at + 1 < text.length) {
        true => text.codeUnitAt(at + 1),
        false => _space,
      };
      return next != _zeroWidth && next != _space && next != _newLine;
    }
    return switch (unit) {
      0x2F || 0xAD || >= 0x2010 && <= 0x2014 => true,
      >= 0x2E80 && <= 0xD7FF || >= 0xF900 && <= 0xFAFF => true,
      >= 0xFF00 && <= 0xFFEF => true,
      _ => false,
    };
  }

  static ui.TextBox? _box(ui.Paragraph paragraph, int at) {
    final boxes = paragraph.getBoxesForRange(at, at + 1);
    if (boxes.isEmpty) return null;
    return boxes.first;
  }

  static double? _right(ui.Paragraph paragraph, int start, int end) {
    if (end <= start) return null;
    final boxes = paragraph.getBoxesForRange(start, end);
    if (boxes.isEmpty) return null;
    var right = boxes.first.right;
    for (final box in boxes) {
      if (box.right > right) right = box.right;
    }
    return right;
  }

  static final Float32List _round = Float32List(1);

  /// [value] as the single precision float Chrome keeps scores in.
  static double _f32(double value) {
    _round[0] = value;
    return _round[0];
  }

  /// The start offsets of the lines Chrome's score line breaker picks over
  /// [candidates], each line [fit] wide, with the end last; as
  /// `ScoreLineBreaker::ComputeScores` and `ComputeBreakPoints` do.
  static List<int> _optimal(
    List<_Candidate> candidates,
    double fit,
    double linePenalty, {
    required bool balanced,
  }) {
    final count = candidates.length;
    final scores = Float64List(count);
    final previous = Int32List(count);
    final lineIndex = Int32List(count);
    var active = 0;
    for (var end = 1; end < count; end++) {
      final endCandidate = candidates[end];
      final isLast = end == count - 1;
      var best = _infinity;
      var bestPrevious = 0;
      final startEdge = _f32(endCandidate.ifBreak - fit);
      var bestHope = 0.0;
      for (var start = active; start < end; start++) {
        final startScore = scores[start];
        if (_f32(startScore + bestHope) >= best) continue;
        final startCandidate = candidates[start];
        final delta = _f32(startCandidate.noBreak - startEdge);
        var widthScore = 0.0;
        var additional = 0.0;
        if (delta < 0) {
          widthScore = _overfull;
        } else if (isLast && !balanced) {
          additional = _f32(4 * startCandidate.penalty);
        } else {
          widthScore = _f32(delta * delta);
        }
        if (delta < 0) {
          active = start + 1;
        } else {
          bestHope = widthScore;
        }
        final score = _f32(_f32(startScore + widthScore) + additional);
        if (score <= best) {
          best = score;
          bestPrevious = start;
        }
      }
      scores[end] = _f32(_f32(best + endCandidate.penalty) + linePenalty);
      previous[end] = bestPrevious;
      lineIndex[end] = lineIndex[bestPrevious] + 1;
    }
    final starts = <int>[];
    for (var at = count - 1; at > 0; at = previous[at]) {
      starts.add(candidates[at].offset);
    }
    return starts.reversed.toList();
  }
}

/// A place a line may break: the offset the next line starts at, the
/// position along the lines when the line goes on past it and when it
/// breaks there, and the cost of breaking there.
final class _Candidate {
  _Candidate(this.offset, this.noBreak, this.ifBreak);

  final int offset;
  final double noBreak;
  final double ifBreak;
  double penalty = 0;
}
